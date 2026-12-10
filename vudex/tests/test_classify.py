from datetime import date

from app.classify import approval_needed, build_mission, classify_task, normalize_priority, route

TODAY = date(2026, 12, 10)
ALL = {"gpt": True, "codex": True, "claude": True, "vugen": True}


def test_route_by_category_and_explicit_role():
    assert route({"category": "마케팅", "title": "런치 공지"}) == "gpt"
    assert route({"category": "개발", "title": "API 구현"}) == "codex"
    assert route({"category": "QA", "title": "디자인 리뷰"}) == "claude"
    assert route({"category": "콘텐츠", "title": "썸네일 이미지 생성"}) == "vugen"
    assert route({"role": "Claude", "title": "코드 구현"}) == "claude"


def test_priority_normalization():
    assert normalize_priority("P0 - 긴급") == "P0"
    assert normalize_priority("p1") == "P1"
    assert normalize_priority("보통") == "P2"
    assert normalize_priority("") == "미분류"


def test_risky_actions_and_vugen_need_approval():
    assert approval_needed({"title": "프로덕션 배포"}, "codex")[0]
    assert approval_needed({"title": "PR merge 하기"}, "codex")[0]
    assert approval_needed({"title": "뉴스레터 이메일 발송"}, "gpt")[0]
    assert approval_needed({"title": "메타 광고 집행"}, "gpt")[0]
    assert approval_needed({"title": "아무 이미지"}, "vugen")[0]
    assert not approval_needed({"title": "런치 공지 초안"}, "gpt")[0]


def test_unconnected_agent_is_blocked_not_executable():
    item = classify_task({"title": "API 구현", "category": "개발", "due": "2026-12-10"}, {"codex": False}, TODAY)
    assert item["bucket"] == "blocked"
    assert item["agent_connected"] is False


def test_mission_includes_today_and_carryover_only_sorted():
    tasks = [
        {"page_id": "a", "title": "오늘 P2", "priority_raw": "P2", "due": "2026-12-10", "status": "시작 전"},
        {"page_id": "b", "title": "이월 P0", "priority_raw": "P0", "due": "2026-12-01", "status": "진행 중"},
        {"page_id": "c", "title": "미래", "priority_raw": "P0", "due": "2026-12-20", "status": "시작 전"},
        {"page_id": "d", "title": "완료됨", "priority_raw": "P0", "due": "2026-12-01", "status": "완료"},
        {"page_id": "e", "title": "마감 없음", "priority_raw": "P1", "due": "", "status": "시작 전"},
    ]
    mission = build_mission(tasks, ALL, TODAY)
    assert [item["page_id"] for item in mission["tasks"]] == ["b", "a"]
    assert mission["counts"]["carryover"] == 1 and mission["counts"]["today"] == 1
    assert mission["later"] == 1 and mission["no_due"] == 1
    assert "업무: 이월 P0" in mission["tasks"][0]["prompt"]
