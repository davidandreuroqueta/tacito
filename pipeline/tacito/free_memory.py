from __future__ import annotations

import re
import subprocess
import sys

from tacito import platforms

MEMORY_PRESSURE_TIMEOUT_S = 20
MEMINFO = "/proc/meminfo"
MEMORY_STATUS_COUNTERS = ("total", "available", "page", "page_free", "virtual", "virtual_free", "extended")


def _macos() -> int | None:
    try:
        out = subprocess.run(
            ["memory_pressure"],
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=MEMORY_PRESSURE_TIMEOUT_S,
        ).stdout
    except (OSError, subprocess.TimeoutExpired):
        return None
    match = re.search(r"free percentage:\s*(\d+)%", out)
    return int(match.group(1)) if match else None


def _linux() -> int | None:
    try:
        with open(MEMINFO, encoding="ascii") as f:
            kilobytes = dict(re.findall(r"^(\w+):\s+(\d+) kB$", f.read(), re.MULTILINE))
    except (OSError, UnicodeDecodeError):
        return None
    total, available = int(kilobytes.get("MemTotal", 0)), kilobytes.get("MemAvailable")
    return round(100 * int(available) / total) if total and available is not None else None


if sys.platform == "win32":
    import ctypes

    class _MemoryStatus(ctypes.Structure):
        _fields_ = [
            ("length", ctypes.c_ulong),
            ("load", ctypes.c_ulong),
            *((name, ctypes.c_ulonglong) for name in MEMORY_STATUS_COUNTERS),
        ]

    def _windows() -> int | None:
        status = _MemoryStatus(length=ctypes.sizeof(_MemoryStatus))
        if not ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(status)):
            return None
        return 100 - int(status.load)

else:

    def _windows() -> int | None:
        return None


READERS = {
    platforms.System.MACOS: _macos,
    platforms.System.LINUX: _linux,
    platforms.System.WINDOWS: _windows,
}


def percentage() -> int | None:
    return READERS[platforms.current()]()
