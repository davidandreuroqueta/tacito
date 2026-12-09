import json
import sys
from collections.abc import Callable
from enum import IntEnum, StrEnum
from typing import BinaryIO, TextIO

from tacito.json_types import JsonObject

MAX_LINE = 1_000_000
PROTOCOL_VERSIONS = ("2025-06-18", "2025-03-26", "2024-11-05")

Answer = Callable[[object, JsonObject], JsonObject]


class ErrorCode(IntEnum):
    PARSE_ERROR = -32700
    INVALID_REQUEST = -32600
    METHOD_NOT_FOUND = -32601
    INVALID_PARAMS = -32602
    INTERNAL_ERROR = -32603


class Method(StrEnum):
    INITIALIZE = "initialize"
    PING = "ping"
    TOOLS_LIST = "tools/list"
    TOOLS_CALL = "tools/call"


class InvalidParams(ValueError):
    pass


class UnknownMethod(LookupError):
    pass


def initialize(params: JsonObject) -> JsonObject:
    asked = params.get("protocolVersion")
    return {
        "protocolVersion": asked if asked in PROTOCOL_VERSIONS else PROTOCOL_VERSIONS[0],
        "capabilities": {"tools": {}},
        "serverInfo": {"name": "tacito", "version": "1.0.0"},
    }


def _error(ident: object, code: ErrorCode, message: str) -> JsonObject:
    return {"jsonrpc": "2.0", "id": ident, "error": {"code": int(code), "message": message}}


def handle(message: object, answer: Answer) -> JsonObject | None:
    if not isinstance(message, dict) or message.get("jsonrpc") != "2.0":
        return _error(None, ErrorCode.INVALID_REQUEST, "invalid request")
    if "id" not in message:
        return None
    ident, params = message["id"], message.get("params") or {}
    if not isinstance(params, dict):
        return _error(ident, ErrorCode.INVALID_PARAMS, "params must be an object")
    try:
        return {"jsonrpc": "2.0", "id": ident, "result": answer(message.get("method"), params)}
    except UnknownMethod:
        return _error(ident, ErrorCode.METHOD_NOT_FOUND, "unknown method")
    except InvalidParams as e:
        return _error(ident, ErrorCode.INVALID_PARAMS, str(e))
    except Exception as e:
        print(f"mcp: {type(e).__name__} while answering", file=sys.stderr)
        return _error(ident, ErrorCode.INTERNAL_ERROR, "internal error")


def _read_line(stream: BinaryIO) -> bytes | None:
    line = stream.readline(MAX_LINE + 1)
    if len(line) <= MAX_LINE or line.endswith(b"\n"):
        return line
    while line and not line.endswith(b"\n"):
        line = stream.readline(MAX_LINE)
    return None


def _reply_to(line: bytes | None, answer: Answer) -> JsonObject | None:
    if line is None:
        return _error(None, ErrorCode.PARSE_ERROR, "message too long")
    try:
        message = json.loads(line)
    except (ValueError, RecursionError):
        return _error(None, ErrorCode.PARSE_ERROR, "invalid JSON")
    return handle(message, answer)


def serve(stdin: BinaryIO, stdout: TextIO, answer: Answer) -> None:
    while (line := _read_line(stdin)) != b"":
        if line is not None and not line.strip():
            continue
        reply = _reply_to(line, answer)
        if reply is not None:
            stdout.write(json.dumps(reply, ensure_ascii=False) + "\n")
            stdout.flush()
