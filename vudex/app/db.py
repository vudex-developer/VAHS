import json
import sqlite3
from typing import Any

from app.clock import now_iso
from app.config import db_path
from app.errors import OrchestratorError
from app.security import redact

ACTIVE = ("queued", "running", "pending_approval", "awaiting_approval")
RUN_FIELDS = {
    "status",
    "error",
    "started_at",
    "finished_at",
    "executed",
    "connected",
    "branch",
    "commit_sha",
    "notion_note",
    "prompt",
}


def connect() -> sqlite3.Connection:
    path = db_path()
    path.parent.mkdir(parents=True, exist_ok=True)
    con = sqlite3.connect(path, timeout=10)
    con.row_factory = sqlite3.Row
    con.execute("PRAGMA journal_mode=WAL")
    return con


def init_db() -> None:
    with connect() as con:
        con.executescript(
            """
            CREATE TABLE IF NOT EXISTS tasks (
                page_id TEXT PRIMARY KEY,
                task_key TEXT,
                title TEXT,
                status TEXT,
                priority_raw TEXT,
                category TEXT,
                role TEXT,
                due TEXT,
                done_when TEXT,
                evidence TEXT,
                checked_on TEXT,
                url TEXT
            );
            CREATE TABLE IF NOT EXISTS runs (
                id TEXT PRIMARY KEY,
                page_id TEXT,
                title TEXT,
                agent TEXT,
                status TEXT,
                prompt TEXT,
                error TEXT,
                started_at TEXT,
                finished_at TEXT,
                attempt INTEGER,
                parent_run_id TEXT,
                executed INTEGER DEFAULT 0,
                connected INTEGER DEFAULT 0,
                branch TEXT,
                commit_sha TEXT,
                notion_note TEXT
            );
            CREATE TABLE IF NOT EXISTS approvals (
                id TEXT PRIMARY KEY,
                run_id TEXT,
                page_id TEXT,
                kind TEXT,
                reason TEXT,
                cost_json TEXT,
                status TEXT,
                note TEXT,
                created_at TEXT,
                decided_at TEXT
            );
            CREATE TABLE IF NOT EXISTS assets (
                id TEXT PRIMARY KEY,
                run_id TEXT,
                page_id TEXT,
                path TEXT,
                kind TEXT,
                created_at TEXT
            );
            CREATE TABLE IF NOT EXISTS logs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                run_id TEXT,
                level TEXT,
                message TEXT,
                created_at TEXT
            );
            CREATE TABLE IF NOT EXISTS locks (
                key TEXT PRIMARY KEY,
                agent TEXT,
                run_id TEXT,
                created_at TEXT
            );
            CREATE TABLE IF NOT EXISTS meta (
                key TEXT PRIMARY KEY,
                value TEXT
            );
            CREATE INDEX IF NOT EXISTS idx_runs_page ON runs(page_id, status);
            """
        )


def _rows(sql: str, args: tuple = ()) -> list[dict[str, Any]]:
    with connect() as con:
        return [dict(row) for row in con.execute(sql, args).fetchall()]


def _one(sql: str, args: tuple = ()) -> dict[str, Any] | None:
    with connect() as con:
        row = con.execute(sql, args).fetchone()
        return dict(row) if row else None


def set_meta(key: str, value: str) -> None:
    with connect() as con:
        con.execute(
            "INSERT INTO meta(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value=excluded.value",
            (key, value),
        )


def get_meta(key: str, default: str = "") -> str:
    row = _one("SELECT value FROM meta WHERE key=?", (key,))
    return row["value"] if row else default


def replace_tasks(tasks: list[dict[str, Any]]) -> None:
    with connect() as con:
        con.execute("BEGIN IMMEDIATE")
        con.execute("DELETE FROM tasks")
        con.executemany(
            """
            INSERT INTO tasks(
                page_id, task_key, title, status, priority_raw, category, role,
                due, done_when, evidence, checked_on, url
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            [
                (
                    item["page_id"],
                    item.get("task_key", ""),
                    item.get("title", ""),
                    item.get("status", ""),
                    item.get("priority_raw", ""),
                    item.get("category", ""),
                    item.get("role", ""),
                    item.get("due", ""),
                    item.get("done_when", ""),
                    item.get("evidence", ""),
                    item.get("checked_on", ""),
                    item.get("url", ""),
                )
                for item in tasks
            ],
        )
        con.commit()


def list_tasks() -> list[dict[str, Any]]:
    return _rows("SELECT * FROM tasks ORDER BY due, title")


def count_tasks() -> int:
    row = _one("SELECT COUNT(*) AS n FROM tasks")
    return int(row["n"]) if row else 0


def get_task(page_id: str) -> dict[str, Any] | None:
    return _one("SELECT * FROM tasks WHERE page_id=?", (page_id,))


def create_run(run: dict[str, Any]) -> dict[str, Any]:
    with connect() as con:
        con.execute("BEGIN IMMEDIATE")
        active = con.execute(
            f"SELECT id FROM runs WHERE page_id=? AND status IN ({','.join('?' for _ in ACTIVE)})",
            (run["page_id"], *ACTIVE),
        ).fetchone()
        if active:
            con.rollback()
            raise OrchestratorError("이미 진행 중인 실행이 있습니다.")
        con.execute(
            """
            INSERT INTO runs(
                id, page_id, title, agent, status, prompt, error, started_at, finished_at,
                attempt, parent_run_id, executed, connected, branch, commit_sha, notion_note
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                run["id"],
                run["page_id"],
                run.get("title", ""),
                run.get("agent", ""),
                run["status"],
                run.get("prompt", ""),
                redact(run.get("error", "")),
                run.get("started_at"),
                run.get("finished_at"),
                run.get("attempt", 1),
                run.get("parent_run_id"),
                1 if run.get("executed") else 0,
                1 if run.get("connected") else 0,
                run.get("branch"),
                run.get("commit_sha"),
                run.get("notion_note"),
            ),
        )
        con.commit()
    found = get_run(run["id"])
    if not found:
        raise OrchestratorError("실행을 저장하지 못했습니다.")
    return found


def get_run(run_id: str) -> dict[str, Any] | None:
    return _one("SELECT * FROM runs WHERE id=?", (run_id,))


def update_run(run_id: str, **fields: Any) -> None:
    unknown = set(fields) - RUN_FIELDS
    if unknown:
        raise OrchestratorError("실행 필드를 갱신할 수 없습니다.")
    if "error" in fields and fields["error"] is not None:
        fields["error"] = redact(str(fields["error"]))[:2000]
    if "executed" in fields:
        fields["executed"] = 1 if fields["executed"] else 0
    if "connected" in fields:
        fields["connected"] = 1 if fields["connected"] else 0
    columns = ", ".join(f"{key}=?" for key in fields)
    with connect() as con:
        con.execute(f"UPDATE runs SET {columns} WHERE id=?", (*fields.values(), run_id))


def list_runs(limit: int = 80) -> list[dict[str, Any]]:
    return _rows("SELECT * FROM runs ORDER BY rowid DESC LIMIT ?", (limit,))


def create_approval(item: dict[str, Any]) -> dict[str, Any]:
    cost = item.get("cost")
    with connect() as con:
        con.execute(
            """
            INSERT INTO approvals(
                id, run_id, page_id, kind, reason, cost_json, status, note, created_at, decided_at
            ) VALUES (?, ?, ?, ?, ?, ?, 'pending', '', ?, NULL)
            """,
            (
                item["id"],
                item["run_id"],
                item["page_id"],
                item["kind"],
                redact(item.get("reason", ""))[:1000],
                json.dumps(cost, ensure_ascii=False) if cost else None,
                now_iso(),
            ),
        )
    found = get_approval(item["id"])
    if not found:
        raise OrchestratorError("승인 항목을 저장하지 못했습니다.")
    return found


def get_approval(approval_id: str) -> dict[str, Any] | None:
    return _one("SELECT * FROM approvals WHERE id=?", (approval_id,))


def list_approvals(limit: int = 80) -> list[dict[str, Any]]:
    return _rows("SELECT * FROM approvals ORDER BY created_at DESC LIMIT ?", (limit,))


def decide_approval(approval_id: str, status: str, note: str) -> bool:
    with connect() as con:
        cur = con.execute(
            "UPDATE approvals SET status=?, note=?, decided_at=? WHERE id=? AND status='pending'",
            (status, redact(note)[:500], now_iso(), approval_id),
        )
        return cur.rowcount == 1


def pending_approvals_for_run(run_id: str) -> list[dict[str, Any]]:
    return _rows("SELECT * FROM approvals WHERE run_id=? AND status='pending'", (run_id,))


def runs_with_status(statuses: tuple[str, ...]) -> list[dict[str, Any]]:
    marks = ",".join("?" for _ in statuses)
    return _rows(f"SELECT * FROM runs WHERE status IN ({marks})", statuses)


def set_task_status(page_id: str, status: str) -> None:
    with connect() as con:
        con.execute("UPDATE tasks SET status=? WHERE page_id=?", (status, page_id))


def add_asset(asset: dict[str, Any]) -> None:
    with connect() as con:
        con.execute(
            "INSERT INTO assets(id, run_id, page_id, path, kind, created_at) VALUES (?, ?, ?, ?, ?, ?)",
            (asset["id"], asset["run_id"], asset["page_id"], asset["path"], asset.get("kind", "file"), now_iso()),
        )


def list_assets(limit: int = 100) -> list[dict[str, Any]]:
    return _rows("SELECT * FROM assets ORDER BY created_at DESC LIMIT ?", (limit,))


def assets_for_run(run_id: str) -> list[dict[str, Any]]:
    return _rows("SELECT * FROM assets WHERE run_id=? ORDER BY created_at", (run_id,))


def get_asset(asset_id: str) -> dict[str, Any] | None:
    return _one("SELECT * FROM assets WHERE id=?", (asset_id,))


def add_log(run_id: str | None, level: str, message: str) -> None:
    with connect() as con:
        con.execute(
            "INSERT INTO logs(run_id, level, message, created_at) VALUES (?, ?, ?, ?)",
            (run_id, level, redact(message)[:2000], now_iso()),
        )


def list_logs(limit: int = 200) -> list[dict[str, Any]]:
    return _rows(
        "SELECT * FROM (SELECT * FROM logs ORDER BY id DESC LIMIT ?) ORDER BY id ASC",
        (limit,),
    )


def acquire_lock(key: str, agent: str, run_id: str) -> None:
    with connect() as con:
        con.execute("BEGIN IMMEDIATE")
        row = con.execute("SELECT agent, run_id FROM locks WHERE key=?", (key,)).fetchone()
        if row is None:
            con.execute(
                "INSERT INTO locks(key, agent, run_id, created_at) VALUES (?, ?, ?, ?)",
                (key, agent, run_id, now_iso()),
            )
            con.commit()
            return
        if row["run_id"] == run_id:
            con.commit()
            return
        holder = con.execute("SELECT status FROM runs WHERE id=?", (row["run_id"],)).fetchone()
        if holder and holder["status"] == "running":
            con.rollback()
            raise OrchestratorError(f"{row['agent']}가 코드 작업 경로를 사용 중입니다.")
        con.execute(
            "UPDATE locks SET agent=?, run_id=?, created_at=? WHERE key=?",
            (agent, run_id, now_iso(), key),
        )
        con.commit()


def release_lock(run_id: str) -> None:
    with connect() as con:
        con.execute("DELETE FROM locks WHERE run_id=?", (run_id,))
