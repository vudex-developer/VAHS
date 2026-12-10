from app.adapters.base import Adapter, AgentResult, RunContext
from app.adapters.claude import ClaudeAdapter
from app.adapters.codex import CodexAdapter
from app.adapters.gpt import GptAdapter
from app.adapters.vugen import VugenAdapter


def default_adapters() -> dict[str, Adapter]:
    return {item.name: item for item in (GptAdapter(), CodexAdapter(), ClaudeAdapter(), VugenAdapter())}


__all__ = ["Adapter", "AgentResult", "RunContext", "default_adapters"]
