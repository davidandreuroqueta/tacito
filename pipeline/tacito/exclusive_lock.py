from __future__ import annotations

import sys
import time
from typing import IO

WINDOWS_POLL_S = 0.05

if sys.platform == "win32":
    import msvcrt

    def _take(f: IO[str]) -> bool:
        f.seek(0)
        try:
            msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
        except OSError:
            return False
        return True

    def acquire(f: IO[str], *, blocking: bool) -> bool:
        while not _take(f):
            if not blocking:
                return False
            time.sleep(WINDOWS_POLL_S)
        return True

    def release(f: IO[str]) -> None:
        f.seek(0)
        msvcrt.locking(f.fileno(), msvcrt.LK_UNLCK, 1)

else:
    import fcntl

    def acquire(f: IO[str], *, blocking: bool) -> bool:
        try:
            fcntl.flock(f, fcntl.LOCK_EX if blocking else fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return False
        return True

    def release(f: IO[str]) -> None:
        fcntl.flock(f, fcntl.LOCK_UN)
