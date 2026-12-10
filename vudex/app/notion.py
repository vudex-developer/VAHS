from typing import Any

import httpx

from app.clock import today
from app.config import data_source_id, notion_token, notion_version
from app.errors import OrchestratorError
from app.security import redact

API = "https://api.notion.com/v1"

FIELDS = {
    "task_key": "업무 ID",
    "title": "업무",
    "status": "상태",
    "priority_raw": "우선순위",
    "category": "분류",
    "role": "담당 역할",
    "due": "마감",
    "done_when": "완료 기준",
    "evidence": "증빙",
    "checked_on": "점검일",
}

_STATUS_WORDS = {
    "review": ("검토", "승인", "review", "검수", "확인 대기"),
    "done": ("완료", "done", "complete"),
}


def configured() -> bool:
    return bool(notion_token())


def _headers() -> dict[str, str]:
    token = notion_token()
    if not token:
        raise OrchestratorError("NOTION_TOKEN이 설정되지 않았습니다.")
    return {
        "Authorization": f"Bearer {token}",
        "Notion-Version": notion_version(),
        "Content-Type": "application/json",
    }


async def _request(method: str, path: str, body: dict | None = None) -> dict[str, Any]:
    try:
        async with httpx.AsyncClient(timeout=30) as client:
            response = await client.request(method, f"{API}{path}", headers=_headers(), json=body)
    except httpx.HTTPError as exc:
        raise OrchestratorError(f"Notion 연결 실패: {type(exc).__name__}") from None
    if response.status_code >= 400:
        try:
            payload = response.json()
            message = payload.get("message") or payload.get("code") or ""
        except ValueError:
            message = ""
        raise OrchestratorError(redact(f"Notion {response.status_code}: {message}")[:400])
    return response.json()


def _rich(items: list | None) -> str:
    return "".join(part.get("plain_text", "") for part in items or [])


def plain(prop: dict | None) -> str:
    if not prop:
        return ""
    kind = prop.get("type")
    value = prop.get(kind)
    if kind in ("title", "rich_text"):
        return _rich(value)
    if kind in ("select", "status"):
        return (value or {}).get("name", "")
    if kind == "multi_select":
        return ", ".join(item.get("name", "") for item in value or [])
    if kind == "date":
        return (value or {}).get("start", "") or ""
    if kind == "people":
        return ", ".join(item.get("name", "") or "" for item in value or [])
    if kind == "unique_id":
        if not value or value.get("number") is None:
            return ""
        prefix = value.get("prefix")
        return f"{prefix}-{value['number']}" if prefix else str(value["number"])
    if kind in ("number", "url", "email", "phone_number", "checkbox"):
        return "" if value is None else str(value)
    if kind == "files":
        return ", ".join(item.get("name", "") for item in value or [])
    if kind == "formula" and value:
        inner = value.get(value.get("type"))
        if isinstance(inner, dict):
            return inner.get("start", "") or ""
        return "" if inner is None else str(inner)
    return ""


def parse_page(page: dict) -> dict[str, str]:
    props = page.get("properties", {})
    task = {key: plain(props.get(name)) for key, name in FIELDS.items()}
    if not task["title"]:
        for prop in props.values():
            if prop.get("type") == "title":
                task["title"] = _rich(prop.get("title"))
                break
    task["page_id"] = page["id"]
    task["url"] = page.get("url", "")
    return task


async def fetch_schema() -> dict[str, Any]:
    data = await _request("GET", f"/data_sources/{data_source_id()}")
    return data.get("properties", {})


async def fetch_tasks() -> list[dict[str, str]]:
    tasks: list[dict[str, str]] = []
    cursor = None
    for _ in range(20):
        body: dict[str, Any] = {"page_size": 100}
        if cursor:
            body["start_cursor"] = cursor
        data = await _request("POST", f"/data_sources/{data_source_id()}/query", body)
        for page in data.get("results", []):
            if page.get("object") == "page" and not page.get("in_trash") and not page.get("archived"):
                tasks.append(parse_page(page))
        if not data.get("has_more"):
            break
        cursor = data.get("next_cursor")
    return tasks


def status_option(schema: dict, intent: str) -> str | None:
    prop = schema.get(FIELDS["status"]) or {}
    kind = prop.get("type")
    if kind not in ("status", "select"):
        return None
    options = [item.get("name", "") for item in (prop.get(kind) or {}).get("options", [])]
    for word in _STATUS_WORDS[intent]:
        for name in options:
            if word.lower() in name.lower():
                return name
    return None


def build_update(schema: dict, *, status: str | None, evidence: str | None) -> tuple[dict, list[str]]:
    """Builds a property patch for whatever types the existing database uses; returns skipped field notes."""
    props: dict[str, Any] = {}
    skipped: list[str] = []
    if status:
        prop = schema.get(FIELDS["status"]) or {}
        kind = prop.get("type")
        if kind in ("status", "select"):
            props[FIELDS["status"]] = {kind: {"name": status}}
        else:
            skipped.append("상태 속성 형식을 지원하지 않습니다.")
    if evidence:
        kind = (schema.get(FIELDS["evidence"]) or {}).get("type")
        if kind == "rich_text":
            props[FIELDS["evidence"]] = {"rich_text": [{"text": {"content": evidence[:1900]}}]}
        elif kind == "url" and evidence.startswith("http"):
            props[FIELDS["evidence"]] = {"url": evidence}
        else:
            skipped.append(f"증빙 속성({kind or '없음'})에는 로컬 결과 경로를 쓸 수 없어 본문에 기록했습니다.")
    kind = (schema.get(FIELDS["checked_on"]) or {}).get("type")
    if kind == "date":
        props[FIELDS["checked_on"]] = {"date": {"start": today().isoformat()}}
    return props, skipped


async def update_page(page_id: str, props: dict) -> None:
    if props:
        await _request("PATCH", f"/pages/{page_id}", {"properties": props})


async def append_note(page_id: str, text: str) -> None:
    lines = [line for line in redact(text).splitlines() if line.strip()][:20]
    children = [
        {
            "object": "block",
            "type": "paragraph",
            "paragraph": {"rich_text": [{"type": "text", "text": {"content": line[:1900]}}]},
        }
        for line in lines
    ]
    if children:
        await _request("PATCH", f"/blocks/{page_id}/children", {"children": children})
