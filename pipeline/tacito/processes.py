from __future__ import annotations

import contextlib
import os
import signal
import subprocess
import sys
from collections.abc import Callable
from typing import TypedDict

TASKKILL_TIMEOUT_S = 10
STILL_ACTIVE = 259
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000
PROCESS_TERMINATE = 0x0001
PROCESS_SET_QUOTA = 0x0100
ERROR_ACCESS_DENIED = 5
SNAPSHOT_OF_PROCESSES = 0x2
EXECUTABLE_NAME_LENGTH = 260
CHILDREN_TIMEOUT_S = 2


class OwnGroup(TypedDict, total=False):
    start_new_session: bool
    creationflags: int


if sys.platform == "win32":
    import ctypes

    def own_group() -> OwnGroup:
        return {"creationflags": subprocess.CREATE_NEW_PROCESS_GROUP}

    def stop_group(pid: int, *, force: bool) -> None:
        command = ["taskkill", "/F", "/T", "/PID", str(pid)]
        with contextlib.suppress(OSError, subprocess.SubprocessError):
            subprocess.run(command, capture_output=True, timeout=TASKKILL_TIMEOUT_S, check=False)

    class _Entry(ctypes.Structure):
        _fields_ = (
            ("size", ctypes.c_ulong),
            ("usage", ctypes.c_ulong),
            ("pid", ctypes.c_ulong),
            ("heap", ctypes.c_void_p),
            ("module", ctypes.c_ulong),
            ("threads", ctypes.c_ulong),
            ("parent", ctypes.c_ulong),
            ("priority", ctypes.c_long),
            ("flags", ctypes.c_ulong),
            ("name", ctypes.c_wchar * EXECUTABLE_NAME_LENGTH),
        )

    def _kernel() -> ctypes.WinDLL:
        kernel = ctypes.WinDLL("kernel32", use_last_error=True)
        kernel.OpenProcess.restype = ctypes.c_void_p
        kernel.CreateJobObjectW.restype = ctypes.c_void_p
        kernel.CreateToolhelp32Snapshot.restype = ctypes.c_void_p
        return kernel

    def children(pid: int) -> set[int]:
        kernel = _kernel()
        snapshot = ctypes.c_void_p(kernel.CreateToolhelp32Snapshot(SNAPSHOT_OF_PROCESSES, 0))
        entry = _Entry(size=ctypes.sizeof(_Entry))
        found = set()
        more = kernel.Process32FirstW(snapshot, ctypes.byref(entry))
        while more:
            if entry.parent == pid:
                found.add(int(entry.pid))
            more = kernel.Process32NextW(snapshot, ctypes.byref(entry))
        kernel.CloseHandle(snapshot)
        return found

    def keep_together(pid: int) -> Callable[[], None]:
        kernel = _kernel()
        job = ctypes.c_void_p(kernel.CreateJobObjectW(None, None))
        handle = ctypes.c_void_p(kernel.OpenProcess(PROCESS_TERMINATE | PROCESS_SET_QUOTA, False, pid))
        kernel.AssignProcessToJobObject(job, handle)
        kernel.CloseHandle(handle)

        def stop_the_rest() -> None:
            kernel.TerminateJobObject(job, 1)
            kernel.CloseHandle(job)

        return stop_the_rest

    def is_gone(pid: int) -> bool:
        kernel = _kernel()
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

    def children(pid: int) -> set[int]:
        try:
            listed = subprocess.run(
                ["pgrep", "-P", str(pid)],
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=CHILDREN_TIMEOUT_S,
                check=False,
            )
        except (OSError, subprocess.SubprocessError):
            return set()
        return {int(child) for child in listed.stdout.split() if child.isdigit()}

    def keep_together(pid: int) -> Callable[[], None]:
        return lambda: stop_group(pid, force=True)

    def is_gone(pid: int) -> bool:
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            return True
        except OSError:
            return False
        return False
