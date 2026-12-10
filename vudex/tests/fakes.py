import asyncio
from datetime import timedelta

from app.adapters import Adapter, AgentResult, RunContext
from app.clock import today
from app.notion import parse_page

SCHEMA = {
    "업무": {"type": "title", "title": {}},
    "상태": {
        "type": "status",
        "status": {"options": [{"name": "시작 전"}, {"name": "진행 중"}, {"name": "검토 대기"}, {"name": "완료"}]},
    },
    "우선순위": {"type": "select", "select": {}},
    "증빙": {"type": "rich_text", "rich_text": {}},
    "점검일": {"type": "date", "date": {}},
}


def page(page_id: str, title: str, *, due: str | None, priority: str = "P1", category: str = "", role: str = "",
         status: str = "시작 전", number: int = 1) -> dict:
    return {
        "object": "page",
        "id": page_id,
        "url": f"https://www.notion.so/{page_id.replace('-', '')}",
        "properties": {
            "업무 ID": {"type": "unique_id", "unique_id": {"prefix": "VD", "number": number}},
            "업무": {"type": "title", "title": [{"plain_text": title}]},
            "상태": {"type": "status", "status": {"name": status}},
            "우선순위": {"type": "select", "select": {"name": priority}},
            "분류": {"type": "select", "select": {"name": category} if category else None},
            "담당 역할": {"type": "multi_select", "multi_select": [{"name": role}] if role else []},
            "마감": {"type": "date", "date": {"start": due} if due else None},
            "완료 기준": {"type": "rich_text", "rich_text": [{"plain_text": "결과 문서 작성"}]},
            "증빙": {"type": "rich_text", "rich_text": []},
            "점검일": {"type": "date", "date": None},
        },
    }


def pid(n: int) -> str:
    return f"{n:08d}-0000-4000-8000-{n:012d}"


def sample_pages() -> list[dict]:
    d0 = today().isoformat()
    past = (today() - timedelta(days=2)).isoformat()
    future = (today() + timedelta(days=5)).isoformat()
    return [
        page(pid(1), "런치 공지 초안 작성", due=d0, priority="P0", category="마케팅", number=1),
        page(pid(2), "랜딩 페이지 버그 수정", due=past, priority="P1", category="개발", number=2),
        page(pid(3), "프로덕션 배포", due=d0, priority="P0", category="개발", number=3),
        page(pid(4), "VU:DECK 썸네일 이미지 생성", due=d0, priority="P2", category="콘텐츠", role="VUGEN", number=4),
        page(pid(5), "다음 주 일정", due=future, priority="P2", number=5),
        page(pid(6), "끝난 업무", due=past, status="완료", number=6),
    ]


class FakeNotion:
    def __init__(self, pages: list[dict] | None = None, connected: bool = True) -> None:
        self.pages = pages if pages is not None else sample_pages()
        self.is_connected = connected
        self.updates: list[tuple[str, dict]] = []
        self.notes: list[tuple[str, str]] = []

    def configured(self) -> bool:
        return self.is_connected

    async def fetch_schema(self) -> dict:
        return SCHEMA

    async def fetch_tasks(self) -> list[dict]:
        return [parse_page(item) for item in self.pages]

    async def update_page(self, page_id: str, props: dict) -> None:
        self.updates.append((page_id, props))

    async def append_note(self, page_id: str, text: str) -> None:
        self.notes.append((page_id, text))


class FakeAdapter(Adapter):
    def __init__(self, name: str, label: str, *, connected: bool = True, delay: float = 0.0,
                 fail_times: int = 0, code: bool = False) -> None:
        super().__init__()
        self.name = name
        self.label = label
        self.code = code
        self._connected = connected
        self.delay = delay
        self.fail_times = fail_times
        self.calls = 0

    async def check(self) -> bool:
        return self._mark(self._connected, "가짜 어댑터 (테스트·데모 전용, 실제 AI 아님)" if self._connected else "미연결")

    async def run(self, prompt: str, ctx: RunContext) -> AgentResult:
        self.calls += 1
        if self.delay:
            await asyncio.sleep(self.delay)
        if self.calls <= self.fail_times:
            from app.errors import OrchestratorError

            raise OrchestratorError("일시적 오류")
        if ctx.worktree is not None:
            (ctx.worktree / "change.txt").write_text(f"{ctx.task.get('title')}\n", encoding="utf-8")
        return AgentResult(text=f"{self.label} 결과: {ctx.task.get('title')}")


def adapters(**overrides) -> dict[str, Adapter]:
    base = {
        "gpt": FakeAdapter("gpt", "GPT"),
        "codex": FakeAdapter("codex", "Codex", code=True),
        "claude": FakeAdapter("claude", "Claude", code=True),
        "vugen": FakeAdapter("vugen", "VUGEN", connected=False),
    }
    base.update(overrides)
    return base
