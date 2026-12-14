from __future__ import annotations

from dataclasses import dataclass, field

from tacito.json_types import JsonObject


class LLMError(RuntimeError):
    pass


@dataclass(frozen=True)
class ClaudeSession:
    session_id: str
    resume: bool
    workdir: str
    cost_before: float = 0.0


@dataclass(frozen=True)
class Request:
    model: str
    system: str
    user: str
    timeout: float
    history: tuple[JsonObject, ...] = ()
    claude: ClaudeSession | None = None
    cache: bool = False

    def input_chars(self) -> int:
        earlier = sum(len(str(m.get("content", ""))) for m in self.history)
        return len(self.system) + len(self.user) + earlier


@dataclass(frozen=True)
class Usage:
    input_tokens: int | None = None
    output_tokens: int | None = None
    cache_read_tokens: int | None = None
    cost_usd: float | None = None


@dataclass(frozen=True)
class Reply:
    text: str
    usage: Usage = field(default_factory=Usage)
    session_cost_usd: float | None = None


def as_int(value: object) -> int | None:
    return value if isinstance(value, int) and not isinstance(value, bool) else None


def as_float(value: object) -> float | None:
    if isinstance(value, bool) or not isinstance(value, (int, float)):
        return None
    return float(value)


def total(*values: int | None) -> int | None:
    known = [v for v in values if v is not None]
    return sum(known) if known else None
