import asyncio
from pathlib import Path

import pytest

from app import db
from app.engine import Engine
from app.errors import OrchestratorError
from tests.fakes import FakeAdapter, FakeNotion, adapters, pid


async def wait_for(run_id: str, *statuses: str, timeout: float = 10.0) -> dict:
    deadline = asyncio.get_running_loop().time() + timeout
    while asyncio.get_running_loop().time() < deadline:
        run = db.get_run(run_id)
        if run and run["status"] in statuses:
            return run
        await asyncio.sleep(0.02)
    raise AssertionError(f"run {run_id} stuck in {db.get_run(run_id)['status']}")


def pending(run_id: str) -> dict:
    return next(a for a in db.pending_approvals_for_run(run_id))


async def boot(**kwargs) -> tuple[Engine, FakeNotion]:
    notion = kwargs.pop("notion", None) or FakeNotion()
    engine = Engine(adapters=kwargs.pop("adapters", None) or adapters(), notion=notion, backoff=0.01)
    await engine.startup()
    return engine, notion


def test_end_to_end_sync_mission_run_review_approve_done():
    async def scenario():
        engine, notion = await boot()
        assert (await engine.sync())["tasks"] == 6
        mission = engine.generate_mission()
        titles = [item["title"] for item in mission["tasks"]]
        assert titles[0] in ("런치 공지 초안 작성", "프로덕션 배포")
        assert "다음 주 일정" not in titles and "끝난 업무" not in titles
        buckets = {item["title"]: item["bucket"] for item in mission["tasks"]}
        assert buckets == {
            "런치 공지 초안 작성": "executable",
            "프로덕션 배포": "approval",
            "랜딩 페이지 버그 수정": "executable",
            "VU:DECK 썸네일 이미지 생성": "blocked",
        }

        run = await engine.start_run(pid(1))
        run = await wait_for(run["id"], "awaiting_approval", "failed")
        assert run["status"] == "awaiting_approval" and run["executed"] == 1
        result = Path(db.assets_for_run(run["id"])[0]["path"])
        assert result.name == "result.md" and "GPT 결과" in result.read_text(encoding="utf-8")

        page_id, props = notion.updates[-1]
        assert page_id == pid(1)
        assert props["상태"] == {"status": {"name": "검토 대기"}}
        assert str(result) in props["증빙"]["rich_text"][0]["text"]["content"]
        assert "점검일" in props
        assert notion.notes and "검토 대기" in notion.notes[-1][1]

        with pytest.raises(OrchestratorError):
            await engine.start_run(pid(1))

        outcome = await engine.approve(pending(run["id"])["id"])
        assert outcome["status"] == "done"
        assert notion.updates[-1][1]["상태"] == {"status": {"name": "완료"}}
        assert db.get_task(pid(1))["status"] == "완료"
        await engine.shutdown()

    asyncio.run(scenario())


def test_code_run_uses_worktree_branch_and_commits_without_merge():
    async def scenario():
        engine, _ = await boot()
        await engine.sync()
        run = await engine.start_run(pid(2))
        run = await wait_for(run["id"], "awaiting_approval", "failed")
        assert run["status"] == "awaiting_approval", run["error"]
        assert run["branch"] == f"vudex/{run['id']}" and run["commit_sha"]
        kinds = {asset["kind"] for asset in db.assets_for_run(run["id"])}
        assert kinds == {"report", "code"}
        assert db._rows("SELECT * FROM locks") == []
        await engine.shutdown()

    asyncio.run(scenario())


def test_not_connected_agent_records_failed_run_without_executing():
    async def scenario():
        engine, notion = await boot()
        await engine.sync()
        run = await engine.start_run(pid(4))
        assert run["status"] == "failed" and run["executed"] == 0 and run["connected"] == 0
        assert "미연결" in run["error"]
        assert notion.updates == []
        await engine.shutdown()

    asyncio.run(scenario())


def test_notion_not_connected_sync_is_refused():
    async def scenario():
        engine, _ = await boot(notion=FakeNotion(connected=False))
        with pytest.raises(OrchestratorError):
            await engine.sync()
        with pytest.raises(OrchestratorError):
            engine.generate_mission()
        with pytest.raises(OrchestratorError):
            await engine.run_today()
        assert engine.state()["notion"]["configured"] is False
        await engine.shutdown()

    asyncio.run(scenario())


def test_risky_task_waits_for_pre_approval_then_reject():
    async def scenario():
        engine, _ = await boot()
        await engine.sync()
        run = await engine.start_run(pid(3))
        assert run["status"] == "pending_approval"
        approval = pending(run["id"])
        assert approval["kind"] == "pre_execution"
        assert engine.adapters["codex"].calls == 0
        await engine.reject(approval["id"], "아직 아님")
        assert db.get_run(run["id"])["status"] == "rejected"
        retried = await engine.retry(run["id"])
        assert retried["attempt"] == 2 and retried["status"] == "pending_approval"
        await engine.shutdown()

    asyncio.run(scenario())


def test_pre_approval_then_runs_and_completion_rejected():
    async def scenario():
        engine, _ = await boot()
        await engine.sync()
        run = await engine.start_run(pid(3))
        await engine.approve(pending(run["id"])["id"])
        done = await wait_for(run["id"], "awaiting_approval", "failed")
        assert done["status"] == "awaiting_approval"
        await engine.reject(pending(run["id"])["id"], "결과 부족")
        assert db.get_run(run["id"])["status"] == "rejected"
        await engine.shutdown()

    asyncio.run(scenario())


def test_cancel_running_task():
    async def scenario():
        engine, _ = await boot(adapters=adapters(gpt=FakeAdapter("gpt", "GPT", delay=5)))
        await engine.sync()
        run = await engine.start_run(pid(1))
        await wait_for(run["id"], "running")
        await engine.stop(run["id"])
        stopped = db.get_run(run["id"])
        assert stopped["status"] == "cancelled" and stopped["executed"] == 0
        await engine.shutdown()

    asyncio.run(scenario())


def test_transient_failure_is_retried_with_backoff():
    async def scenario():
        engine, _ = await boot(adapters=adapters(gpt=FakeAdapter("gpt", "GPT", fail_times=1)))
        await engine.sync()
        run = await engine.start_run(pid(1))
        assert (await wait_for(run["id"], "awaiting_approval", "failed"))["status"] == "awaiting_approval"
        assert engine.adapters["gpt"].calls == 2
        await engine.shutdown()

    asyncio.run(scenario())


def test_exhausted_retries_record_failure_reason():
    async def scenario():
        engine, _ = await boot(adapters=adapters(gpt=FakeAdapter("gpt", "GPT", fail_times=9)))
        await engine.sync()
        run = await engine.start_run(pid(1))
        failed = await wait_for(run["id"], "awaiting_approval", "failed")
        assert failed["status"] == "failed" and "일시적 오류" in failed["error"]
        await engine.shutdown()

    asyncio.run(scenario())


def test_timeout_is_recorded(monkeypatch):
    monkeypatch.setattr("app.engine.task_timeout", lambda: 0.05)
    async def scenario():
        engine, _ = await boot(adapters=adapters(gpt=FakeAdapter("gpt", "GPT", delay=1)))
        await engine.sync()
        run = await engine.start_run(pid(1))
        failed = await wait_for(run["id"], "failed")
        assert "시간 초과" in failed["error"]
        await engine.shutdown()

    asyncio.run(scenario())


def test_completion_requires_existing_evidence():
    async def scenario():
        engine, _ = await boot()
        await engine.sync()
        run = await engine.start_run(pid(1))
        await wait_for(run["id"], "awaiting_approval")
        for asset in db.assets_for_run(run["id"]):
            Path(asset["path"]).unlink()
        with pytest.raises(OrchestratorError):
            await engine.approve(pending(run["id"])["id"])
        assert db.get_run(run["id"])["status"] == "awaiting_approval"
        await engine.shutdown()

    asyncio.run(scenario())


def test_run_today_runs_parallel_and_skips_blocked():
    async def scenario():
        engine, _ = await boot()
        await engine.sync()
        engine.generate_mission()
        summary = await engine.run_today()
        assert len(summary["started"]) == 3
        assert any("미연결" in item["reason"] for item in summary["skipped"])
        for item in summary["started"]:
            await wait_for(item["run_id"], "awaiting_approval", "pending_approval", "failed")
        again = await engine.run_today()
        assert again["started"] == [] and len(again["skipped"]) == 4
        await engine.shutdown()

    asyncio.run(scenario())
