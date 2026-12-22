from __future__ import annotations

import os
import sys
from collections.abc import Callable

from tacito import platforms
from tacito.messages import message
from tacito.plugins import manifest

LIMIT_BYTES = 1_000_000
TERM_GRACE = 2.0
BASE_ENV = ("HOME", "LOGNAME", "PATH", "SHELL", "TERM", "USER")
WINDOWS_ENV = (
    "APPDATA",
    "COMSPEC",
    "HOMEDRIVE",
    "HOMEPATH",
    "LOCALAPPDATA",
    "NUMBER_OF_PROCESSORS",
    "PATHEXT",
    "PROGRAMDATA",
    "PROGRAMFILES",
    "SYSTEMDRIVE",
    "SYSTEMROOT",
    "TEMP",
    "TMP",
    "USERNAME",
    "USERPROFILE",
    "WINDIR",
)
ENV_PROGRAM = "/usr/bin/env"
PYTHON_NAMES = ("python3", "python")
STATE_DIR_VAR = "TACITO_PLUGIN_STATE_DIR"
KEEP_FOLDER_CLEAN = {"PYTHONDONTWRITEBYTECODE": "1"}


class HookError(RuntimeError):
    pass


class AnswerError(HookError):
    pass


def process_env(secrets: dict[str, str], state_dir: str) -> dict[str, str]:
    windows = platforms.current() is platforms.System.WINDOWS
    names = BASE_ENV + WINDOWS_ENV if windows else BASE_ENV
    env = {k: os.environ[k] for k in names if k in os.environ}
    if windows:
        env["PYTHONUTF8"] = "1"
    return {**env, **KEEP_FOLDER_CLEAN, **secrets, STATE_DIR_VAR: state_dir}


def start_failed(e: OSError) -> HookError:
    return HookError(message("plugin_did_not_start", detail=type(e).__name__))


def timed_out(timeout: float) -> HookError:
    return HookError(message("plugin_too_slow", seconds=f"{timeout:g}"))


def expander(p: manifest.Plugin, state_dir: str) -> Callable[[str], str]:
    data = state_dir.rstrip("/" + os.sep) or "/"

    def expand(s: str) -> str:
        return s.replace("${PLUGIN_ROOT}", p.root).replace("${PLUGIN_DATA}", data)

    return expand


def prepare(p: manifest.Plugin, state_dir: str) -> Callable[[str], str]:
    try:
        os.makedirs(state_dir, mode=0o700, exist_ok=True)
    except OSError as e:
        raise start_failed(e) from None
    return expander(p, state_dir)


def native_command(command: list[str]) -> list[str]:
    if platforms.current() is not platforms.System.WINDOWS:
        return command
    words = command[1:] if command[:1] == [ENV_PROGRAM] else command
    return [sys.executable, *words[1:]] if words[:1] and words[0] in PYTHON_NAMES else words
