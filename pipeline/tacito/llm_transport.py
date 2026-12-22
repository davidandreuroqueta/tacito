from __future__ import annotations

import contextlib
import json
import socket
import time
import urllib.error
import urllib.request
from typing import Protocol

from tacito.json_types import JsonObject
from tacito.llm_types import LLMError
from tacito.messages import message

MAX_RESPONSE_BYTES = 1_000_000
MAX_ERROR_DETAIL = 4096
READ_CHUNK = 65536


class _Body(Protocol):
    def read1(self, n: int = ..., /) -> bytes: ...


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args: object, **kwargs: object) -> None:
        return None


_OPENER = urllib.request.build_opener(_NoRedirect)


class HTTPStatusError(LLMError):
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


def _status_error(name: str, e: urllib.error.HTTPError, deadline: float) -> HTTPStatusError:
    try:
        detail = _read_within(e, deadline, MAX_ERROR_DETAIL).decode("utf-8", "replace")
    except (TimeoutError, OSError, ValueError, AttributeError):
        detail = ""
    e.close()
    return HTTPStatusError(message("http_status", provider=name, code=e.code), e.code, detail)


def _send(name: str, req: urllib.request.Request, timeout: float) -> bytes:
    deadline = time.monotonic() + timeout
    try:
        with _OPENER.open(req, timeout=timeout) as resp:
            return _read_within(resp, deadline, MAX_RESPONSE_BYTES + 1)
    except urllib.error.HTTPError as e:
        raise _status_error(name, e, deadline) from None
    except TimeoutError:
        raise LLMError(message("timed_out", provider=name)) from None
    except urllib.error.URLError as e:
        if isinstance(e.reason, (socket.timeout, TimeoutError)):
            raise LLMError(message("timed_out", provider=name)) from None
        raise LLMError(message("connection_failed", provider=name)) from None
    except (OSError, ValueError):
        raise LLMError(message("connection_failed", provider=name)) from None


def request_json(
    name: str, url: str, *, headers: dict[str, str], body: JsonObject | None, timeout: float
) -> JsonObject:
    data = json.dumps(body).encode() if body is not None else None
    req = urllib.request.Request(
        url,
        data=data,
        method="POST" if body is not None else "GET",
        headers={"Content-Type": "application/json", **headers} if body is not None else headers,
    )
    raw = _send(name, req, timeout)
    if len(raw) > MAX_RESPONSE_BYTES:
        raise LLMError(message("response_too_large", provider=name))
    try:
        parsed = json.loads(raw)
    except ValueError:
        raise LLMError(message("response_not_json", provider=name)) from None
    if not isinstance(parsed, dict):
        raise LLMError(message("response_unexpected", provider=name))
    return parsed
