import re

from app.config import secret_values

_PATTERNS = (
    re.compile(r"sk-[A-Za-z0-9_\-]{8,}"),
    re.compile(r"sk-proj-[A-Za-z0-9_\-]{8,}"),
    re.compile(r"ntn_[A-Za-z0-9]{8,}"),
    re.compile(r"secret_[A-Za-z0-9]{8,}"),
    re.compile(r"ghp_[A-Za-z0-9]{8,}"),
    re.compile(r"xox[baprs]-[A-Za-z0-9\-]{8,}"),
    re.compile(r"Bearer\s+[A-Za-z0-9\-._~+/]+=*", re.IGNORECASE),
    re.compile(r"(?i)(api[_-]?key|token|secret|password)\s*[:=]\s*\S+"),
)


def redact(text: str | None) -> str:
    if not text:
        return ""
    cleaned = str(text)
    for value in secret_values():
        cleaned = cleaned.replace(value, "[REDACTED]")
    for pattern in _PATTERNS:
        cleaned = pattern.sub("[REDACTED]", cleaned)
    return cleaned


def child_env(allow: tuple[str, ...] = ()) -> dict[str, str]:
    """Environment for agent CLIs: other agents' and Notion credentials are never passed down."""
    import os

    blocked = ("TOKEN", "SECRET", "PASSWORD", "API_KEY", "NOTION", "OPENAI", "ANTHROPIC", "VUGEN")
    env: dict[str, str] = {}
    for key, value in os.environ.items():
        upper = key.upper()
        if any(upper.startswith(prefix) for prefix in allow):
            env[key] = value
            continue
        if any(part in upper for part in blocked):
            continue
        env[key] = value
    return env
