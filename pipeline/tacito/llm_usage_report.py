from __future__ import annotations

import json
import sys
from datetime import datetime, timedelta

from tacito import json_line, llm_usage
from tacito.cli_args import CommandParser
from tacito.json_types import JsonObject

USAGE = "usage [--days N]"
DEFAULT_DAYS = 30
MAX_DAYS = 3650
SUMMED = ("input_tokens", "output_tokens", "cost_usd", "seconds")


def _when(entry: JsonObject) -> datetime | None:
    try:
        at = datetime.fromisoformat(str(entry.get("at")))
    except ValueError:
        return None
    return at if at.tzinfo is not None else at.astimezone()


def _number(value: object) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return float(value)


def _empty() -> JsonObject:
    return {"calls": 0, "input_tokens": None, "output_tokens": None, "cost_usd": None, "seconds": 0.0}


def _add(bucket: JsonObject, entry: JsonObject) -> None:
    bucket["calls"] += 1
    for key in SUMMED:
        value = _number(entry.get(key))
        if value is not None:
            bucket[key] = (bucket[key] or 0) + value


def _rounded(bucket: JsonObject) -> JsonObject:
    out = dict(bucket)
    for key in ("input_tokens", "output_tokens"):
        out[key] = int(out[key]) if out[key] is not None else None
    out["cost_usd"] = round(out["cost_usd"], 6) if out["cost_usd"] is not None else None
    out["seconds"] = round(out["seconds"], 1)
    return out


def report(days: int, now: datetime | None = None) -> JsonObject:
    since = (now or datetime.now().astimezone()) - timedelta(days=days)
    by_role: dict[str, JsonObject] = {}
    by_provider: dict[str, JsonObject] = {}
    whole = _empty()
    for entry in llm_usage.entries():
        at = _when(entry)
        if at is None or at < since:
            continue
        _add(by_role.setdefault(str(entry.get("role")), _empty()), entry)
        _add(by_provider.setdefault(str(entry.get("provider")), _empty()), entry)
        _add(whole, entry)
    return {
        "ok": True,
        "since": since.isoformat(timespec="seconds"),
        "calls": whole["calls"],
        "by_role": {k: _rounded(v) for k, v in sorted(by_role.items())},
        "by_provider": {k: _rounded(v) for k, v in sorted(by_provider.items())},
        "total": _rounded(whole),
    }


def parse(args: list[str]) -> int:
    parser = CommandParser(USAGE)
    parser.add_argument("--days", type=int, default=DEFAULT_DAYS)
    days: int = parser.parse_args(args).days
    if not 1 <= days <= MAX_DAYS:
        raise ValueError(f"--days must be between 1 and {MAX_DAYS}")
    return days


def main(args: list[str]) -> int:
    try:
        days = parse(args)
    except ValueError as e:
        print(json.dumps({"ok": False, "error": json_line.error_text(str(e))}, ensure_ascii=False))
        return 2
    result = json_line.answer(lambda: report(days), sys.stdout)
    return 0 if result is not None else 1
