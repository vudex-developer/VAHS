"""VUGEN adapter.

The HTTP contract below is an assumption, not a published VUGEN API. Before real use,
match these paths and fields to the actual VUGEN API:

    GET  {VUGEN_API_BASE}/v1/health                      -> 200
    POST {VUGEN_API_BASE}/v1/estimate  {prompt, kind}    -> {estimate_id, amount, currency, credits}
    POST {VUGEN_API_BASE}/v1/generate  {prompt, kind, estimate_id}
                                                         -> {assets: [{url, filename}]}

Generation is paid, so the engine only calls `run` after the Founder approved the estimate.
"""

import re
from urllib.parse import urlparse

import httpx

from app.adapters.base import Adapter, AgentResult, RunContext
from app.config import vugen_base, vugen_key
from app.errors import OrchestratorError
from app.security import redact

_SAFE_NAME = re.compile(r"[^A-Za-z0-9._-]+")


def media_kind(task: dict) -> str:
    text = f"{task.get('title', '')} {task.get('category', '')} {task.get('done_when', '')}"
    return "video" if re.search(r"영상|비디오|video|릴스|숏폼", text, re.I) else "image"


class VugenAdapter(Adapter):
    name = "vugen"
    label = "VUGEN"
    roles = "이미지 · 영상 생성 (유료, 승인 필요)"
    needs_estimate = True

    def configured(self) -> bool:
        return bool(vugen_base() and vugen_key())

    def _headers(self) -> dict[str, str]:
        return {"Authorization": f"Bearer {vugen_key()}", "Content-Type": "application/json"}

    async def _post(self, path: str, body: dict) -> dict:
        try:
            async with httpx.AsyncClient(timeout=120) as client:
                response = await client.post(f"{vugen_base()}{path}", headers=self._headers(), json=body)
        except httpx.HTTPError as exc:
            raise OrchestratorError(f"VUGEN 요청 실패: {type(exc).__name__}") from None
        if response.status_code >= 400:
            raise OrchestratorError(redact(f"VUGEN {response.status_code}: {response.text[:200]}"))
        try:
            return response.json()
        except ValueError:
            raise OrchestratorError("VUGEN 응답이 JSON이 아닙니다.") from None

    async def check(self) -> bool:
        if not self.configured():
            return self._mark(False, "VUGEN_API_BASE / VUGEN_API_KEY가 설정되어 있지 않습니다.")
        try:
            async with httpx.AsyncClient(timeout=15) as client:
                response = await client.get(f"{vugen_base()}/v1/health", headers=self._headers())
        except httpx.HTTPError as exc:
            return self._mark(False, f"VUGEN 연결 실패: {type(exc).__name__}")
        if response.status_code != 200:
            return self._mark(False, f"VUGEN 상태 확인 실패 (HTTP {response.status_code})")
        return self._mark(True, "VUGEN API 응답 확인 (계약은 실제 API와 대조 필요)")

    async def estimate(self, prompt: str, ctx: RunContext) -> dict:
        data = await self._post("/v1/estimate", {"prompt": prompt, "kind": media_kind(ctx.task)})
        if "amount" not in data and "credits" not in data:
            raise OrchestratorError("VUGEN 비용 견적에 금액이 없습니다.")
        return {
            "estimate_id": data.get("estimate_id"),
            "amount": data.get("amount"),
            "currency": data.get("currency"),
            "credits": data.get("credits"),
            "kind": media_kind(ctx.task),
        }

    async def run(self, prompt: str, ctx: RunContext) -> AgentResult:
        if not ctx.cost:
            raise OrchestratorError("승인된 VUGEN 비용 견적 없이 생성할 수 없습니다.")
        data = await self._post(
            "/v1/generate",
            {"prompt": prompt, "kind": ctx.cost.get("kind"), "estimate_id": ctx.cost.get("estimate_id")},
        )
        allowed_host = urlparse(vugen_base()).netloc
        files: list[tuple[str, bytes]] = []
        async with httpx.AsyncClient(timeout=120) as client:
            for index, item in enumerate(data.get("assets", []) or []):
                url = str(item.get("url", ""))
                if urlparse(url).netloc != allowed_host:
                    raise OrchestratorError("VUGEN 결과 URL이 허용된 호스트가 아닙니다.")
                response = await client.get(url, headers=self._headers())
                response.raise_for_status()
                name = _SAFE_NAME.sub("_", str(item.get("filename") or f"asset-{index}")).lstrip("._")
                files.append((name or f"asset-{index}", response.content))
        if not files:
            raise OrchestratorError("VUGEN이 생성 결과를 반환하지 않았습니다.")
        return AgentResult(text=f"VUGEN 생성 파일 {len(files)}개", files=files, meta={"cost": ctx.cost})
