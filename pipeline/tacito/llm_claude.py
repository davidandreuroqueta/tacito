from __future__ import annotations

import contextlib
import json
import os
import subprocess
import tempfile
from collections.abc import Iterator

from tacito import platforms
from tacito.json_types import JsonObject
from tacito.llm_types import ClaudeSession, LLMError, Reply, Request, Usage, as_float, as_int, total
from tacito.messages import message

NAME = "claude-code"
MAX_STDERR_TAIL = 300
ISOLATION_FLAGS = ("--setting-sources", "project", "--settings", '{"disableAllHooks": true}')
WORKDIR = "claude-workdir"


def workdir() -> str:
    path = os.path.join(os.path.expanduser(platforms.cache_dir()), WORKDIR)
    os.makedirs(path, mode=0o700, exist_ok=True)
    return path


def argv(binary: str, request: Request, system_file: str) -> list[str]:
    base = [binary, "-p", "--model", request.model, "--tools", "", "--strict-mcp-config", *ISOLATION_FLAGS]
    base += ["--output-format", "json"]
    session = request.claude
    if session is None:
        base.append("--no-session-persistence")
    elif session.resume:
        base += ["--resume", session.session_id]
    else:
        base += ["--session-id", session.session_id]
    return [*base, "--system-prompt-file", system_file]


@contextlib.contextmanager
def _private_file(text: str) -> Iterator[str]:
    with tempfile.TemporaryDirectory() as folder:
        path = os.path.join(folder, "system.txt")
        with open(path, "w", encoding="utf-8") as f:
            f.write(text)
        yield path


@contextlib.contextmanager
def _cwd(session: ClaudeSession | None) -> Iterator[str]:
    if session is not None:
        yield session.workdir
        return
    with tempfile.TemporaryDirectory() as empty:
        yield empty


def _run(binary: str, request: Request) -> subprocess.CompletedProcess[str]:
    try:
        with _cwd(request.claude) as cwd, _private_file(request.system) as system_file:
            return subprocess.run(
                argv(binary, request, system_file),
                input=request.user,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                cwd=cwd,
                timeout=request.timeout,
                check=False,
            )
    except subprocess.TimeoutExpired:
        raise LLMError(message("timed_out", provider=NAME)) from None
    except OSError as e:
        raise LLMError(message("cannot_run", provider=NAME, detail=type(e).__name__)) from None


def result_object(out: str) -> JsonObject | None:
    for line in reversed(out.splitlines()):
        candidate = line.strip()
        if not candidate.startswith("{"):
            continue
        with contextlib.suppress(ValueError):
            doc = json.loads(candidate)
            if isinstance(doc, dict) and doc.get("type") == "result":
                return doc
    return None


def claude_usage(doc: JsonObject, cost_before: float) -> tuple[Usage, float | None]:
    raw = doc.get("usage")
    usage: JsonObject = raw if isinstance(raw, dict) else {}
    cache_read = as_int(usage.get("cache_read_input_tokens"))
    session_cost = as_float(doc.get("total_cost_usd"))
    cost = max(0.0, session_cost - cost_before) if session_cost is not None else None
    parsed = Usage(
        input_tokens=total(
            as_int(usage.get("input_tokens")), as_int(usage.get("cache_creation_input_tokens")), cache_read
        ),
        output_tokens=as_int(usage.get("output_tokens")),
        cache_read_tokens=cache_read,
        cost_usd=cost,
    )
    return parsed, session_cost


def parse(out: str, cost_before: float = 0.0) -> Reply:
    doc = result_object(out)
    if doc is None:
        return Reply(out)
    usage, session_cost = claude_usage(doc, cost_before)
    text = doc.get("result")
    if doc.get("is_error") or not isinstance(text, str):
        reason = doc.get("subtype") if isinstance(doc.get("subtype"), str) else "error"
        raise LLMError(f"{NAME}: {reason}")
    return Reply(text.strip(), usage, session_cost)


def run(binary: str, request: Request) -> Reply:
    completed = _run(binary, request)
    if completed.returncode != 0:
        tail = (completed.stderr or "").strip()[-MAX_STDERR_TAIL:]
        detail = f": {tail}" if tail else ""
        raise LLMError(message("exit_code", provider=NAME, code=completed.returncode, detail=detail))
    out = (completed.stdout or "").strip()
    if not out:
        raise LLMError(message("response_empty", provider=NAME))
    session = request.claude
    return parse(out, session.cost_before if session is not None else 0.0)
