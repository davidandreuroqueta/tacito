from __future__ import annotations

import contextlib
import json
import os
from collections.abc import Iterator
from dataclasses import dataclass
from datetime import datetime

from tacito import files, platforms
from tacito.json_types import JsonObject
from tacito.llm_types import Usage

LOG = "usage.jsonl"
KEEP_LINES = 5_000
TRIM_ABOVE_BYTES = 2_000_000
LOCK_TIMEOUT_S = 2.0


def log_path() -> str:
    return os.path.join(os.path.expanduser(platforms.data_dir()), LOG)


@dataclass(frozen=True)
class Call:
    role: str
    provider: str
    model: str
    seconds: float
    input_chars: int
    output_chars: int
    ok: bool
    usage: Usage

    def as_json(self, at: datetime) -> JsonObject:
        return {
            "at": at.isoformat(timespec="seconds"),
            "role": self.role,
            "provider": self.provider,
            "model": self.model,
            "seconds": round(self.seconds, 3),
            "input_chars": self.input_chars,
            "output_chars": self.output_chars,
            "input_tokens": self.usage.input_tokens,
            "output_tokens": self.usage.output_tokens,
            "cache_read_tokens": self.usage.cache_read_tokens,
            "cost_usd": self.usage.cost_usd,
            "ok": self.ok,
        }


def _trim(path: str) -> None:
    if os.path.getsize(path) <= TRIM_ABOVE_BYTES:
        return
    with open(path, encoding="utf-8", errors="replace") as f:
        kept = f.readlines()[-KEEP_LINES:]
    files.write_text_atomic(path, "".join(kept))


def record(call: Call, at: datetime | None = None) -> None:
    path = log_path()
    line = json.dumps(call.as_json(at or datetime.now().astimezone()), ensure_ascii=False) + "\n"
    with contextlib.suppress(OSError):
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with files.file_lock(path + ".lock", timeout=LOCK_TIMEOUT_S) as held:
            if not held:
                return
            with open(path, "a", encoding="utf-8") as f:
                f.write(line)
            _trim(path)


def _parsed(line: str) -> JsonObject | None:
    try:
        doc = json.loads(line)
    except ValueError:
        return None
    return doc if isinstance(doc, dict) else None


def entries() -> Iterator[JsonObject]:
    with contextlib.suppress(OSError), open(log_path(), encoding="utf-8", errors="replace") as f:
        yield from (doc for doc in map(_parsed, f) if doc is not None)
