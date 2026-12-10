from app.notion import build_update, parse_page, status_option
from tests.fakes import SCHEMA, page, pid


def test_parse_page_reads_all_known_properties():
    task = parse_page(page(pid(7), "런치 공지", due="2026-12-10", priority="P0", category="마케팅", role="GPT", number=7))
    assert task["task_key"] == "VD-7"
    assert task["title"] == "런치 공지"
    assert task["status"] == "시작 전"
    assert task["priority_raw"] == "P0"
    assert task["category"] == "마케팅"
    assert task["role"] == "GPT"
    assert task["due"] == "2026-12-10"
    assert task["done_when"] == "결과 문서 작성"
    assert task["page_id"] == pid(7)


def test_status_option_matches_existing_names():
    assert status_option(SCHEMA, "review") == "검토 대기"
    assert status_option(SCHEMA, "done") == "완료"
    assert status_option({}, "done") is None


def test_build_update_uses_existing_property_types():
    props, skipped = build_update(SCHEMA, status="검토 대기", evidence="results/x/result.md")
    assert props["상태"] == {"status": {"name": "검토 대기"}}
    assert props["증빙"]["rich_text"][0]["text"]["content"] == "results/x/result.md"
    assert "date" in props["점검일"]
    assert skipped == []


def test_build_update_skips_unsupported_evidence_type():
    schema = {**SCHEMA, "증빙": {"type": "files", "files": {}}}
    props, skipped = build_update(schema, status=None, evidence="/local/path")
    assert "증빙" not in props and skipped
