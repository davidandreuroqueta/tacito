from __future__ import annotations

import contextlib
import signal
from collections.abc import Iterator
from types import FrameType
from typing import NoReturn

SIGTERM_EXIT_CODE = 143


def _exit(signum: int, frame: FrameType | None) -> NoReturn:
    raise SystemExit(SIGTERM_EXIT_CODE)


@contextlib.contextmanager
def exit_on_sigterm() -> Iterator[None]:
    previous = signal.signal(signal.SIGTERM, _exit)
    try:
        yield
    finally:
        signal.signal(signal.SIGTERM, previous)
