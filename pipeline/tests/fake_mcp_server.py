from __future__ import annotations

import argparse
import itertools
import os
import socket
import threading
from typing import Any

import uvicorn
from mcp.server import MCPServer
from mcp.server.mcpserver.exceptions import ToolError

app = MCPServer("fake", log_level="WARNING")
_issue_numbers = itertools.count(1)
_released = threading.Event()


@app.tool()
def echo(payload: dict[str, Any]) -> dict[str, Any]:
    return payload


@app.tool()
def env_value(name: str) -> dict[str, Any]:
    return {"value": os.environ.get(name)}


@app.tool()
def save_issue(title: str, team: str, *, dueDate: str | None = None, description: str | None = None) -> dict[str, Any]:
    n = next(_issue_numbers)
    return {"identifier": f"ACME-{n}", "url": f"https://linear.example/issue/ACME-{n}"}


@app.tool()
def slow(seconds: float) -> dict[str, Any]:
    _released.wait()
    return {"slept": seconds}


@app.tool()
def fail() -> dict[str, Any]:
    raise ToolError("tool failed on purpose")


@app.tool(structured_output=False)
def plain_text() -> str:
    return "just text"


class _AnnouncingServer(uvicorn.Server):
    async def startup(self, sockets: list[socket.socket] | None = None) -> None:
        await super().startup(sockets)
        print(sockets[0].getsockname()[1] if sockets else "", flush=True)


def serve_http() -> None:
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    starlette_app = app.streamable_http_app(host="127.0.0.1")
    server = _AnnouncingServer(uvicorn.Config(starlette_app, log_level="warning"))
    server.run(sockets=[sock])


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--http", action="store_true")
    if parser.parse_args().http:
        serve_http()
    else:
        app.run()
