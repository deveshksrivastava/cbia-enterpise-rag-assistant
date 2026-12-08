import uuid

from langchain_core.messages import AIMessage
from langchain_core.outputs import ChatGeneration, LLMResult

from src.observability.tracing import UsageTracker


def _result(input_tokens: int, output_tokens: int) -> LLMResult:
    msg = AIMessage(
        content="hi",
        usage_metadata={
            "input_tokens": input_tokens,
            "output_tokens": output_tokens,
            "total_tokens": input_tokens + output_tokens,
        },
        response_metadata={"model_name": "gpt-4.1"},
    )
    return LLMResult(generations=[[ChatGeneration(message=msg)]])


def test_tracker_accumulates_across_calls():
    t = UsageTracker()
    for tokens in [(1000, 200), (500, 100)]:
        rid = uuid.uuid4()
        t.on_chat_model_start({}, [[]], run_id=rid)
        t.on_llm_end(_result(*tokens), run_id=rid)
    s = t.summary()
    assert s["total_tokens"] == 1800
    assert s["llm_calls"] == 2
    assert s["estimated_cost_usd"] == round(1500 * t.PRICE_IN + 300 * t.PRICE_OUT, 6)


def test_tracker_falls_back_to_llm_output_token_usage():
    t = UsageTracker()
    res = LLMResult(
        generations=[[]],
        llm_output={"token_usage": {"prompt_tokens": 10, "completion_tokens": 5}},
    )
    t.on_llm_end(res, run_id=uuid.uuid4())
    assert t.summary()["total_tokens"] == 15


def test_tracker_error_does_not_count_call():
    t = UsageTracker()
    rid = uuid.uuid4()
    t.on_chat_model_start({}, [[]], run_id=rid)
    t.on_llm_error(RuntimeError("boom"), run_id=rid)
    assert t.summary()["llm_calls"] == 0
