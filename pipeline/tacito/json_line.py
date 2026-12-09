from __future__ import annotations

import contextlib
import json
import sys
from collections.abc import Callable
from typing import TextIO

from tacito.json_types import JsonObject

MAX_ERROR_CHARS = 300


def error_text(text: str) -> str:
    return text[:MAX_ERROR_CHARS]


def answer(produce: Callable[[], JsonObject], out: TextIO) -> JsonObject | None:
    try:
        with contextlib.redirect_stdout(sys.stderr):
            result = produce()
    except Exception as e:
        error = error_text(str(e)) or type(e).__name__
        print(json.dumps({"ok": False, "error": error}, ensure_ascii=False), file=out)
        return None
    print(json.dumps(result, ensure_ascii=False), file=out)
    return result
