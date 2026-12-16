from __future__ import annotations

from dataclasses import dataclass
from enum import StrEnum

from tacito.json_types import JsonObject


class PluginError(ValueError):
    pass


class Event(StrEnum):
    LIVE_SEGMENTS = "live.segments"
    TASK_SEND = "task.send"
    MEETING_PROCESSED = "meeting.processed"
    MEETING_SEND = "meeting.send"
    BRIEF_DAILY = "brief.daily"


class Scope(StrEnum):
    MEETING_META = "meeting.meta"
    SEGMENTS = "segments"
    SUMMARY = "summary"
    TASKS = "tasks"
    TRANSCRIPT = "transcript"
    NOTES = "notes"


class HookKind(StrEnum):
    MCP_TOOL = "mcp_tool"
    COMMAND = "command"


class ServerKind(StrEnum):
    STDIO = "stdio"
    HTTP = "http"


class ConfigType(StrEnum):
    STRING = "string"
    NUMBER = "number"
    BOOLEAN = "boolean"


@dataclass(frozen=True)
class Server:
    name: str
    kind: ServerKind
    command: str | None
    args: tuple[str, ...]
    env: dict[str, str]
    url: str | None
    headers: dict[str, str]


@dataclass(frozen=True)
class Hook:
    event: Event
    index: int
    kind: HookKind
    label: str | None
    server: str | None
    tool: str | None
    input: JsonObject
    result: JsonObject | None
    match: str | None
    command: tuple[str, ...]


@dataclass(frozen=True)
class ConfigField:
    key: str
    type: ConfigType
    title: str
    description: str
    sensitive: bool
    required: bool
    default: object


@dataclass(frozen=True)
class Display:
    display_name: str | None = None
    summary: str | None = None
    category: str | None = None
    author: str | None = None
    homepage: str | None = None
    icon: str | None = None
    symbol: str | None = None
    tint: str | None = None


@dataclass(frozen=True)
class Plugin:
    name: str
    version: str
    description: str
    root: str
    scopes: tuple[Scope, ...]
    user_config: tuple[ConfigField, ...]
    servers: dict[str, Server]
    hooks: tuple[Hook, ...]
    manifest_hash: str
    display: Display = Display()

    def hooks_for(self, event: str) -> list[Hook]:
        return [h for h in self.hooks if h.event == event]
