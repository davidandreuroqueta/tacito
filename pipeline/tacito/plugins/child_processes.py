from __future__ import annotations

import contextlib
import os
from collections.abc import AsyncIterator
from contextlib import AbstractAsyncContextManager
from typing import TypeVar

from tacito import processes

T = TypeVar("T")


@contextlib.asynccontextmanager
async def tracked(transport: AbstractAsyncContextManager[T], server_pids: set[int]) -> AsyncIterator[T]:
    before = processes.children(os.getpid())
    async with transport as streams:
        server_pids |= processes.children(os.getpid()) - before
        yield streams
