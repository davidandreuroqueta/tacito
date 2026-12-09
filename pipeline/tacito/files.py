from __future__ import annotations

import contextlib
import fcntl
import json
import os
import shutil
import tempfile
import time
from collections.abc import Callable, Iterator
from typing import IO

LOCK_POLL_S = 0.5


NEW_FILE_MODE = 0o644


def write_bytes_atomic(path: str, content: bytes) -> None:
    directory = os.path.dirname(path) or "."
    fd, tmp = tempfile.mkstemp(dir=directory, prefix=f".{os.path.basename(path)}.", suffix=".tmp")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(content)
            f.flush()
            os.fsync(f.fileno())
        if os.path.exists(path):
            shutil.copymode(path, tmp)
        else:
            os.chmod(tmp, NEW_FILE_MODE)
        os.replace(tmp, path)
    except BaseException:
        with contextlib.suppress(OSError):
            os.unlink(tmp)
        raise


def write_text_atomic(path: str, content: str) -> None:
    write_bytes_atomic(path, content.encode("utf-8"))


def json_text(value: object, *, indent: int | None = None, sort_keys: bool = False) -> str:
    return json.dumps(value, ensure_ascii=False, indent=indent, sort_keys=sort_keys)


def write_json_atomic(path: str, value: object, *, indent: int | None = None, sort_keys: bool = False) -> None:
    write_text_atomic(path, json_text(value, indent=indent, sort_keys=sort_keys))


def _try_lock(f: IO[str], *, blocking: bool) -> bool:
    try:
        fcntl.flock(f, fcntl.LOCK_EX if blocking else fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return False
    return True


@contextlib.contextmanager
def file_lock(path: str, *, timeout: float | None = None, on_wait: Callable[[], None] | None = None) -> Iterator[bool]:
    with open(path, "a+") as f:
        held = _try_lock(f, blocking=timeout is None)
        deadline = time.monotonic() + (timeout or 0.0)
        while not held and time.monotonic() < deadline:
            if on_wait is not None:
                on_wait()
            time.sleep(min(LOCK_POLL_S, max(0.0, deadline - time.monotonic())))
            held = _try_lock(f, blocking=False)
        try:
            yield held
        finally:
            if held:
                fcntl.flock(f, fcntl.LOCK_UN)
