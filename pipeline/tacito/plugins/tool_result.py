from __future__ import annotations

import json
import re
from typing import TYPE_CHECKING

from tacito.json_types import JsonObject
from tacito.plugins.launch import LIMIT_BYTES, AnswerError

if TYPE_CHECKING:
    from mcp.types import CallToolResult

MAX_TOOL_ERROR = 120
ARGUMENT_ECHO = re.compile(r"\b(?:input_value|input|arguments|args|payload)\s*[=:].*", re.IGNORECASE)


def _tool_error(text: str) -> AnswerError:
    line = next((ln.strip() for ln in text.splitlines() if ln.strip()), "")
    line = ARGUMENT_ECHO.sub("", line)[:MAX_TOOL_ERROR].rstrip(" [({,;:")
    return AnswerError(f"tool error: {line}" if line else "tool error")


def parse(result: CallToolResult) -> JsonObject | AnswerError:
    texts = [str(getattr(b, "text", "")) for b in result.content if getattr(b, "type", None) == "text"]
    if result.is_error:
        return _tool_error(texts[0] if texts else "")
    if any(len(t.encode()) > LIMIT_BYTES for t in texts):
        return AnswerError("output over 1 MB")
    if isinstance(result.structured_content, dict):
        return result.structured_content
    try:
        parsed = json.loads(texts[0]) if texts else None
    except ValueError:
        parsed = None
    return parsed if isinstance(parsed, dict) else AnswerError("tool returned no JSON object")
