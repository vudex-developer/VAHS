import os
from pathlib import Path

from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]
load_dotenv(ROOT / ".env")

HUB_URL = "https://app.notion.com/p/431e0bb4e7f480129e45c2f819ebaba0"
KANBAN_URL = "https://app.notion.com/p/432e0bb4e7f481d78142e041e4da01cf"
DEFAULT_DATA_SOURCE = "432e0bb4-e7f4-81fc-9f85-000ba93bc31f"
PAGE_ID = (
    r"^(?:[0-9a-fA-F]{32}|[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-"
    r"[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})$"
)


def _int(name: str, default: int, low: int, high: int) -> int:
    try:
        value = int(os.getenv(name, str(default)))
    except ValueError:
        return default
    return max(low, min(value, high))


def notion_token() -> str:
    return os.getenv("NOTION_TOKEN", "").strip() or os.getenv("NOTION_API_KEY", "").strip()


def notion_version() -> str:
    return os.getenv("NOTION_VERSION", "2026-03-11").strip() or "2026-03-11"


def data_source_id() -> str:
    return os.getenv("NOTION_DATA_SOURCE_ID", DEFAULT_DATA_SOURCE).strip() or DEFAULT_DATA_SOURCE


def openai_key() -> str:
    return os.getenv("OPENAI_API_KEY", "").strip()


def openai_model() -> str:
    return os.getenv("OPENAI_MODEL", "gpt-4.1-mini").strip() or "gpt-4.1-mini"


def vugen_base() -> str:
    return os.getenv("VUGEN_API_BASE", "").strip().rstrip("/")


def vugen_key() -> str:
    return os.getenv("VUGEN_API_KEY", "").strip()


def vugen_mcp_url() -> str:
    return os.getenv("VUGEN_MCP_URL", "").strip()


def launch_date_raw() -> str:
    return os.getenv("LAUNCH_DATE", "").strip()


def allowed_root() -> Path:
    raw = os.getenv("ALLOWED_WORK_ROOT", "").strip()
    return Path(raw).resolve() if raw else (ROOT / "workspace").resolve()


def results_root() -> Path:
    raw = os.getenv("RESULTS_ROOT", "").strip()
    return Path(raw).resolve() if raw else (ROOT / "results").resolve()


def db_path() -> Path:
    raw = os.getenv("VUDEX_DB", "").strip()
    return Path(raw).resolve() if raw else (ROOT / "data" / "vudex.sqlite").resolve()


def host() -> str:
    return os.getenv("VUDEX_HOST", "127.0.0.1").strip() or "127.0.0.1"


def port() -> int:
    return _int("VUDEX_PORT", 8787, 1, 65535)


def task_timeout() -> int:
    return _int("TASK_TIMEOUT_SECONDS", 180, 10, 900)


def max_parallel() -> int:
    return _int("MAX_PARALLEL", 3, 1, 5)


def max_retries() -> int:
    return _int("MAX_RETRIES", 2, 0, 5)


def secret_values() -> list[str]:
    names = (
        "NOTION_TOKEN",
        "NOTION_API_KEY",
        "OPENAI_API_KEY",
        "ANTHROPIC_API_KEY",
        "VUGEN_API_KEY",
    )
    values = []
    for name in names:
        value = os.getenv(name, "").strip()
        if len(value) >= 8:
            values.append(value)
    return values
