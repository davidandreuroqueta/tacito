from __future__ import annotations

import contextlib
import os
import subprocess
import sys
import tempfile
import time
from collections.abc import Iterator
from dataclasses import dataclass, field

from tacito import files, heavy, live_chunk, live_store
from tacito.messages import message

QUERY_MARK_FRESH_S = 120


@dataclass(frozen=True)
class Budget:
    deadline: float
    wait: float = 0.0
    query: bool = False


@dataclass(frozen=True)
class QueryTimes:
    cap: float
    budget: Budget


def query_times(started: float) -> QueryTimes:
    cap = started + live_store.live_setting("budget_s")
    deadline = cap - live_store.live_setting("llm_reserve_s")
    wait = max(0.0, min(live_store.live_setting("wait_s"), deadline - time.time()))
    return QueryTimes(cap=cap, budget=Budget(deadline=deadline, wait=wait, query=True))


@dataclass(frozen=True)
class CatchUpInfo:
    end: float
    covered_until: float
    busy: bool
    transcribed: float


def _query_waiting(live: str) -> bool:
    try:
        return time.time() - os.path.getmtime(os.path.join(live, ".query")) < QUERY_MARK_FRESH_S
    except OSError:
        return False


@contextlib.contextmanager
def _live_lock(live: str, wait: float, *, mark: bool = False) -> Iterator[bool]:
    mark_path = os.path.join(live, ".query")

    def leave_mark() -> None:
        with open(mark_path, "w"):
            pass

    with files.file_lock(os.path.join(live, ".lock"), timeout=wait, on_wait=leave_mark if mark else None) as held:
        if mark:
            with contextlib.suppress(OSError):
                os.remove(mark_path)
        yield held


class _YieldLock(Exception):
    pass


@dataclass
class _CatchUp:
    folder: str
    live: str
    sources: dict[str, str]
    covered: list[live_store.Interval]
    budget: Budget
    chunk: float = field(default_factory=lambda: live_store.live_setting("chunk_s"))
    done: float = 0.0

    def run(self, pending: list[tuple[float, float]]) -> None:
        heavy_wait = live_store.live_setting("wait_s") if self.budget.query else 30.0
        max_wait = max(0.0, min(heavy_wait, self.budget.deadline - time.time()))
        try:
            with tempfile.TemporaryDirectory(prefix="tacito-live-") as tmp, heavy.heavy_slot("live", max_wait=max_wait):
                for gap in pending:
                    self._fill(gap, tmp)
        except _YieldLock:
            pass
        except (TimeoutError, RuntimeError, OSError, subprocess.SubprocessError) as e:
            if not self.budget.query:
                raise
            print(f"continuing with what is transcribed: {e}", file=sys.stderr)

    def _fill(self, gap: tuple[float, float], tmp: str) -> None:
        pos, b = gap
        while b - pos >= 1.0:
            if time.time() >= self.budget.deadline:
                print("out of time for more chunks: continuing with what is transcribed", file=sys.stderr)
                raise _YieldLock
            stop = min(pos + self.chunk, b)
            self._transcribe((pos, stop), tmp)
            pos = stop
            if not self.budget.query and _query_waiting(self.live):
                print("a query is waiting: giving it the lock", file=sys.stderr)
                raise _YieldLock

    def _transcribe(self, span: tuple[float, float], tmp: str) -> None:
        segments = live_chunk.transcribe_chunk(self.sources, span, tmp)
        live_store.append_jsonl(live_store.live_file(self.folder, "segments.jsonl"), segments)
        self.covered = live_store.save_covered(self.folder, [*self.covered, list(span)], self.sources)
        self.done += span[1] - span[0]


def _pending(since: float, until: float, covered: list[live_store.Interval]) -> list[tuple[float, float]]:
    cursor = live_store.contiguous_end(covered)
    if since > 0 and cursor >= since - 30:
        since = cursor
    return [(a, b) for a, b in live_store.gaps(since, until, covered) if b - a >= 1.0]


def catch_up(
    folder: str, since: float = 0.0, until: float | None = None, *, budget: Budget | None = None
) -> CatchUpInfo:
    budget = budget or Budget(deadline=time.time() + live_store.live_setting("budget_s"))
    sources = live_chunk.live_sources(folder)
    if not sources:
        raise RuntimeError(message("no_live_audio"))
    live = live_store.live_dir(folder)
    end = live_chunk.audio_end(sources)
    until = end if until is None else min(until, end)
    with _live_lock(live, budget.wait, mark=budget.query) as held:
        covered = live_store.read_covered(folder)
        if not held:
            return CatchUpInfo(end=end, covered_until=live_store.covered_until(covered), busy=True, transcribed=0.0)
        run = _CatchUp(folder, live, sources, covered, budget)
        pending = _pending(since, until, covered)
        if pending:
            run.run(pending)
    return CatchUpInfo(end=end, covered_until=live_store.covered_until(run.covered), busy=False, transcribed=run.done)
