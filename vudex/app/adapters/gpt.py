import httpx

from app.adapters.base import Adapter, AgentResult, RunContext
from app.config import openai_key, openai_model
from app.errors import OrchestratorError
from app.security import redact

API = "https://api.openai.com/v1"


class GptAdapter(Adapter):
    name = "gpt"
    label = "GPT"
    roles = "사업 · 운영 · 마케팅 · 세일즈 · 문서"

    def configured(self) -> bool:
        return bool(openai_key())

    def _headers(self) -> dict[str, str]:
        return {"Authorization": f"Bearer {openai_key()}", "Content-Type": "application/json"}

    async def check(self) -> bool:
        if not openai_key():
            return self._mark(False, "OPENAI_API_KEY가 설정되어 있지 않습니다.")
        try:
            async with httpx.AsyncClient(timeout=15) as client:
                response = await client.get(f"{API}/models/{openai_model()}", headers=self._headers())
        except httpx.HTTPError as exc:
            return self._mark(False, f"OpenAI 연결 실패: {type(exc).__name__}")
        if response.status_code != 200:
            return self._mark(False, f"OpenAI 키/모델 확인 실패 (HTTP {response.status_code})")
        return self._mark(True, f"모델 {openai_model()} 확인됨")

    async def run(self, prompt: str, ctx: RunContext) -> AgentResult:
        body = {"model": openai_model(), "input": prompt}
        try:
            async with httpx.AsyncClient(timeout=120) as client:
                response = await client.post(f"{API}/responses", headers=self._headers(), json=body)
        except httpx.HTTPError as exc:
            raise OrchestratorError(f"OpenAI 요청 실패: {type(exc).__name__}") from None
        if response.status_code >= 400:
            try:
                message = response.json().get("error", {}).get("message", "")
            except ValueError:
                message = ""
            raise OrchestratorError(redact(f"OpenAI {response.status_code}: {message}")[:400])
        data = response.json()
        text = data.get("output_text") or _collect(data)
        if not text.strip():
            raise OrchestratorError("OpenAI 응답에 텍스트가 없습니다.")
        return AgentResult(text=text, meta={"model": data.get("model"), "response_id": data.get("id")})


def _collect(data: dict) -> str:
    parts = []
    for item in data.get("output", []) or []:
        for content in item.get("content", []) or []:
            if content.get("type") in ("output_text", "text"):
                parts.append(content.get("text", ""))
    return "\n".join(parts)
