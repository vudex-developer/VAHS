import asyncio
import json
import uuid
from datetime import date
from pathlib import Path
from types import ModuleType
from typing import Any

from app import db
from app import notion as notion_api
from app.adapters import Adapter, AgentResult, RunContext, default_adapters
from app.classify import build_mission, classify_task, is_done
from app.clock import now_iso, parse_due, today
from app.config import HUB_URL, KANBAN_URL, launch_date_raw, max_parallel, max_retries, task_timeout
from app.errors import OrchestratorError
from app.files import changed_files, commit_all, open_allowed, prepare_worktree, write_bytes, write_text
from app.security import redact

CODE_LOCK = "code-sandbox"
STOPPABLE = ("queued", "running", "pending_approval")
RETRYABLE = ("failed", "cancelled", "rejected")


class Engine:
    def __init__(
        self,
        adapters: dict[str, Adapter] | None = None,
        notion: Any = None,
        backoff: float = 2.0,
    ) -> None:
        self.adapters = adapters or default_adapters()
        self.notion: ModuleType | Any = notion or notion_api
        self.backoff = backoff
        self.sem = asyncio.Semaphore(max_parallel())
        self.code_lock = asyncio.Lock()
        self.jobs: dict[str, asyncio.Task] = {}

    # ---- lifecycle -------------------------------------------------------

    async def startup(self) -> None:
        db.init_db()
        for run in db.runs_with_status(("queued", "running")):
            db.update_run(run["id"], status="failed", error="서버 재시작으로 중단되었습니다.", finished_at=now_iso())
            db.release_lock(run["id"])
        await self.refresh_agents()

    async def shutdown(self) -> None:
        for job in list(self.jobs.values()):
            job.cancel()
        if self.jobs:
            await asyncio.gather(*self.jobs.values(), return_exceptions=True)

    async def refresh_agents(self) -> None:
        await asyncio.gather(*(adapter.check() for adapter in self.adapters.values()), return_exceptions=True)
        for adapter in self.adapters.values():
            db.add_log(None, "info" if adapter.connected else "warn", f"{adapter.label}: {adapter.detail}")

    def connected(self) -> dict[str, bool]:
        return {name: adapter.connected for name, adapter in self.adapters.items()}

    # ---- Notion ----------------------------------------------------------

    def _schema(self) -> dict:
        raw = db.get_meta("notion_schema")
        return json.loads(raw) if raw else {}

    async def sync(self) -> dict:
        await self.refresh_agents()
        if not self.notion.configured():
            db.set_meta("notion_error", "NOTION_TOKEN 미설정 — Notion 미연결")
            raise OrchestratorError("Notion이 연결되지 않았습니다. 로컬 .env에 NOTION_TOKEN을 설정하세요.")
        try:
            schema = await self.notion.fetch_schema()
            tasks = await self.notion.fetch_tasks()
        except OrchestratorError as exc:
            db.set_meta("notion_error", str(exc))
            db.add_log(None, "error", f"Notion 동기화 실패: {exc}")
            raise
        db.set_meta("notion_schema", json.dumps(schema, ensure_ascii=False))
        db.replace_tasks(tasks)
        db.set_meta("notion_synced_at", now_iso())
        db.set_meta("notion_error", "")
        db.add_log(None, "info", f"Notion 동기화 완료: 업무 {len(tasks)}건")
        return {"tasks": len(tasks)}

    async def _notion_write(self, run_id: str, page_id: str, intent: str, evidence: str, note: str) -> str:
        if not self.notion.configured():
            return "Notion 미연결 — 카드를 갱신하지 않았습니다."
        schema = self._schema()
        status = notion_api.status_option(schema, intent)
        props, skipped = notion_api.build_update(schema, status=status, evidence=evidence)
        await self.notion.update_page(page_id, props)
        await self.notion.append_note(page_id, note)
        if status:
            db.set_task_status(page_id, status)
        parts = [f"Notion 상태 → {status}" if status else f"Notion에 '{intent}' 상태 옵션이 없어 상태는 그대로 둡니다."]
        parts += skipped
        db.add_log(run_id, "info", " / ".join(parts))
        return " / ".join(parts)

    # ---- mission ---------------------------------------------------------

    def generate_mission(self) -> dict:
        if not db.get_meta("notion_synced_at"):
            raise OrchestratorError("Notion 동기화 전에는 Daily Mission을 만들 수 없습니다.")
        mission = build_mission(db.list_tasks(), self.connected(), today())
        mission["generated_at"] = now_iso()
        db.set_meta("mission", json.dumps(mission, ensure_ascii=False))
        db.add_log(None, "info", f"Daily Mission 생성: {mission['counts']['total']}건")
        return mission

    def mission(self) -> dict | None:
        raw = db.get_meta("mission")
        return json.loads(raw) if raw else None

    # ---- runs ------------------------------------------------------------

    async def start_run(self, page_id: str, parent: dict | None = None) -> dict:
        task = db.get_task(page_id)
        if not task:
            raise OrchestratorError("업무를 찾을 수 없습니다. Notion을 먼저 동기화하세요.")
        if is_done(task.get("status")):
            raise OrchestratorError("이미 완료된 업무입니다.")
        item = classify_task(task, self.connected(), today())
        adapter = self.adapters[item["agent"]]
        run_id = uuid.uuid4().hex
        base = {
            "id": run_id,
            "page_id": page_id,
            "title": task.get("title", ""),
            "agent": adapter.name,
            "prompt": item["prompt"],
            "attempt": (parent["attempt"] + 1) if parent else 1,
            "parent_run_id": parent["id"] if parent else None,
            "connected": adapter.connected,
        }
        if not adapter.connected:
            run = db.create_run(
                {
                    **base,
                    "status": "failed",
                    "error": f"{adapter.label} 미연결 — 실행하지 않았습니다. ({adapter.detail})",
                    "finished_at": now_iso(),
                }
            )
            db.add_log(run_id, "warn", f"{adapter.label} 미연결: '{task.get('title')}' 실행 안 함")
            return run
        if item["needs_pre_approval"]:
            run = db.create_run({**base, "status": "pending_approval"})
            cost = None
            if adapter.needs_estimate:
                try:
                    cost = await adapter.estimate(item["prompt"], RunContext(run_id=run_id, task=task))
                except OrchestratorError as exc:
                    db.update_run(run_id, status="failed", error=f"비용 견적 실패: {exc}", finished_at=now_iso())
                    return db.get_run(run_id) or run
            db.create_approval(
                {
                    "id": uuid.uuid4().hex,
                    "run_id": run_id,
                    "page_id": page_id,
                    "kind": "pre_execution",
                    "reason": item["approval_reason"] or "Founder 승인 필요",
                    "cost": cost,
                }
            )
            db.add_log(run_id, "info", f"실행 전 승인 대기: {item['approval_reason']}")
            return db.get_run(run_id) or run
        run = db.create_run({**base, "status": "queued"})
        self._spawn(run_id)
        return run

    def _spawn(self, run_id: str, cost: dict | None = None) -> None:
        job = asyncio.create_task(self._execute(run_id, cost))
        self.jobs[run_id] = job
        job.add_done_callback(lambda _: self.jobs.pop(run_id, None))

    async def _attempts(self, adapter: Adapter, prompt: str, ctx: RunContext) -> AgentResult:
        retries = max_retries()
        reason = ""
        for attempt in range(retries + 1):
            try:
                return await asyncio.wait_for(adapter.run(prompt, ctx), task_timeout())
            except asyncio.TimeoutError:
                reason = f"시간 초과 ({task_timeout()}초)"
            except OrchestratorError as exc:
                reason = str(exc)
            except Exception as exc:  # adapters must never crash the engine
                reason = f"{type(exc).__name__}: {exc}"
            db.add_log(ctx.run_id, "warn", f"시도 {attempt + 1}/{retries + 1} 실패: {reason}")
            if attempt < retries:
                await asyncio.sleep(self.backoff * (2**attempt))
        raise OrchestratorError(f"재시도 {retries}회 후 실패: {reason}")

    async def _execute(self, run_id: str, cost: dict | None) -> None:
        run = db.get_run(run_id)
        if not run:
            return
        task = db.get_task(run["page_id"]) or {"page_id": run["page_id"], "title": run["title"]}
        adapter = self.adapters[run["agent"]]
        locked = False
        try:
            async with self.sem:
                if adapter.code:
                    await self.code_lock.acquire()
                    locked = True
                    db.acquire_lock(CODE_LOCK, adapter.name, run_id)
                db.update_run(run_id, status="running", started_at=now_iso())
                db.add_log(run_id, "info", f"{adapter.label} 실행 시작: {run['title']}")
                ctx = RunContext(run_id=run_id, task=task, cost=cost)
                if adapter.code:
                    ctx.worktree, branch = prepare_worktree(run_id)
                    db.update_run(run_id, branch=branch)
                result = await self._attempts(adapter, run["prompt"], ctx)
                await self._collect(run, adapter, ctx, result)
        except asyncio.CancelledError:
            db.update_run(run_id, status="cancelled", error="Founder가 중지했습니다.", finished_at=now_iso())
            db.add_log(run_id, "warn", "실행 중지됨")
            raise
        except Exception as exc:
            message = str(exc) if isinstance(exc, OrchestratorError) else f"{type(exc).__name__}: {exc}"
            db.update_run(run_id, status="failed", error=message, finished_at=now_iso())
            db.add_log(run_id, "error", f"실행 실패: {message}")
        finally:
            if locked:
                db.release_lock(run_id)
                self.code_lock.release()

    async def _collect(self, run: dict, adapter: Adapter, ctx: RunContext, result: AgentResult) -> None:
        run_id = run["id"]
        paths: list[tuple[Path, str]] = []
        for name, content in result.files:
            paths.append((write_bytes(run_id, name, content), "media"))
        commit = None
        if ctx.worktree is not None:
            commit = commit_all(ctx.worktree, f"VUDEX {run_id[:8]}: {run['title']}")
            paths += [(path, "code") for path in changed_files(ctx.worktree)]
        branch = db.get_run(run_id).get("branch") if ctx.worktree else None
        report = "\n".join(
            [
                f"# {run['title']}",
                "",
                f"- 실행 ID: {run_id}",
                f"- 에이전트: {adapter.label}",
                f"- 완료 시각: {now_iso()}",
                f"- 브랜치: {branch or '-'} (병합하지 않음)",
                f"- 커밋: {commit or '-'}",
                f"- 파일: {', '.join(str(path) for path, _ in paths) or '-'}",
                "",
                "## 결과",
                "",
                result.text,
            ]
        )
        result_path = write_text(run_id, "result.md", report)
        paths.insert(0, (result_path, "report"))
        for path, kind in paths:
            db.add_asset({"id": uuid.uuid4().hex, "run_id": run_id, "page_id": run["page_id"], "path": str(path), "kind": kind})
        db.update_run(run_id, status="awaiting_approval", executed=True, finished_at=now_iso(), commit_sha=commit)
        db.create_approval(
            {
                "id": uuid.uuid4().hex,
                "run_id": run_id,
                "page_id": run["page_id"],
                "kind": "completion",
                "reason": "AI 실행 성공 ≠ 업무 완료. 결과 검토 후 승인하면 완료 처리됩니다.",
            }
        )
        evidence = f"VUDEX {run_id[:8]} · {adapter.label} · {result_path}" + (f" · commit {commit[:10]}" if commit else "")
        note = f"[VUDEX] {adapter.label} 실행 결과 저장 — 검토 대기\n결과: {result_path}\n브랜치: {branch or '-'}\n커밋: {commit or '-'}"
        try:
            notion_note = await self._notion_write(run_id, run["page_id"], "review", evidence, note)
        except OrchestratorError as exc:
            notion_note = f"Notion 갱신 실패: {exc}"
            db.add_log(run_id, "error", notion_note)
        db.update_run(run_id, notion_note=notion_note)
        db.add_log(run_id, "info", f"결과 저장 완료, Founder 승인 대기 ({len(paths)}개 파일)")

    # ---- founder actions -------------------------------------------------

    async def approve(self, approval_id: str, note: str = "") -> dict:
        approval = db.get_approval(approval_id)
        if not approval or approval["status"] != "pending":
            raise OrchestratorError("대기 중인 승인 항목이 아닙니다.")
        run = db.get_run(approval["run_id"])
        if not run:
            raise OrchestratorError("실행 기록이 없습니다.")
        if approval["kind"] == "pre_execution":
            if run["status"] != "pending_approval":
                raise OrchestratorError("실행 전 승인 대기 상태가 아닙니다.")
            if not self.adapters[run["agent"]].connected:
                raise OrchestratorError("에이전트가 연결되지 않아 실행할 수 없습니다.")
            if not db.decide_approval(approval_id, "approved", note):
                raise OrchestratorError("이미 처리된 승인입니다.")
            db.update_run(run["id"], status="queued")
            db.add_log(run["id"], "info", "Founder 실행 승인")
            cost = json.loads(approval["cost_json"]) if approval.get("cost_json") else None
            self._spawn(run["id"], cost)
            return {"run_id": run["id"], "status": "queued"}
        if run["status"] != "awaiting_approval":
            raise OrchestratorError("완료 승인 대기 상태가 아닙니다.")
        evidence = self._verified_evidence(run["id"])
        if not db.decide_approval(approval_id, "approved", note):
            raise OrchestratorError("이미 처리된 승인입니다.")
        text = f"VUDEX {run['id'][:8]} 승인 완료 · " + " · ".join(str(path) for path in evidence[:5])
        try:
            notion_note = await self._notion_write(
                run["id"], run["page_id"], "done", text, f"[VUDEX] Founder 승인 — 완료 처리\n증빙: {evidence[0]}"
            )
        except OrchestratorError as exc:
            with db.connect() as con:
                con.execute("UPDATE approvals SET status='pending', decided_at=NULL WHERE id=?", (approval_id,))
            raise OrchestratorError(f"Notion 완료 반영 실패 — 승인 대기로 유지합니다: {exc}") from None
        db.update_run(run["id"], status="done", notion_note=notion_note)
        db.add_log(run["id"], "info", "Founder 승인으로 완료 처리")
        return {"run_id": run["id"], "status": "done", "notion": notion_note}

    def _verified_evidence(self, run_id: str) -> list[Path]:
        verified = []
        for asset in db.assets_for_run(run_id):
            try:
                path = open_allowed(Path(asset["path"]))
            except (PermissionError, FileNotFoundError, OSError):
                continue
            if path.stat().st_size > 0:
                verified.append(path)
        if not verified:
            raise OrchestratorError("검증 가능한 증빙 파일이 없어 완료 처리할 수 없습니다.")
        return verified

    async def reject(self, approval_id: str, note: str = "") -> dict:
        approval = db.get_approval(approval_id)
        if not approval or approval["status"] != "pending":
            raise OrchestratorError("대기 중인 승인 항목이 아닙니다.")
        if not db.decide_approval(approval_id, "rejected", note):
            raise OrchestratorError("이미 처리된 승인입니다.")
        db.update_run(approval["run_id"], status="rejected", error=f"Founder 반려: {note or '사유 없음'}", finished_at=now_iso())
        db.add_log(approval["run_id"], "warn", f"Founder 반려 ({approval['kind']})")
        return {"run_id": approval["run_id"], "status": "rejected"}

    async def stop(self, run_id: str) -> dict:
        run = db.get_run(run_id)
        if not run or run["status"] not in STOPPABLE:
            raise OrchestratorError("중지할 수 있는 실행이 아닙니다.")
        job = self.jobs.get(run_id)
        if job:
            job.cancel()
            await asyncio.gather(job, return_exceptions=True)
        else:
            db.update_run(run_id, status="cancelled", error="Founder가 중지했습니다.", finished_at=now_iso())
            db.add_log(run_id, "warn", "실행 중지됨")
        for approval in db.pending_approvals_for_run(run_id):
            db.decide_approval(approval["id"], "cancelled", "실행 중지")
        return {"run_id": run_id, "status": "cancelled"}

    async def retry(self, run_id: str) -> dict:
        run = db.get_run(run_id)
        if not run or run["status"] not in RETRYABLE:
            raise OrchestratorError("실패·중지·반려된 실행만 재시도할 수 있습니다.")
        await self.refresh_agents()
        return await self.start_run(run["page_id"], parent=run)

    async def run_today(self) -> dict:
        mission = self.mission() or self.generate_mission()
        started, skipped = [], []
        for item in mission["tasks"]:
            if item["bucket"] == "blocked":
                skipped.append({"title": item["title"], "reason": f"{item['agent']} 미연결"})
                continue
            try:
                run = await self.start_run(item["page_id"])
                started.append({"title": item["title"], "run_id": run["id"], "status": run["status"]})
            except OrchestratorError as exc:
                skipped.append({"title": item["title"], "reason": str(exc)})
        db.add_log(None, "info", f"오늘 미션 실행: 시작 {len(started)}건, 건너뜀 {len(skipped)}건")
        return {"started": started, "skipped": skipped}

    # ---- dashboard state -------------------------------------------------

    def state(self) -> dict:
        approvals = db.list_approvals()
        runs = {run["id"]: run for run in db.list_runs(200)}
        for approval in approvals:
            run = runs.get(approval["run_id"]) or {}
            approval["title"] = run.get("title", "")
            approval["agent"] = run.get("agent", "")
            approval["cost"] = json.loads(approval.pop("cost_json")) if approval.get("cost_json") else None
        assets = db.list_assets()
        for asset in assets:
            asset["name"] = Path(asset["path"]).name
            asset["title"] = (runs.get(asset["run_id"]) or {}).get("title", "")
        return {
            "now": now_iso(),
            "launch": _launch(today()),
            "notion": {
                "configured": bool(self.notion.configured()),
                "synced_at": db.get_meta("notion_synced_at") or None,
                "error": db.get_meta("notion_error") or None,
                "tasks": db.count_tasks(),
                "hub_url": HUB_URL,
                "kanban_url": KANBAN_URL,
            },
            "agents": [adapter.status() for adapter in self.adapters.values()],
            "mission": self.mission(),
            "runs": [_public_run(run) for run in list(runs.values())[:80]],
            "approvals": approvals,
            "assets": assets,
            "logs": [{**log, "message": redact(log["message"])} for log in db.list_logs()],
        }


def _launch(current: date) -> dict:
    raw = launch_date_raw()
    target = parse_due(raw)
    if not target:
        return {"date": None, "d_day": None, "label": "LAUNCH_DATE 미설정"}
    diff = (target - current).days
    label = "D-DAY" if diff == 0 else (f"D-{diff}" if diff > 0 else f"D+{-diff}")
    return {"date": target.isoformat(), "d_day": diff, "label": label}


def _public_run(run: dict) -> dict:
    item = {key: value for key, value in run.items() if key != "prompt"}
    item["executed"] = bool(item.get("executed"))
    item["connected"] = bool(item.get("connected"))
    return item
