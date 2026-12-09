from __future__ import annotations

import contextlib
import json
import os
import selectors
import signal
import subprocess
import threading
import time
from typing import IO

from tacito import json_line
from tacito.json_types import JsonObject
from tacito.plugins import launch, manifest

LEADER_GRACE = 0.5
POLL_INTERVAL = 0.1
READ_CHUNK = 65536


def _kill_group(proc: subprocess.Popen[bytes]) -> None:
    launch.signal_group(proc.pid, signal.SIGTERM)
    with contextlib.suppress(subprocess.TimeoutExpired):
        proc.wait(launch.TERM_GRACE)
    launch.signal_group(proc.pid, signal.SIGKILL)
    proc.wait()


def _feed(stdin: IO[bytes], payload: bytes) -> None:
    with contextlib.suppress(OSError), stdin:
        stdin.write(payload)


def _read_deadline(
    proc: subprocess.Popen[bytes], deadline: float, exited_at: float | None
) -> tuple[float, float | None]:
    if exited_at is None and proc.poll() is not None:
        exited_at = time.monotonic()
    return (deadline if exited_at is None else min(deadline, exited_at + LEADER_GRACE)), exited_at


def _read_capped(proc: subprocess.Popen[bytes], stdout: IO[bytes], timeout: float) -> bytes:
    deadline, exited_at = time.monotonic() + timeout, None
    chunks: list[bytes] = []
    size = 0
    with selectors.DefaultSelector() as sel:
        sel.register(stdout, selectors.EVENT_READ)
        while True:
            limit, exited_at = _read_deadline(proc, deadline, exited_at)
            left = limit - time.monotonic()
            if left <= 0 and exited_at is not None:
                break
            if left <= 0:
                raise launch.timed_out(timeout)
            if not sel.select(min(left, POLL_INTERVAL)):
                continue
            chunk = os.read(stdout.fileno(), READ_CHUNK)
            if not chunk:
                break
            size += len(chunk)
            if size > launch.LIMIT_BYTES:
                raise launch.HookError("output over 1 MB")
            chunks.append(chunk)
    try:
        proc.wait(max(deadline - time.monotonic(), 0))
    except subprocess.TimeoutExpired:
        raise launch.timed_out(timeout) from None
    return b"".join(chunks)


def _last_object(out: bytes) -> JsonObject:
    lines = [ln for ln in out.decode("utf-8", errors="replace").splitlines() if ln.strip()]
    try:
        result = json.loads(lines[-1]) if lines else None
    except ValueError:
        result = None
    if not isinstance(result, dict):
        raise launch.HookError("last output line is not a JSON object")
    if result.get("ok") is False:
        raise launch.HookError(json_line.error_text(str(result.get("error", "hook reported failure"))))
    return result


def _start(
    hook: manifest.Hook, p: manifest.Plugin, *, secrets: dict[str, str], state_dir: str
) -> subprocess.Popen[bytes]:
    expand = launch.prepare(p, state_dir)
    try:
        return subprocess.Popen(
            [expand(a) for a in hook.command],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            cwd=p.root,
            env=launch.process_env(secrets, state_dir),
            start_new_session=True,
        )
    except OSError as e:
        raise launch.start_failed(e) from None


def run_command(
    hook: manifest.Hook, p: manifest.Plugin, envelope: JsonObject, *, secrets: dict[str, str], timeout: float
) -> JsonObject:
    proc = _start(hook, p, secrets=secrets, state_dir=envelope["state_dir"])
    stdin, stdout = proc.stdin, proc.stdout
    if stdin is None or stdout is None:
        _kill_group(proc)
        raise launch.HookError("could not start (no pipes)")
    writer = threading.Thread(target=_feed, args=(stdin, json.dumps(envelope).encode()), daemon=True)
    writer.start()
    try:
        with stdout:
            out = _read_capped(proc, stdout, timeout)
    finally:
        _kill_group(proc)
        writer.join(launch.TERM_GRACE)
    if proc.returncode != 0:
        raise launch.HookError(f"exit {proc.returncode}")
    return _last_object(out)
