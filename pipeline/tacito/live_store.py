from __future__ import annotations

import contextlib
import json
import os
from collections.abc import Iterable, Sequence
from datetime import datetime

from tacito import config, files, legacy, storage
from tacito.json_types import JsonObject
from tacito.messages import message

Interval = list[float]


def live_setting(name: str) -> float:
    return float(config.current()["live"][name])


def merge_intervals(intervals: Iterable[Sequence[float]]) -> list[Interval]:
    out: list[Interval] = []
    for a, b in sorted((float(a), float(b)) for a, b in intervals if b > a):
        if out and a <= out[-1][1] + 0.01:
            out[-1][1] = max(out[-1][1], b)
        else:
            out.append([a, b])
    return out


def gaps(start: float, end: float, covered: Iterable[Sequence[float]]) -> list[tuple[float, float]]:
    out: list[tuple[float, float]] = []
    pos = start
    for a, b in merge_intervals(covered):
        if b <= pos:
            continue
        if a >= end:
            break
        if a > pos:
            out.append((pos, a))
        pos = max(pos, b)
    if pos < end:
        out.append((pos, end))
    return out


def contiguous_end(covered: Iterable[Sequence[float]]) -> float:
    merged = merge_intervals(covered)
    return merged[0][1] if merged and merged[0][0] <= 0.01 else 0.0


def covered_until(covered: Iterable[Sequence[float]]) -> float:
    return max([float(b) for _, b in covered] or [0.0])


def live_dir(folder: str) -> str:
    path = storage.path(folder, "live")
    try:
        os.mkdir(path)
    except FileExistsError:
        pass
    except FileNotFoundError:
        raise RuntimeError(message("folder_gone")) from None
    return path


def live_file(folder: str, name: str) -> str:
    return storage.path(folder, f"live/{name}")


def read_covered(folder: str) -> list[Interval]:
    state = storage.read_doc(folder, "live/state.json", kind="live_state", default={})
    covered = state.get("covered") if isinstance(state, dict) else None
    return covered if isinstance(covered, list) else []


def save_covered(folder: str, covered: Iterable[Sequence[float]], tracks: Iterable[str]) -> list[Interval]:
    merged = merge_intervals(covered)
    state: JsonObject = {name: round(contiguous_end(merged), 2) for name in tracks}
    state.update(
        covered=[[round(a, 2), round(b, 2)] for a, b in merged], updated_at=datetime.now().isoformat(timespec="seconds")
    )
    live_dir(folder)
    files.write_json_atomic(live_file(folder, "state.json"), state)
    return merged


def _parse_line(line: str, kind: str) -> JsonObject | None:
    try:
        item = legacy.upgrade(kind, json.loads(line))
    except ValueError:
        return None
    return item if isinstance(item, dict) else None


def read_jsonl(path: str, kind: str) -> list[JsonObject]:
    with contextlib.suppress(OSError), open(path, encoding="utf-8") as f:
        return [item for line in f if (item := _parse_line(line, kind)) is not None]
    return []


def append_jsonl(path: str, items: Iterable[JsonObject]) -> None:
    with open(path, "a", encoding="utf-8") as f:
        f.writelines(json.dumps(item, ensure_ascii=False) + "\n" for item in items)


def _segment_key(segment: JsonObject) -> tuple[object, object, object] | None:
    try:
        key = segment["start"], segment["speaker"], segment["text"]
        hash(key)
    except (KeyError, TypeError):
        return None
    return key


def read_segments(folder: str) -> list[JsonObject]:
    seen: set[tuple[object, object, object]] = set()
    out: list[JsonObject] = []
    for segment in read_jsonl(live_file(folder, "segments.jsonl"), "live_segment"):
        key = _segment_key(segment)
        if key is not None and key not in seen:
            seen.add(key)
            out.append(segment)
    return sorted(out, key=lambda s: (s["start"], s["speaker"]))
