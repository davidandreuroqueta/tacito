from __future__ import annotations

import contextlib
import json
import os
import shutil
import signal
import subprocess
from dataclasses import dataclass

from tacito.json_types import JsonObject


@dataclass(frozen=True)
class Script:
    package: str
    source: str
    timeout: float


def _uv() -> str:
    return shutil.which("uv") or os.path.expanduser("~/.local/bin/uv")


def _run(script: Script, *, args: list[str], tmp: str) -> object:
    script_path = os.path.join(tmp, "engine.py")
    with open(script_path, "w", encoding="utf-8") as f:
        f.write(script.source)
    out = os.path.join(tmp, "segs.json")
    command = [_uv(), "run", "--quiet", "--with", script.package, "python", "-I", script_path, args[0], out, *args[1:]]
    with subprocess.Popen(
        command, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True, cwd=tmp, start_new_session=True
    ) as proc:
        try:
            _, stderr = proc.communicate(timeout=script.timeout)
        except subprocess.TimeoutExpired as e:
            with contextlib.suppress(ProcessLookupError):
                os.killpg(proc.pid, signal.SIGKILL)
            proc.communicate()
            raise RuntimeError(f"{script.package} did not finish in {script.timeout:.0f} s") from e
    if proc.returncode != 0 or not os.path.exists(out):
        raise RuntimeError(f"{script.package} failed: " + (stderr or "")[-400:])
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
