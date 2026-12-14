from __future__ import annotations

from collections.abc import Callable

from tacito import llm_models, llm_usage_report

LLM_COMMANDS: dict[str, Callable[[list[str]], int]] = {
    "usage": llm_usage_report.main,
    "models": llm_models.main,
}
