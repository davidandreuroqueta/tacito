from __future__ import annotations

from tacito import config, secrets
from tacito.json_types import JsonObject
from tacito.llm_transport import HTTPStatusError, request_json
from tacito.llm_types import LLMError, Reply, Request, Usage, as_float, as_int, total
from tacito.messages import message

__all__ = ["LLMError", "Request"]

ANTHROPIC_VERSION = "2023-06-01"
BAD_REQUEST = 400
EPHEMERAL = {"type": "ephemeral"}


def settings() -> JsonObject:
    llm_settings: JsonObject = config.current()["llm"]
    return llm_settings


def key(secret_name: str | None, name: str, *, required: bool) -> str | None:
    if not secret_name:
        return None
    try:
        return secrets.secret(secret_name)
    except RuntimeError:
        if required:
            raise LLMError(message("no_api_key", provider=name, secret=secret_name)) from None
        return None


def anthropic_headers(api_key: str) -> dict[str, str]:
    return {"x-api-key": api_key, "anthropic-version": ANTHROPIC_VERSION}


def _cached(content: str) -> list[JsonObject]:
    return [{"type": "text", "text": content, "cache_control": EPHEMERAL}]


def anthropic_messages(request: Request) -> list[JsonObject]:
    messages: list[JsonObject] = [dict(m) for m in request.history]
    messages.append({"role": "user", "content": request.user})
    if request.cache:
        messages[0] = {"role": "user", "content": _cached(str(messages[0]["content"]))}
        messages[-1] = {"role": "user", "content": _cached(request.user)}
    return messages


def anthropic_usage(data: JsonObject) -> Usage:
    usage = data.get("usage")
    if not isinstance(usage, dict):
        return Usage()
    cache_read = as_int(usage.get("cache_read_input_tokens"))
    return Usage(
        input_tokens=total(
            as_int(usage.get("input_tokens")), as_int(usage.get("cache_creation_input_tokens")), cache_read
        ),
        output_tokens=as_int(usage.get("output_tokens")),
        cache_read_tokens=cache_read,
    )


def anthropic(request: Request) -> Reply:
    cfg = settings()
    sub = cfg["anthropic"]
    api_key = key(sub["api_key_secret"], "anthropic", required=True)
    if not api_key:
        raise LLMError(message("no_api_key", provider="anthropic", secret=sub["api_key_secret"]))
    body = {
        "model": request.model,
        "max_tokens": cfg["max_tokens"],
        "system": request.system,
        "messages": anthropic_messages(request),
    }
    data = request_json(
        "anthropic",
        sub["base_url"].rstrip("/") + "/v1/messages",
        headers=anthropic_headers(api_key),
        body=body,
        timeout=request.timeout,
    )
    if data.get("stop_reason") == "max_tokens":
        raise LLMError(message("response_cut", provider="anthropic"))
    try:
        text = "".join(b["text"] for b in data["content"] if b.get("type") == "text")
    except (KeyError, TypeError, AttributeError):
        raise LLMError(message("response_unexpected", provider="anthropic")) from None
    return Reply(text, anthropic_usage(data))


def _openai_post(url: str, *, headers: dict[str, str], body: JsonObject, timeout: float) -> JsonObject:
    try:
        return request_json("openai-compatible", url, headers=headers, body=body, timeout=timeout)
    except HTTPStatusError as e:
        if e.code != BAD_REQUEST or "max_tokens" not in e.detail:
            raise
    body["max_completion_tokens"] = body.pop("max_tokens")
    return request_json("openai-compatible", url, headers=headers, body=body, timeout=timeout)


def _openai_content(data: JsonObject) -> str:
    try:
        choice = data["choices"][0]
        if choice.get("finish_reason") == "length":
            raise LLMError(message("response_cut", provider="openai-compatible"))
        content = choice["message"]["content"]
    except (KeyError, IndexError, TypeError, AttributeError):
        raise LLMError(message("response_unexpected", provider="openai-compatible")) from None
    if not isinstance(content, str):
        raise LLMError(message("response_unexpected", provider="openai-compatible"))
    return content


def openai_usage(data: JsonObject) -> Usage:
    usage = data.get("usage")
    if not isinstance(usage, dict):
        return Usage()
    details = usage.get("prompt_tokens_details")
    cached = as_int(details.get("cached_tokens")) if isinstance(details, dict) else None
    return Usage(
        input_tokens=as_int(usage.get("prompt_tokens")),
        output_tokens=as_int(usage.get("completion_tokens")),
        cache_read_tokens=cached,
        cost_usd=as_float(usage.get("cost")),
    )


def openai_headers(secret_name: str | None, *, required: bool) -> dict[str, str]:
    api_key = key(secret_name, "openai-compatible", required=required)
    return {"Authorization": f"Bearer {api_key}"} if api_key else {}


def openai_compatible(request: Request) -> Reply:
    cfg = settings()
    sub = cfg["openai_compatible"]
    headers = openai_headers(sub["api_key_secret"], required=True)
    messages = [{"role": "system", "content": request.system}, *request.history]
    body = {
        "model": request.model,
        "max_tokens": cfg["max_tokens"],
        "messages": [*messages, {"role": "user", "content": request.user}],
    }
    url = sub["base_url"].rstrip("/") + "/chat/completions"
    data = _openai_post(url, headers=headers, body=body, timeout=request.timeout)
    return Reply(_openai_content(data), openai_usage(data))
