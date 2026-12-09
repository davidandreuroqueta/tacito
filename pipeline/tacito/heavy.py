from __future__ import annotations

import contextlib
import os
import re
import shutil
import subprocess
import time
from collections.abc import Iterator

from tacito import config, files, storage

MEMORY_PRESSURE_TIMEOUT_S = 20
SEMAPHORE_LOCK = ".semaphore.lock"
SLOT_PREFIX = "slot-"
SLOT_WITH_PID = re.compile(r"slot-.+-(\d+)")
STALE_SLOT_WITHOUT_PID_S = 60
UNBOUNDED_POLL_S = 60.0
BOUNDED_POLL_S = (0.5, 5.0)


def free_memory() -> int | None:
    try:
        out = subprocess.run(
            ["memory_pressure"], capture_output=True, text=True, timeout=MEMORY_PRESSURE_TIMEOUT_S
        ).stdout
    except (OSError, subprocess.TimeoutExpired):
        return None
    match = re.search(r"free percentage:\s*(\d+)%", out)
    return int(match.group(1)) if match else None


def _process_is_gone(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return True
    except OSError:
        return False
    return False


def _slot_owner(slot: str) -> int | None:
    match = SLOT_WITH_PID.fullmatch(os.path.basename(slot))
    if match:
        return int(match.group(1))
    try:
        with open(os.path.join(slot, "pid"), encoding="utf-8") as f:
            pid = f.read().strip()
    except OSError:
        return None
    return int(pid) if pid.isdigit() else None


def _slot_is_stale(slot: str) -> bool:
    pid = _slot_owner(slot)
    if pid is None:
        try:
            return time.time() - os.path.getmtime(slot) >= STALE_SLOT_WITHOUT_PID_S
        except OSError:
            return False
    return pid != os.getpid() and _process_is_gone(pid)


def _held_slots(locks: str) -> list[str]:
    with contextlib.suppress(OSError):
        return [os.path.join(locks, e) for e in os.listdir(locks) if e.startswith(SLOT_PREFIX)]
    return []


def _clean_orphan_slots(locks: str) -> None:
    for slot in _held_slots(locks):
        if _slot_is_stale(slot):
            shutil.rmtree(slot, ignore_errors=True)
            storage.log(f"semaphore: removing {os.path.basename(slot)} (its process no longer exists)")


def _enough_memory(minimum: int) -> tuple[bool, int | None]:
    if minimum <= 0:
        return True, None
    free = free_memory()
    return free is None or free >= minimum, free


def _take_slot(locks: str, name: str, maximum: int) -> str | None:
    with files.file_lock(os.path.join(locks, SEMAPHORE_LOCK)):
        _clean_orphan_slots(locks)
        if len(_held_slots(locks)) >= maximum:
            return None
        path = os.path.join(locks, f"{SLOT_PREFIX}{name}-{os.getpid()}")
        try:
            os.mkdir(path)
        except FileExistsError:
            return None
        return path


def _poll_interval(deadline: float | None, poll_s: float | None) -> float:
    if poll_s is not None:
        return poll_s
    if deadline is None:
        return UNBOUNDED_POLL_S
    low, high = BOUNDED_POLL_S
    return max(low, min(high, deadline - time.time()))


def _wait_for_slot(name: str, max_wait: float | None, poll_s: float | None) -> str:
    cfg = config.current()["heavy"]
    locks = os.path.expanduser(cfg["locks"])
    os.makedirs(locks, exist_ok=True)
    deadline = None if max_wait is None else time.time() + max_wait
    announced = False
    while True:
        enough, free = _enough_memory(cfg["min_free_memory_pct"])
        taken = _take_slot(locks, name, cfg["max"]) if enough else None
        if taken is not None:
            return taken
        if not announced:
            storage.log(
                f"waiting: {free}% memory free (min {cfg['min_free_memory_pct']}%) or semaphore full in {locks}"
            )
            announced = True
        if deadline is not None and time.time() >= deadline:
            raise TimeoutError(f"no slot for heavy work after {max_wait:.0f} s")
        time.sleep(_poll_interval(deadline, poll_s))


@contextlib.contextmanager
def heavy_slot(
    name: str = "transcription", *, max_wait: float | None = None, poll_s: float | None = None
) -> Iterator[None]:
    taken = _wait_for_slot(name, max_wait, poll_s)
    try:
        yield
    finally:
        with contextlib.suppress(OSError):
            os.rmdir(taken)
