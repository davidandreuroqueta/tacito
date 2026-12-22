from __future__ import annotations

import json
import os
import subprocess
from dataclasses import dataclass

from tacito import platforms, processes
from tacito.json_types import JsonObject
from tacito.messages import message


@dataclass(frozen=True)
class Script:
    package: str
    source: str
    timeout: float


def _uv() -> str:
    return platforms.tool("uv")


def _run(script: Script, *, args: list[str], tmp: str) -> object:
    script_path = os.path.join(tmp, "engine.py")
    with open(script_path, "w", encoding="utf-8") as f:
        f.write(script.source)
    out = os.path.join(tmp, "segs.json")
    command = [_uv(), "run", "--quiet", "--with", script.package, "python", "-I", script_path, args[0], out, *args[1:]]
    with subprocess.Popen(
        command,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.PIPE,
        text=True,
        encoding="utf-8",
        errors="replace",
        cwd=tmp,
        **processes.own_group(),
    ) as proc:
        try:
            _, stderr = proc.communicate(timeout=script.timeout)
        except subprocess.TimeoutExpired as e:
            seconds = f"{script.timeout:.0f}"
            raise RuntimeError(message("program_too_slow", program=script.package, seconds=seconds)) from e
        finally:
            if proc.returncode is None:
                processes.stop_group(proc.pid, force=True)
    if proc.returncode != 0 or not os.path.exists(out):
        raise RuntimeError(message("program_failed", program=script.package, detail=(stderr or "")[-400:]))
    with open(out, encoding="utf-8") as f:
        return json.load(f)


def run_list(script: Script, *, args: list[str], tmp: str) -> list[JsonObject]:
    result = _run(script, args=args, tmp=tmp)
    if not isinstance(result, list):
        raise RuntimeError(f"{script.package} returned something other than a list")
    return result


def run_dict(script: Script, *, args: list[str], tmp: str) -> JsonObject:
    result = _run(script, args=args, tmp=tmp)
    if not isinstance(result, dict):
        raise RuntimeError(f"{script.package} returned something other than an object")
    return result
