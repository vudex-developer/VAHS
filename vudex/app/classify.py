import re
from datetime import date

from app.clock import parse_due

DONE = {"완료", "완료됨", "done", "complete", "completed", "종료", "완료함"}
PRIORITY_WORDS = {"긴급": "P0", "최우선": "P0", "높음": "P1", "상": "P1", "중간": "P2", "보통": "P2", "중": "P2"}
RANK = {"P0": 0, "P1": 1, "P2": 2, "미분류": 3}

_DANGER = (
    (re.compile(r"배포|deploy|프로덕션\s*반영|production\s*deploy", re.I), "외부 배포"),
    (re.compile(r"\bmerge\b|병합|머지|pull\s*request\s*merge", re.I), "코드 병합"),
    (re.compile(r"이메일\s*발송|메일\s*발송|send\s+(an?\s+)?email|이메일\s*전송", re.I), "이메일 발송"),
    (re.compile(r"광고\s*집행|광고\s*송출|캠페인\s*집행|ad\s*spend", re.I), "광고 집행"),
    (re.compile(r"유료\s*(생성|결제|과금)|과금|paid\s+generation", re.I), "유료 생성"),
)


def is_done(status: str | None) -> bool:
    return (status or "").strip().lower() in {item.lower() for item in DONE}


def normalize_priority(raw: str | None) -> str:
    compact = (raw or "").upper().replace(" ", "")
    for level in ("P0", "P1", "P2"):
        if level in compact:
            return level
    return PRIORITY_WORDS.get((raw or "").strip(), "미분류")


def danger_reason(task: dict) -> str | None:
    text = " ".join(
        str(task.get(key) or "")
        for key in ("title", "category", "role", "done_when", "priority_raw")
    )
    for pattern, reason in _DANGER:
        if pattern.search(text):
            return reason
    return None


def route(task: dict) -> str:
    explicit = f"{task.get('role') or ''} {task.get('category') or ''}".lower()
    if "vugen" in explicit or "뷰젠" in explicit:
        return "vugen"
    if "claude" in explicit or "클로드" in explicit:
        return "claude"
    if "codex" in explicit or "코덱스" in explicit:
        return "codex"
    if re.search(r"\bgpt\b", explicit):
        return "gpt"
    text = " ".join(
        str(task.get(key) or "")
        for key in ("category", "role", "title", "done_when")
    ).lower()
    if any(word in text for word in ("이미지 생성", "영상 생성", "영상 제작", "썸네일", "비디오 제작", "vugen")):
        return "vugen"
    if any(word in text for word in ("리뷰", "review", "검수", "분석")):
        return "claude"
    if any(word in text for word in ("개발", "코드", "구현", "테스트", "버그", "웹 구현", "수정")):
        return "codex"
    return "gpt"


def approval_needed(task: dict, agent: str) -> tuple[bool, str | None]:
    reason = danger_reason(task)
    if agent == "vugen":
        return True, reason or "유료 생성 전 비용 확인 및 Founder 승인"
    return reason is not None, reason


def build_prompt(task: dict, agent: str, priority: str) -> str:
    return (
        f"당신은 VUDEX 오케스트레이터의 {agent} 작업자입니다.\n"
        "프로젝트: VU:DECK\n"
        f"업무 ID: {task.get('task_key') or '-'}\n"
        f"업무: {task.get('title') or ''}\n"
        f"우선순위: {priority}\n"
        f"분류: {task.get('category') or '-'}\n"
        f"담당 역할: {task.get('role') or '-'}\n"
        f"마감: {task.get('due') or '-'}\n"
        f"완료 기준: {task.get('done_when') or '-'}\n"
        f"기존 증빙: {task.get('evidence') or '-'}\n\n"
        "제약:\n"
        "- 허용된 작업 경로 안에서만 파일을 다룹니다.\n"
        "- 비밀키, 토큰, .env 내용을 출력하지 않습니다.\n"
        "- 외부 배포, 코드 병합, 이메일 발송, 광고 집행, 유료 생성은 하지 않습니다.\n"
        "- 결과에는 수행 내용과 완료 기준 충족 여부를 적습니다.\n"
    )


def classify_task(task: dict, connected: dict[str, bool], today: date) -> dict:
    agent = route(task)
    priority = normalize_priority(task.get("priority_raw") or task.get("priority"))
    pre, reason = approval_needed(task, agent)
    agent_connected = bool(connected.get(agent))
    if not agent_connected:
        bucket = "blocked"
    elif pre:
        bucket = "approval"
    else:
        bucket = "executable"
    due = parse_due(task.get("due"))
    if due is None:
        timing = "undated"
    elif due < today:
        timing = "carryover"
    elif due == today:
        timing = "today"
    else:
        timing = "later"
    return {
        "page_id": task.get("page_id"),
        "task_key": task.get("task_key") or "",
        "title": task.get("title") or "",
        "status": task.get("status") or "",
        "url": task.get("url") or "",
        "priority": priority,
        "category": task.get("category") or "",
        "role": task.get("role") or "",
        "due": task.get("due") or "",
        "due_date": due.isoformat() if due else None,
        "timing": timing,
        "done_when": task.get("done_when") or "",
        "evidence": task.get("evidence") or "",
        "agent": agent,
        "agent_connected": agent_connected,
        "needs_pre_approval": pre,
        "approval_reason": reason or "",
        "bucket": bucket,
        "prompt": build_prompt(task, agent, priority),
    }


def _analysis(tasks: list[dict]) -> str:
    if not tasks:
        return "오늘 마감이거나 이월된 미완료 업무가 없습니다."
    lines = []
    for level in ("P0", "P1", "P2", "미분류"):
        items = [item for item in tasks if item["priority"] == level]
        if not items:
            continue
        names = ", ".join(item["title"] for item in items[:6])
        lines.append(f"{level} {len(items)}건 — {names}")
    today_n = sum(1 for item in tasks if item["timing"] == "today")
    carry = sum(1 for item in tasks if item["timing"] == "carryover")
    executable = sum(1 for item in tasks if item["bucket"] == "executable")
    approval = sum(1 for item in tasks if item["bucket"] == "approval")
    blocked = sum(1 for item in tasks if item["bucket"] == "blocked")
    lines.append(f"오늘 마감 {today_n}건, 미완료 이월 {carry}건. 같은 우선순위에서는 마감이 빠른 업무를 앞에 둡니다.")
    lines.append(f"바로 실행 {executable}건, Founder 승인 필요 {approval}건, 에이전트 미연결 {blocked}건.")
    return "\n".join(lines)


def build_mission(tasks: list[dict], connected: dict[str, bool], today: date) -> dict:
    chosen = []
    no_due = 0
    later = 0
    for task in tasks:
        if is_done(task.get("status")):
            continue
        item = classify_task(task, connected, today)
        if item["timing"] == "undated":
            no_due += 1
            continue
        if item["timing"] == "later":
            later += 1
            continue
        chosen.append(item)
    chosen.sort(key=lambda item: (RANK.get(item["priority"], 9), item["due_date"] or "", item["title"]))
    counts = {
        "total": len(chosen),
        "today": sum(1 for item in chosen if item["timing"] == "today"),
        "carryover": sum(1 for item in chosen if item["timing"] == "carryover"),
        "p0": sum(1 for item in chosen if item["priority"] == "P0"),
        "p1": sum(1 for item in chosen if item["priority"] == "P1"),
        "p2": sum(1 for item in chosen if item["priority"] == "P2"),
        "unprioritized": sum(1 for item in chosen if item["priority"] == "미분류"),
        "executable": sum(1 for item in chosen if item["bucket"] == "executable"),
        "approval": sum(1 for item in chosen if item["bucket"] == "approval"),
        "blocked": sum(1 for item in chosen if item["bucket"] == "blocked"),
    }
    return {
        "date": today.isoformat(),
        "timezone": "Asia/Seoul",
        "analysis": _analysis(chosen),
        "counts": counts,
        "no_due": no_due,
        "later": later,
        "tasks": chosen,
    }
