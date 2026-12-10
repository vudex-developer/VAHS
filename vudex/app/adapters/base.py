import asyncio
import os
import shutil
import signal
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from app.clock import now_iso
from app.errors import OrchestratorError
from app.security import redact


@dataclass
class RunContext:
    run_id: str
    task: dict[str, Any]
    worktree: Path | None = None
    cost: dict[str, Any] | None = None


@dataclass
class AgentResult:
    text: str
    files: list[tuple[str, bytes]] = field(default_factory=list)
    meta: dict[str, Any] = field(default_factory=dict)


class Adapter:
    name = ""
    label = ""
    roles = ""
    code = False
    needs_estimate = False

    def __init__(self) -> None:
        self.connected = False
        self.detail = "확인 전"
        self.checked_at: str | None = None

    def configured(self) -> bool:
        return False

    def status(self) -> dict[str, Any]:
        return {
            "name": self.name,
            "label": self.label,
            "roles": self.roles,
            "connected": self.connected,
            "detail": self.detail,
            "checked_at": self.checked_at,
        }

    def _mark(self, connected: bool, detail: str) -> bool:
        self.connected = connected
        self.detail = redact(detail)[:300]
        self.checked_at = now_iso()
        return connected

    async def check(self) -> bool:
        raise NotImplementedError

    async def estimate(self, prompt: str, ctx: RunContext) -> dict[str, Any] | None:
        return None

    async def run(self, prompt: str, ctx: RunContext) -> AgentResult:
        raise NotImplementedError


class CliAdapter(Adapter):
    """Runs a local agent CLI inside the run's git worktree, in its own process group."""

    binary = ""
    env_allow: tuple[str, ...] = ()
    code = True

    def configured(self) -> bool:
        return shutil.which(self.binary) is not None

    def command(self, prompt: str, worktree: Path) -> list[str]:
        raise NotImplementedError

    async def check(self) -> bool:
        path = shutil.which(self.binary)
        if not path:
            return self._mark(False, f"`{self.binary}` CLI가 설치되어 있지 않습니다.")
        try:
            out, _ = await _exec([path, "--version"], cwd=None, env_allow=self.env_allow, timeout=20)
        except (OrchestratorError, OSError) as exc:
            return self._mark(False, f"`{self.binary} --version` 실패: {exc}")
        return self._mark(True, f"CLI 확인됨 ({out.strip().splitlines()[0][:80] if out.strip() else path})")

    async def run(self, prompt: str, ctx: RunContext) -> AgentResult:
        if ctx.worktree is None:
            raise OrchestratorError("코드 작업 경로가 준비되지 않았습니다.")
        out, err = await _exec(self.command(prompt, ctx.worktree), cwd=ctx.worktree, env_allow=self.env_allow)
        text = out.strip() or err.strip()
        if not text:
            raise OrchestratorError(f"{self.label} 출력이 비어 있습니다.")
        return AgentResult(text=text)


async def _exec(
    argv: list[str], *, cwd: Path | None, env_allow: tuple[str, ...], timeout: float | None = None
) -> tuple[str, str]:
    from app.security import child_env

    proc = await asyncio.create_subprocess_exec(
        *argv,
        cwd=str(cwd) if cwd else None,
        env=child_env(allow=env_allow),
        stdin=asyncio.subprocess.DEVNULL,
        stdout=asyncio.subprocess.PIPE,
        stderr=asyncio.subprocess.PIPE,
        start_new_session=True,
    )
    try:
        out, err = await asyncio.wait_for(proc.communicate(), timeout)
    except BaseException:
        _kill(proc)
        await proc.wait()
        raise
    stdout = redact(out.decode("utf-8", "replace"))
    stderr = redact(err.decode("utf-8", "replace"))
    if proc.returncode != 0:
        tail = (stderr.strip() or stdout.strip())[-400:]
        raise OrchestratorError(f"종료 코드 {proc.returncode}: {tail}")
    return stdout, stderr


def _kill(proc: asyncio.subprocess.Process) -> None:
    if proc.returncode is not None:
        return
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except (ProcessLookupError, PermissionError):
        try:
            proc.kill()
        except ProcessLookupError:
            pass
