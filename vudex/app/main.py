import re
from contextlib import asynccontextmanager
from pathlib import Path

from fastapi import FastAPI, HTTPException, Request
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from app import db
from app.config import PAGE_ID, ROOT, host, port
from app.engine import Engine
from app.errors import OrchestratorError
from app.files import open_allowed
from app.security import redact

HEX_ID = re.compile(r"^[0-9a-f]{32}$")
STATIC = ROOT / "static"
SAFE_MEDIA = {".png", ".jpg", ".jpeg", ".webp", ".gif", ".mp4", ".webm"}
CSP = (
    "default-src 'self'; script-src 'self' https://cdn.tailwindcss.com; "
    "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; font-src https://fonts.gstatic.com; "
    "img-src 'self' data:; media-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'"
)


class Note(BaseModel):
    note: str = Field(default="", max_length=500)


def create_app(engine: Engine | None = None) -> FastAPI:
    eng = engine or Engine()

    @asynccontextmanager
    async def lifespan(_: FastAPI):
        await eng.startup()
        yield
        await eng.shutdown()

    app = FastAPI(title="VUDEX AI Orchestrator", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
    app.state.engine = eng

    @app.middleware("http")
    async def guard(request: Request, call_next):
        if request.method not in ("GET", "HEAD") and request.headers.get("x-vudex") != "1":
            return JSONResponse({"error": "요청이 거부되었습니다 (X-VUDEX 헤더 필요)."}, status_code=403)
        response = await call_next(request)
        response.headers["Content-Security-Policy"] = CSP
        response.headers["X-Content-Type-Options"] = "nosniff"
        response.headers["X-Frame-Options"] = "DENY"
        response.headers["Referrer-Policy"] = "no-referrer"
        response.headers["Cache-Control"] = "no-store"
        return response

    @app.exception_handler(OrchestratorError)
    async def orchestrator_error(_: Request, exc: OrchestratorError):
        return JSONResponse({"error": redact(str(exc))[:500]}, status_code=400)

    def _hex(value: str) -> str:
        if not HEX_ID.fullmatch(value):
            raise HTTPException(status_code=400, detail="잘못된 ID")
        return value

    def _page(value: str) -> str:
        if not re.fullmatch(PAGE_ID, value):
            raise HTTPException(status_code=400, detail="잘못된 Notion 페이지 ID")
        return value

    @app.get("/")
    async def index():
        return FileResponse(STATIC / "index.html")

    @app.get("/api/state")
    async def state():
        return eng.state()

    @app.post("/api/sync")
    async def sync():
        return await eng.sync()

    @app.post("/api/mission")
    async def mission():
        return eng.generate_mission()

    @app.post("/api/run-today")
    async def run_today():
        return await eng.run_today()

    @app.post("/api/tasks/{page_id}/run")
    async def run_task(page_id: str):
        return await eng.start_run(_page(page_id))

    @app.post("/api/approvals/{approval_id}/approve")
    async def approve(approval_id: str, body: Note | None = None):
        return await eng.approve(_hex(approval_id), (body or Note()).note)

    @app.post("/api/approvals/{approval_id}/reject")
    async def reject(approval_id: str, body: Note | None = None):
        return await eng.reject(_hex(approval_id), (body or Note()).note)

    @app.post("/api/runs/{run_id}/retry")
    async def retry(run_id: str):
        return await eng.retry(_hex(run_id))

    @app.post("/api/runs/{run_id}/stop")
    async def stop(run_id: str):
        return await eng.stop(_hex(run_id))

    @app.get("/api/assets/{asset_id}")
    async def asset(asset_id: str):
        found = db.get_asset(_hex(asset_id))
        if not found:
            raise HTTPException(status_code=404, detail="파일이 없습니다.")
        try:
            path = open_allowed(Path(found["path"]))
        except (PermissionError, FileNotFoundError):
            raise HTTPException(status_code=404, detail="파일을 열 수 없습니다.") from None
        media = None if path.suffix.lower() in SAFE_MEDIA else "text/plain; charset=utf-8"
        return FileResponse(path, media_type=media, filename=path.name, content_disposition_type="inline")

    app.mount("/static", StaticFiles(directory=STATIC), name="static")
    return app


app = create_app()


if __name__ == "__main__":
    import uvicorn

    uvicorn.run("app.main:app", host=host(), port=port(), reload=False)
