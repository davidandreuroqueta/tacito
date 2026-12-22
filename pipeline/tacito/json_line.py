from __future__ import annotations

import contextlib
import json
import sys
from collections.abc import Callable
from typing import TextIO

from tacito import messages
from tacito.json_types import JsonObject

MAX_ERROR_CHARS = 300

Produce = Callable[[], JsonObject]


def error_text(text: str) -> str:
    return text[:MAX_ERROR_CHARS]


def reason(error: Exception) -> JsonObject:
    english = error_text(str(error)) or type(error).__name__
    said = error_text(messages.shown(error)) or english
    return {"error": said} if said == english else {"error": said, "error_en": english}


def failure(error: Exception) -> JsonObject:
    return {"ok": False, **reason(error)}


def write(line: JsonObject, out: TextIO | None = None) -> None:
    print(json.dumps(line, ensure_ascii=False), file=out)


def answer(produce: Produce, out: TextIO) -> JsonObject | None:
    try:
        with contextlib.redirect_stdout(sys.stderr):
            result = produce()
    except Exception as e:
        write(failure(e), out)
        return None
    write(result, out)
    return result


def run(command: Callable[[list[str]], Produce], args: list[str]) -> int:
    try:
        produce = command(args)
    except ValueError as e:
        write(failure(e))
        return 2
    return 0 if answer(produce, sys.stdout) is not None else 1
