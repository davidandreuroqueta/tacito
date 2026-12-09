from __future__ import annotations

import asyncio
import contextlib
import importlib
import json
import os
import signal
import subprocess
from collections.abc import AsyncIterator, Awaitable, Callable, Iterator
from contextlib import AbstractAsyncContextManager, AsyncExitStack
from dataclasses import dataclass
from typing import TYPE_CHECKING, TextIO, TypeVar

from tacito.json_types import JsonObject
from tacito.plugins import launch, manifest, templates, tool_result
from tacito.plugins.launch import HookError

if TYPE_CHECKING:
    from mcp import Client

BUDGET_SPENT = "time budget exhausted"
SDK_MODULES = ("httpx2", "mcp")
NO_SDK = "the mcp SDK is not installed: run `uv sync --project pipeline`"

__all__ = ["HookError"]

LIVE_TIMEOUT_S = 10.0
DEFAULT_TIMEOUT_S = 120.0
T = TypeVar("T")
ToolCall = tuple[str, JsonObject]
ToolOutcome = JsonObject | launch.HookError
ClientFactory = Callable[[AsyncExitStack], Awaitable["Client"]]


@dataclass(frozen=True)
class ToolOptions:
    config: JsonObject
    secrets: dict[str, str]
    state_dir: str
    timeout: float


def timeout_for(event: str) -> float:
    return LIVE_TIMEOUT_S if event == manifest.Event.LIVE_SEGMENTS else DEFAULT_TIMEOUT_S


def _reason(e: BaseException) -> str:
    while isinstance(e, BaseExceptionGroup) and e.exceptions:
        e = e.exceptions[0]
    status = getattr(getattr(e, "response", None), "status_code", None)
    return f"connection failed: HTTP {status}" if status else f"connection failed ({type(e).__name__})"


async def _call_one(client: Client, call: ToolCall, timeout: float) -> ToolOutcome:
    name, arguments = call
    try:
        async with asyncio.timeout(timeout):
            result = await client.call_tool(name, arguments)
    except TimeoutError:
        return launch.timed_out(timeout)
    except Exception as e:
        return launch.HookError(f"call failed ({type(e).__name__})")
    return tool_result.parse(result)


def _child_pids() -> set[int]:
    try:
        out = subprocess.run(
            ["pgrep", "-P", str(os.getpid())], capture_output=True, text=True, timeout=launch.TERM_GRACE, check=False
        )
    except (OSError, subprocess.SubprocessError):
        return set()
    return {int(pid) for pid in out.stdout.split() if pid.isdigit()}


@contextlib.asynccontextmanager
async def _tracked(transport: AbstractAsyncContextManager[T], server_pids: set[int]) -> AsyncIterator[T]:
    before = _child_pids()
    async with transport as streams:
        server_pids |= _child_pids() - before
        yield streams


async def _run_calls(
    make_client: ClientFactory, calls: list[ToolCall], *, timeout: float, results: list[ToolOutcome]
) -> None:
    async with AsyncExitStack() as stack:
        async with asyncio.timeout(timeout):
            client = await stack.enter_async_context(await make_client(stack))
        for call in calls:
            results.append(await _call_one(client, call, timeout))


async def _stop(task: asyncio.Task[None], server_pids: set[int]) -> None:
    for sig in (signal.SIGTERM, signal.SIGKILL):
        task.cancel()
        for pid in server_pids:
            launch.signal_group(pid, sig)
        await asyncio.wait({task}, timeout=launch.TERM_GRACE)


def _failure(task: asyncio.Task[None], timeout: float) -> launch.HookError | None:
    if task.cancelled():
        return launch.HookError("connection failed (CancelledError)")
    error = task.exception()
    if error is None:
        return None
    if isinstance(error, TimeoutError):
        return launch.timed_out(timeout)
    if isinstance(error, Exception):
        return launch.HookError(_reason(error))
    raise error


async def _session(
    make_client: ClientFactory, calls: list[ToolCall], *, timeout: float, total: float | None, server_pids: set[int]
) -> list[ToolOutcome]:
    results: list[ToolOutcome] = []
    task = asyncio.ensure_future(_run_calls(make_client, calls, timeout=timeout, results=results))
    task.add_done_callback(lambda t: t.cancelled() or t.exception())
    try:
        done, _ = await asyncio.wait({task}, timeout=total)
    except BaseException:
        for pid in server_pids:
            launch.signal_group(pid, signal.SIGKILL)
        raise
    if not done:
        await _stop(task, server_pids)
        failure: launch.HookError | None = launch.HookError(BUDGET_SPENT)
    else:
        failure = _failure(task, timeout)
    if failure is None:
        return results
    return results + [failure] * (len(calls) - len(results))


@contextlib.contextmanager
def _devnull() -> Iterator[TextIO]:
    with open(os.devnull, "w") as f:
        yield f


def _client_factory(
    p: manifest.Plugin, server: manifest.Server, *, options: ToolOptions, server_pids: set[int]
) -> ClientFactory:
    import httpx2
    from mcp import Client, StdioServerParameters
    from mcp.client.stdio import stdio_client
    from mcp.client.streamable_http import streamable_http_client

    expand = launch.expander(p, options.state_dir)

    async def make_client(stack: AsyncExitStack) -> Client:
        if server.kind == manifest.ServerKind.STDIO:
            env = {k: expand(v) for k, v in server.env.items()}
            params = StdioServerParameters(
                command=expand(server.command or ""),
                args=[expand(a) for a in server.args],
                env={**env, **options.secrets, launch.STATE_DIR_VAR: options.state_dir},
                cwd=p.root,
            )
            errlog = stack.enter_context(_devnull())
            return Client(_tracked(stdio_client(params, errlog=errlog), server_pids))
        rendered = templates.render_object(server.headers, {"config": options.config | options.secrets})
        headers = {k: v if isinstance(v, str) else json.dumps(v) for k, v in rendered.items()}
        http = await stack.enter_async_context(httpx2.AsyncClient(headers=headers, timeout=options.timeout))
        return Client(streamable_http_client(server.url or "", http_client=http))

    return make_client


def _sdk_missing() -> bool:
    try:
        for name in SDK_MODULES:
            importlib.import_module(name)
    except ImportError:
        return True
    return False


def call_tools(
    p: manifest.Plugin,
    server: manifest.Server,
    calls: list[ToolCall],
    *,
    options: ToolOptions,
    total: float | None = None,
) -> list[ToolOutcome]:
    if _sdk_missing():
        return [launch.HookError(NO_SDK)] * len(calls)
    try:
        launch.prepare(p, options.state_dir)
    except launch.HookError as failure:
        return [failure] * len(calls)
    server_pids: set[int] = set()
    make_client = _client_factory(p, server, options=options, server_pids=server_pids)
    session = _session(make_client, calls, timeout=options.timeout, total=total, server_pids=server_pids)
    return asyncio.run(session)
