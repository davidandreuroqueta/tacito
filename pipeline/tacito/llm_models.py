from __future__ import annotations

import json
import sys

from tacito import json_line, llm, llm_http, llm_keys
from tacito.cli_args import CommandParser, glue_values
from tacito.json_types import JsonObject
from tacito.llm_transport import request_json
from tacito.llm_types import LLMError

USAGE = "models [--provider claude-code|anthropic|openai-compatible] [--base-url URL]"
CLAUDE_CODE_ALIASES = ["haiku", "sonnet", "opus"]
TIMEOUT_S = 10.0
MAX_MODELS = 500


def _ids(data: JsonObject, name: str) -> list[str]:
    rows = data.get("data")
    if not isinstance(rows, list):
        raise LLMError(f"{name}: unexpected response shape")
    found = [str(r["id"]) for r in rows if isinstance(r, dict) and isinstance(r.get("id"), str)]
    return sorted(dict.fromkeys(found))[:MAX_MODELS]


def _anthropic(base_url: str | None) -> list[str]:
    sub = llm_http.settings()["anthropic"]
    api_key = llm_http.key(sub["api_key_secret"], "anthropic", required=True)
    if not api_key:
        raise LLMError(f"anthropic: missing api key (secret {sub['api_key_secret']})")
    url = (base_url or sub["base_url"]).rstrip("/") + "/v1/models?limit=1000"
    data = request_json("anthropic", url, headers=llm_http.anthropic_headers(api_key), body=None, timeout=TIMEOUT_S)
    return _ids(data, "anthropic")


def _openai_compatible(base_url: str | None) -> list[str]:
    sub = llm_http.settings()["openai_compatible"]
    root = base_url or sub.get("base_url")
    if not root:
        raise LLMError("openai-compatible: missing base_url")
    own_server = llm_keys.same_host(root, str(sub.get("base_url") or ""))
    headers = llm_http.openai_headers(sub["api_key_secret"] if own_server else None, required=False)
    data = request_json(
        "openai-compatible", root.rstrip("/") + "/models", headers=headers, body=None, timeout=TIMEOUT_S
    )
    return _ids(data, "openai-compatible")


def _configured() -> str | None:
    models = llm_http.settings().get("models") or {}
    chosen = models.get("default")
    return chosen if isinstance(chosen, str) and chosen else None


def suggested(provider: str, models: list[str]) -> str | None:
    preferred = {
        llm.Provider.CLAUDE_CODE: llm.CLAUDE_CODE_DEFAULT_MODEL,
        llm.Provider.ANTHROPIC: llm.ANTHROPIC_DEFAULT_MODEL,
    }.get(llm.Provider(provider))
    configured = _configured() if provider == llm.provider() else None
    for candidate in (configured, preferred):
        if candidate in models:
            return candidate
    return models[0] if models else None


def listing(provider: str, base_url: str | None = None) -> JsonObject:
    if provider not in tuple(llm.Provider):
        raise ValueError(f"unknown provider: {provider}")
    models: list[str] = []
    error: str | None = None
    try:
        if provider == llm.Provider.CLAUDE_CODE:
            models = list(CLAUDE_CODE_ALIASES)
        elif provider == llm.Provider.ANTHROPIC:
            models = _anthropic(base_url)
        else:
            models = _openai_compatible(base_url)
    except LLMError as e:
        error = json_line.error_text(str(e))
    return {
        "ok": True,
        "provider": provider,
        "models": models,
        "suggested": suggested(provider, models),
        "error": error,
    }


def main(args: list[str]) -> int:
    parser = CommandParser(USAGE)
    parser.add_argument("--provider")
    parser.add_argument("--base-url")
    try:
        parsed = parser.parse_args(glue_values(args, ("--provider", "--base-url")))
        provider = parsed.provider or llm.provider()
        if provider not in tuple(llm.Provider):
            raise ValueError(f"unknown provider: {provider}")
        if parsed.base_url is not None and not parsed.base_url.startswith(("http://", "https://")):
            raise ValueError("--base-url must start with http:// or https://")
    except ValueError as e:
        print(json.dumps({"ok": False, "error": json_line.error_text(str(e))}, ensure_ascii=False))
        return 2
    result = json_line.answer(lambda: listing(provider, parsed.base_url), sys.stdout)
    return 0 if result is not None else 1
