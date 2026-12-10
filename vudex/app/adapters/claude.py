from pathlib import Path

from app.adapters.base import CliAdapter


class ClaudeAdapter(CliAdapter):
    name = "claude"
    label = "Claude"
    roles = "개발 · 리뷰 · 분석 · 디자인 QA"
    binary = "claude"
    env_allow = ("ANTHROPIC", "CLAUDE")

    def command(self, prompt: str, worktree: Path) -> list[str]:
        return ["claude", "-p", prompt, "--permission-mode", "acceptEdits"]
