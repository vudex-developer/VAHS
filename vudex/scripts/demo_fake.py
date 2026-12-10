"""UI demo with FAKE Notion data and FAKE agents. Not for real work.

    python3 scripts/demo_fake.py   ->  http://127.0.0.1:8788

Uses a throwaway DB/results/workspace under /tmp/vudex-demo so the real data is untouched.
"""

import os
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
DEMO = Path("/tmp/vudex-demo")
for name in ("NOTION_TOKEN", "NOTION_API_KEY", "OPENAI_API_KEY", "ANTHROPIC_API_KEY", "VUGEN_API_KEY"):
    os.environ.pop(name, None)
os.environ.update(
    {
        "VUDEX_DB": str(DEMO / "demo.sqlite"),
        "RESULTS_ROOT": str(DEMO / "results"),
        "ALLOWED_WORK_ROOT": str(DEMO / "workspace"),
        "LAUNCH_DATE": os.environ.get("LAUNCH_DATE") or "2026-12-24",
    }
)

import uvicorn  # noqa: E402

from app.engine import Engine  # noqa: E402
from app.main import create_app  # noqa: E402
from tests.fakes import FakeAdapter, FakeNotion, adapters  # noqa: E402

fake = adapters(
    gpt=FakeAdapter("gpt", "GPT · DEMO", delay=2),
    codex=FakeAdapter("codex", "Codex · DEMO", delay=3, code=True),
    claude=FakeAdapter("claude", "Claude · DEMO", delay=2, code=True),
)
fake["vugen"].label = "VUGEN"

if __name__ == "__main__":
    uvicorn.run(create_app(Engine(adapters=fake, notion=FakeNotion(), backoff=0.5)), host="127.0.0.1", port=8788)
