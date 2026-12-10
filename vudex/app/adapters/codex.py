from pathlib import Path

from app.adapters.base import CliAdapter


class CodexAdapter(CliAdapter):
    name = "codex"
    label = "Codex"
    roles = "개발 · 코드 · 테스트 · 웹 구현"
    binary = "codex"
    env_allow = ("OPENAI", "CODEX")

    def command(self, prompt: str, worktree: Path) -> list[str]:
        return ["codex", "exec", "--sandbox", "workspace-write", "--cd", str(worktree), prompt]
