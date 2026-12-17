from __future__ import annotations

import json
import os
import subprocess
from collections.abc import Iterable
from dataclasses import dataclass
from pathlib import Path

PROC = Path("/proc")
TICKS_PER_SECOND = 100
WINDOWS_TICKS_PER_SECOND = 10_000_000
WINDOWS_QUERY = (
    "Get-CimInstance Win32_Process | Select-Object ProcessId,ParentProcessId,Name,WorkingSetSize,"
    "KernelModeTime,UserModeTime,@{n='Started';e={[double]$_.CreationDate.Ticks}} | ConvertTo-Json -Compress"
)


@dataclass(frozen=True)
class Process:
    pid: int
    parent: int
    name: str
    memory: int
    shared_fairly: int
    cpu_seconds: float
    started: float


@dataclass(frozen=True)
class Usage:
    name: str
    memory: int
    shared_fairly: int
    cpu_percent: float


def linux_process(folder: Path) -> Process | None:
    try:
        name, _, rest = (folder / "stat").read_text(encoding="utf-8").partition("(")[2].rpartition(")")
        fields = rest.split()
        resident = kilobytes(folder / "status", "VmRSS:")
    except (OSError, IndexError, ValueError):
        return None
    cpu = (int(fields[11]) + int(fields[12])) / TICKS_PER_SECOND
    shared = proportional(folder, resident)
    return Process(int(folder.name), int(fields[1]), name, resident, shared, cpu, float(fields[19]))


def kilobytes(file: Path, field: str) -> int:
    lines = file.read_text(encoding="utf-8").splitlines()
    return next((int(line.split()[1]) * 1024 for line in lines if line.startswith(field)), 0)


def proportional(folder: Path, resident: int) -> int:
    try:
        return kilobytes(folder / "smaps_rollup", "Pss:") or resident
    except OSError:
        return resident


def windows_processes(answer: str) -> list[Process]:
    return [
        Process(
            row["ProcessId"],
            row["ParentProcessId"],
            row["Name"],
            row["WorkingSetSize"],
            row["WorkingSetSize"],
            (row["KernelModeTime"] + row["UserModeTime"]) / WINDOWS_TICKS_PER_SECOND,
            row["Started"],
        )
        for row in json.loads(answer)
    ]


def processes(proc: Path = PROC) -> list[Process]:
    if os.name == "nt":
        command = ["powershell", "-NoProfile", "-Command", WINDOWS_QUERY]
        return windows_processes(subprocess.run(command, check=True, capture_output=True, text=True).stdout)
    found = (linux_process(folder) for folder in proc.iterdir() if folder.name.isdigit())
    return [process for process in found if process]


def is_child(process: Process, of: Process) -> bool:
    return process.parent == of.pid and process.started >= of.started


def family(everyone: Iterable[Process], root: int) -> list[Process]:
    known = list(everyone)
    members = [process for process in known if process.pid == root]
    for member in members:
        members += [process for process in known if is_child(process, member) and process not in members]
    return members


def usage(before: list[Process], after: list[Process], seconds: float) -> list[Usage]:
    earlier = {process.pid: process.cpu_seconds for process in before}
    return [
        Usage(
            process.name,
            process.memory,
            process.shared_fairly,
            100 * (process.cpu_seconds - earlier.get(process.pid, process.cpu_seconds)) / seconds,
        )
        for process in after
    ]
