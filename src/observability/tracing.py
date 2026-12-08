import logging
import os
import threading
import time
from typing import Any

from langchain_core.callbacks import BaseCallbackHandler
from src.config import settings

logger = logging.getLogger("rag.telemetry")


def init_tracing() -> None:
    """Enable LangSmith tracing for every LLM/graph call."""
    if settings.langchain_api_key:
        # Legacy LANGCHAIN_* names and the newer LANGSMITH_* names; set both.
        for prefix in ("LANGCHAIN", "LANGSMITH"):
            os.environ[f"{prefix}_API_KEY"] = settings.langchain_api_key
            os.environ[f"{prefix}_PROJECT"] = settings.langchain_project
        os.environ["LANGCHAIN_TRACING_V2"] = settings.langchain_tracing_v2
        os.environ["LANGSMITH_TRACING"] = settings.langchain_tracing_v2


class UsageTracker(BaseCallbackHandler):
    """Per-request OpenAI telemetry: logs every LLM call and accumulates tokens/cost.

    Pass an instance as a callback (``config={"callbacks": [tracker]}``) and it
    sees every chat-model call in the graph (router, graders, generate).
    Prices are rough GPT-4o rates. Embedding calls are not reported by LangChain
    callbacks, so they are not counted.
    """
    PRICE_IN  = 0.005 / 1000   # USD per input token
    PRICE_OUT = 0.015 / 1000   # USD per output token

    def __init__(self):
        self.total_tokens = 0
        self.total_cost   = 0.0
        self.llm_calls    = 0
        self._lock   = threading.Lock()
        self._starts: dict = {}

    def record(self, prompt_tokens: int, completion_tokens: int):
        with self._lock:
            self.total_tokens += prompt_tokens + completion_tokens
            self.total_cost   += (
                prompt_tokens  * self.PRICE_IN +
                completion_tokens * self.PRICE_OUT
            )

    # --- LangChain callback hooks -------------------------------------------
    def on_chat_model_start(self, serialized, messages, *, run_id, **kwargs: Any):
        self._starts[run_id] = time.perf_counter()

    def on_llm_start(self, serialized, prompts, *, run_id, **kwargs: Any):
        self._starts[run_id] = time.perf_counter()

    def on_llm_end(self, response, *, run_id, **kwargs: Any):
        started = self._starts.pop(run_id, None)
        latency_ms = round((time.perf_counter() - started) * 1000) if started else None
        prompt, completion, model = self._extract(response)
        self.record(prompt, completion)
        with self._lock:
            self.llm_calls += 1
        logger.info(
            "openai_call model=%s prompt_tokens=%d completion_tokens=%d latency_ms=%s",
            model, prompt, completion, latency_ms,
        )

    def on_llm_error(self, error, *, run_id, **kwargs: Any):
        self._starts.pop(run_id, None)
        logger.error("openai_call_failed error=%s: %s", type(error).__name__, error)

    @staticmethod
    def _extract(response) -> tuple[int, int, str]:
        """Return (prompt_tokens, completion_tokens, model_name) from an LLMResult."""
        prompt = completion = 0
        model = (response.llm_output or {}).get("model_name", "unknown")
        for gens in response.generations:
            for g in gens:
                msg = getattr(g, "message", None)
                usage = getattr(msg, "usage_metadata", None)
                if usage:
                    prompt     += usage.get("input_tokens", 0)
                    completion += usage.get("output_tokens", 0)
                    meta = getattr(msg, "response_metadata", None) or {}
                    model = meta.get("model_name", model)
        if not (prompt or completion):
            u = (response.llm_output or {}).get("token_usage") or {}
            prompt, completion = u.get("prompt_tokens", 0), u.get("completion_tokens", 0)
        return prompt, completion, model

    def summary(self) -> dict:
        return {
            "total_tokens": self.total_tokens,
            "estimated_cost_usd": round(self.total_cost, 6),
            "llm_calls": self.llm_calls,
        }
