from __future__ import annotations

import contextlib
import os
import signal
import subprocess
import sys
from typing import TypedDict

TASKKILL_TIMEOUT_S = 10
STILL_ACTIVE = 259
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
ERROR_ACCESS_DENIED = 5


class OwnGroup(TypedDict, total=False):
    start_new_session: bool
    creationflags: int


if sys.platform == "win32":
    import ctypes

    def own_group() -> OwnGroup:
        return {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP}

    def stop_group(pid: int, *, force: bool) -> None:
        command = ["taskkill", "/PID", str(pid), "/T", *(["/F"] if force else [])]
        with contextlib.suppress(OSError, subprocess.SubprocessError):
            subprocess.run(command, capture_output=True, timeout=TASKKILL_TIMEOUT_S, check=False)

    def is_gone(pid: int) -> bool:
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.OpenProcess.restype = ctypes.c_void_p
        handle = kernel.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
        if not handle:
            return ctypes.get_last_error() != ERROR_ACCESS_DENIED
        code = ctypes.c_ulong()
        known = kernel.GetExitCodeProcess(ctypes.c_void_p(handle), ctypes.byref(code))
        kernel.CloseHandle(ctypes.c_void_p(handle))
        return bool(known) and code.value != STILL_ACTIVE

else:

    def own_group() -> OwnGroup:
        return {"start_new_session": True}

    def stop_group(pid: int, *, force: bool) -> None:
        with contextlib.suppress(ProcessLookupError, PermissionError):
            os.killpg(pid, signal.SIGKILL if force else signal.SIGTERM)

    def is_gone(pid: int) -> bool:
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        except OSError:
            return False
        return False
