from __future__ import annotations

import contextlib
import json
import socket
import time
import urllib.error
import urllib.request
from dataclasses import dataclass
from typing import Protocol

from tacito import config, secrets
from tacito.json_types import JsonObject

MAX_RESPONSE_BYTES = 1_000_000
MAX_ERROR_DETAIL = 4096
READ_CHUNK = 65536
ANTHROPIC_VERSION = "2023-06-01"
BAD_REQUEST = 400


class LLMError(RuntimeError):
    pass


@dataclass(frozen=True)
class Request:
    model: str
    system: str
    user: str
    timeout: float


class _Body(Protocol):
    def read1(self, n: int = ..., /) -> bytes: ...


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args: object, **kwargs: object) -> None:
        return None


_OPENER = urllib.request.build_opener(_NoRedirect)


def settings() -> JsonObject:
    llm_settings: JsonObject = config.current()["llm"]
    return llm_settings


class _HTTPStatusError(LLMError):
    def __init__(self, message: str, code: int, detail: str) -> None:
        super().__init__(message)
        self.code = code
        self.detail = detail


def _read_within(resp: _Body, deadline: float, limit: int) -> bytes:
    chunks: list[bytes] = []
    size = 0
    while True:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise TimeoutError
        sock = getattr(getattr(getattr(resp, "fp", None), "raw", None), "_sock", None)
        if sock is not None:
            with contextlib.suppress(AttributeError, OSError):
                sock.settimeout(remaining)
        chunk = resp.read1(READ_CHUNK)
        if not chunk:
            return b"".join(chunks)
        chunks.append(chunk)
        size += len(chunk)
        if size > limit:
            return b"".join(chunks)


def _status_error(name: str, e: urllib.error.HTTPError, deadline: float) -> _HTTPStatusError:
    try:
        detail = _read_within(e, deadline, MAX_ERROR_DETAIL).decode("utf-8", "replace")
    except (TimeoutError, OSError, ValueError, AttributeError):
        detail = ""
    e.close()
    return _HTTPStatusError(f"{name}: http {e.code}", e.code, detail)


def _send(name: str, req: urllib.request.Request, timeout: float) -> bytes:
    deadline = time.monotonic() + timeout
    try:
        with _OPENER.open(req, timeout=timeout) as resp:
            return _read_within(resp, deadline, MAX_RESPONSE_BYTES + 1)
    except urllib.error.HTTPError as e:
        raise _status_error(name, e, deadline) from None
    except TimeoutError:
        raise LLMError(f"{name}: timed out") from None
    except urllib.error.URLError as e:
        if isinstance(e.reason, (socket.timeout, TimeoutError)):
            raise LLMError(f"{name}: timed out") from None
        raise LLMError(f"{name}: connection failed") from None
    except OSError:
        raise LLMError(f"{name}: connection failed") from None


def _post_json(name: str, url: str, *, headers: dict[str, str], body: JsonObject, timeout: float) -> JsonObject:
    req = urllib.request.Request(
        url, data=json.dumps(body).encode(), method="POST", headers={"Content-Type": "application/json", **headers}
    )
    raw = _send(name, req, timeout)
    if len(raw) > MAX_RESPONSE_BYTES:
        raise LLMError(f"{name}: response too large")
    try:
        data = json.loads(raw)
    except ValueError:
        raise LLMError(f"{name}: response is not valid json") from None
    if not isinstance(data, dict):
        raise LLMError(f"{name}: unexpected response shape")
    return data


def key(secret_name: str | None, name: str, *, required: bool) -> str | None:
    if not secret_name:
        return None
    try:
        return secrets.secret(secret_name)
    except RuntimeError:
        if required:
            raise LLMError(f"{name}: missing api key (secret {secret_name})") from None
        return None


def anthropic(request: Request) -> str:
    cfg = settings()
    sub = cfg["anthropic"]
    api_key = key(sub["api_key_secret"], "anthropic", required=True)
    if not api_key:
        raise LLMError(f"anthropic: missing api key (secret {sub['api_key_secret']})")
    body = {
        "model": request.model,
        "max_tokens": cfg["max_tokens"],
        "system": request.system,
        "messages": [{"role": "user", "content": request.user}],
    }
    data = _post_json(
        "anthropic",
        sub["base_url"].rstrip("/") + "/v1/messages",
        headers={"x-api-key": api_key, "anthropic-version": ANTHROPIC_VERSION},
        body=body,
        timeout=request.timeout,
    )
    if data.get("stop_reason") == "max_tokens":
        raise LLMError("anthropic: response truncated (max_tokens)")
    try:
        return "".join(b["text"] for b in data["content"] if b.get("type") == "text")
    except (KeyError, TypeError, AttributeError):
        raise LLMError("anthropic: unexpected response shape") from None


def _openai_post(url: str, *, headers: dict[str, str], body: JsonObject, timeout: float) -> JsonObject:
    try:
        return _post_json("openai-compatible", url, headers=headers, body=body, timeout=timeout)
    except _HTTPStatusError as e:
        if e.code != BAD_REQUEST or "max_tokens" not in e.detail:
            raise
    body["max_completion_tokens"] = body.pop("max_tokens")
    return _post_json("openai-compatible", url, headers=headers, body=body, timeout=timeout)


def _openai_content(data: JsonObject) -> str:
    try:
        choice = data["choices"][0]
        if choice.get("finish_reason") == "length":
            raise LLMError("openai-compatible: response truncated (max_tokens)")
        content = choice["message"]["content"]
    except (KeyError, IndexError, TypeError, AttributeError):
        raise LLMError("openai-compatible: unexpected response shape") from None
    if not isinstance(content, str):
        raise LLMError("openai-compatible: unexpected response shape")
    return content


def openai_compatible(request: Request) -> str:
    cfg = settings()
    sub = cfg["openai_compatible"]
    api_key = key(sub["api_key_secret"], "openai-compatible", required=True)
    headers = {"Authorization": f"Bearer {api_key}"} if api_key else {}
    body = {
        "model": request.model,
        "max_tokens": cfg["max_tokens"],
        "messages": [{"role": "system", "content": request.system}, {"role": "user", "content": request.user}],
    }
    url = sub["base_url"].rstrip("/") + "/chat/completions"
    return _openai_content(_openai_post(url, headers=headers, body=body, timeout=request.timeout))
