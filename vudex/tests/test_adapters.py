import asyncio
import os
import sys
import time
from pathlib import Path

import pytest

from app.adapters.base import CliAdapter, RunContext
from app.adapters.claude import ClaudeAdapter
from app.adapters.codex import CodexAdapter
from app.adapters.vugen import VugenAdapter
from app.errors import OrchestratorError


class PyCli(CliAdapter):
    name = "py"
    label = "Py"
    binary = sys.executable
    env_allow = ("OPENAI",)

    def __init__(self, code: str) -> None:
        super().__init__()
        self.code_src = code

    def command(self, prompt: str, worktree: Path) -> list[str]:
        return [sys.executable, "-c", self.code_src]


def test_cli_child_env_only_gets_allowed_keys(tmp_path, monkeypatch):
    monkeypatch.setenv("OPENAI_API_KEY", "sk-allowed-0000000000")
    monkeypatch.setenv("NOTION_TOKEN", "ntn_blocked000000000")
    adapter = PyCli("import os;print('N' if 'NOTION_TOKEN' in os.environ else 'ok', 'O' if 'OPENAI_API_KEY' in os.environ else '-')")
    result = asyncio.run(adapter.run("p", RunContext(run_id="x", task={}, worktree=tmp_path)))
    assert result.text == "ok O"


def test_cli_timeout_kills_process_group(tmp_path):
    marker = tmp_path / "alive"
    adapter = PyCli(f"import time,pathlib;time.sleep(1.5);pathlib.Path({str(marker)!r}).write_text('x')")

    async def scenario():
        with pytest.raises(asyncio.TimeoutError):
            await asyncio.wait_for(adapter.run("p", RunContext(run_id="x", task={}, worktree=tmp_path)), 0.2)

    asyncio.run(scenario())
    time.sleep(2)
    assert not marker.exists()


def test_cli_nonzero_exit_is_reported(tmp_path):
    adapter = PyCli("import sys;sys.stderr.write('boom');sys.exit(3)")
    with pytest.raises(OrchestratorError, match="종료 코드 3"):
        asyncio.run(adapter.run("p", RunContext(run_id="x", task={}, worktree=tmp_path)))


def test_cli_commands_are_sandboxed_to_worktree(tmp_path):
    assert CodexAdapter().command("hi", tmp_path) == ["codex", "exec", "--sandbox", "workspace-write", "--cd", str(tmp_path), "hi"]
    assert ClaudeAdapter().command("hi", tmp_path)[:2] == ["claude", "-p"]


def test_missing_credentials_are_not_connected(monkeypatch):
    monkeypatch.setenv("PATH", "/nonexistent")
    for adapter in (CodexAdapter(), ClaudeAdapter(), VugenAdapter()):
        assert asyncio.run(adapter.check()) is False
        assert adapter.status()["connected"] is False
    assert os.environ["PATH"] == "/nonexistent"
