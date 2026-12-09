from __future__ import annotations

import contextlib
import os
import signal
from collections.abc import Callable

from tacito.plugins import manifest

LIMIT_BYTES = 1_000_000
TERM_GRACE = 2.0
BASE_ENV = ("HOME", "LOGNAME", "PATH", "SHELL", "TERM", "USER")
STATE_DIR_VAR = "TACITO_PLUGIN_STATE_DIR"


class HookError(RuntimeError):
    pass


def process_env(secrets: dict[str, str], state_dir: str) -> dict[str, str]:
    env = {k: os.environ[k] for k in BASE_ENV if k in os.environ}
    return {**env, **secrets, STATE_DIR_VAR: state_dir}


def start_failed(e: OSError) -> HookError:
    return HookError(f"could not start ({type(e).__name__})")


def timed_out(timeout: float) -> HookError:
    return HookError(f"timed out after {timeout:g} s")


def expander(p: manifest.Plugin, state_dir: str) -> Callable[[str], str]:
    data = state_dir.rstrip("/") or "/"

    def expand(s: str) -> str:
        return s.replace("${PLUGIN_ROOT}", p.root).replace("${PLUGIN_DATA}", data)

    return expand


def prepare(p: manifest.Plugin, state_dir: str) -> Callable[[str], str]:
    try:
        os.makedirs(state_dir, mode=0o700, exist_ok=True)
    except OSError as e:
        raise start_failed(e) from None
    return expander(p, state_dir)


def signal_group(pid: int, sig: signal.Signals) -> None:
    with contextlib.suppress(ProcessLookupError, PermissionError):
        os.killpg(pid, sig)
