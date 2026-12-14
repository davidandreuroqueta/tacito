import os
import shutil
import time
from collections.abc import Callable
from dataclasses import replace
from enum import StrEnum

from tacito import config, llm_claude, llm_http, llm_usage
from tacito.llm_types import ClaudeSession, LLMError, Reply, Request, Usage

__all__ = ["ClaudeSession", "LLMError", "Reply", "Request", "Usage"]


class Role(StrEnum):
    SUMMARY = "summary"
    LIVE = "live"
    AFTER = "after"
    EMAIL = "email"
    BRIEF = "brief"
    ASK = "ask"


class Provider(StrEnum):
    CLAUDE_CODE = "claude-code"
    ANTHROPIC = "anthropic"
    OPENAI_COMPATIBLE = "openai-compatible"


ROLES = tuple(Role)
MODEL_ROLE = {Role.ASK: Role.LIVE}
LEGACY_MODEL_KEY = {
    Role.SUMMARY: ("summary", "model"),
    Role.EMAIL: ("email", "model"),
    Role.LIVE: ("live", "model"),
    Role.AFTER: ("summary", "model"),
    Role.BRIEF: ("live", "model"),
}
ANTHROPIC_DEFAULT_MODEL = "claude-haiku-5-5"
CLAUDE_CODE_DEFAULT_MODEL = "haiku"
NO_BINARY = "claude-code: the claude binary was not found"


def claude_bin() -> str | None:
    for candidate in (
        shutil.which("claude"),
        os.path.expanduser("~/.local/bin/claude"),
        os.path.expanduser("~/.claude/local/claude"),
        "/opt/homebrew/bin/claude",
        "/usr/local/bin/claude",
    ):
        if candidate and os.path.exists(candidate):
            return candidate
    return None


def provider() -> str:
    name: str = llm_http.settings()["provider"]
    return name


def _check_role(role: str) -> Role:
    if role not in ROLES:
        raise LLMError(f"unknown role: {role}")
    return MODEL_ROLE.get(Role(role), Role(role))


def _legacy_model(role: Role) -> str:
    section, key = LEGACY_MODEL_KEY[role]
    model: str | None = config.current()[section][key]
    return model or CLAUDE_CODE_DEFAULT_MODEL


def model_for(role: str) -> str:
    checked = _check_role(role)
    models = llm_http.settings().get("models") or {}
    model: str | None = models.get(checked) or models.get("default")
    name = provider()
    if model:
        return model
    if name == Provider.CLAUDE_CODE:
        return _legacy_model(checked)
    if name == Provider.ANTHROPIC:
        return ANTHROPIC_DEFAULT_MODEL
    if name == Provider.OPENAI_COMPATIBLE:
        raise LLMError("Set llm.models.default for openai-compatible")
    raise LLMError(f"unknown llm.provider: {name}")


def _claude_code(request: Request) -> Reply:
    binary = claude_bin()
    if not binary:
        raise LLMError(NO_BINARY)
    return llm_claude.run(binary, request)


_PROVIDERS: dict[str, Callable[[Request], Reply]] = {
    Provider.CLAUDE_CODE: _claude_code,
    Provider.ANTHROPIC: llm_http.anthropic,
    Provider.OPENAI_COMPATIBLE: llm_http.openai_compatible,
}


def _logged(role: str, name: str, request: Request, *, send: Callable[[Request], Reply]) -> Reply:
    started = time.monotonic()
    reply: Reply | None = None
    try:
        reply = send(request)
        return reply
    finally:
        text = reply.text if reply is not None else ""
        call = llm_usage.Call(
            role=role,
            provider=name,
            model=request.model,
            seconds=time.monotonic() - started,
            input_chars=request.input_chars(),
            output_chars=len(text),
            ok=bool(text.strip()),
            usage=reply.usage if reply is not None else Usage(),
        )
        llm_usage.record(call)


def converse(role: str, request: Request) -> Reply:
    _check_role(role)
    name = provider()
    send = _PROVIDERS.get(name)
    if send is None:
        raise LLMError(f"unknown llm.provider: {name}")
    reply = _logged(role, name, replace(request, model=model_for(role)), send=send)
    text = (reply.text or "").strip()
    if not text:
        raise LLMError(f"{name}: empty response")
    return replace(reply, text=text)


def complete(role: str, system: str, user: str, *, timeout: float) -> str:
    return converse(role, Request("", system, user, timeout)).text


def ask(role: str, system: str, text: str, *, timeout: float) -> str:
    try:
        return complete(role, system, text, timeout=timeout)
    except LLMError as e:
        raise LLMError(f"The model failed: {e}") from None


def _check_http(name: str, model: str) -> tuple[bool, str]:
    if name == Provider.ANTHROPIC:
        sub = llm_http.settings()["anthropic"]
        if not llm_http.key(sub["api_key_secret"], "anthropic", required=False):
            return False, f"anthropic: missing api key (secret {sub['api_key_secret']})"
        return True, f"anthropic: {sub['base_url']} model {model}"
    sub = llm_http.settings()["openai_compatible"]
    if not sub.get("base_url"):
        return False, "openai-compatible: missing base_url"
    if sub.get("api_key_secret") and not llm_http.key(sub["api_key_secret"], "openai-compatible", required=False):
        return False, f"openai-compatible: missing api key (secret {sub['api_key_secret']})"
    return True, f"openai-compatible: {sub['base_url']} model {model}"


def check() -> tuple[bool, str]:
    name = provider()
    if name == Provider.CLAUDE_CODE:
        binary = claude_bin()
        return (True, f"claude-code: {binary}") if binary else (False, NO_BINARY)
    if name not in (Provider.ANTHROPIC, Provider.OPENAI_COMPATIBLE):
        return False, f"unknown llm.provider: {name}"
    try:
        model = model_for(Role.SUMMARY)
    except LLMError as e:
        return False, str(e)
    return _check_http(name, model)
