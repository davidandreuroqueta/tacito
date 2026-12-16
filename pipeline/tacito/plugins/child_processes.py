from __future__ import annotations

import contextlib
import os
import subprocess
from collections.abc import AsyncIterator
from contextlib import AbstractAsyncContextManager
from typing import TypeVar

from tacito.plugins import launch

T = TypeVar("T")


def _child_pids() -> set[int]:
    try:
        out = subprocess.run(
            ["pgrep", "-P", str(os.getpid())],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=launch.TERM_GRACE,
            check=False,
        )
    except (OSError, subprocess.SubprocessError):
        return set()
    return {int(pid) for pid in out.stdout.split() if pid.isdigit()}


@contextlib.asynccontextmanager
async def tracked(transport: AbstractAsyncContextManager[T], server_pids: set[int]) -> AsyncIterator[T]:
    before = _child_pids()
    async with transport as streams:
        server_pids |= _child_pids() - before
        yield streams
