import os
import shutil
import subprocess
import tempfile
from collections.abc import Callable
from enum import StrEnum

from tacito import config, llm_http
from tacito.llm_http import LLMError, Request

__all__ = ["LLMError"]


class Role(StrEnum):
    SUMMARY = "summary"
    LIVE = "live"
    AFTER = "after"
    EMAIL = "email"
    BRIEF = "brief"


class Provider(StrEnum):
    CLAUDE_CODE = "claude-code"
    ANTHROPIC = "anthropic"
    OPENAI_COMPATIBLE = "openai-compatible"


ROLES = tuple(Role)
LEGACY_MODEL_KEY = {
    Role.SUMMARY: ("summary", "model"),
    Role.EMAIL: ("email", "model"),
    Role.LIVE: ("live", "model"),
    Role.AFTER: ("summary", "model"),
    Role.BRIEF: ("live", "model"),
}
ANTHROPIC_DEFAULT_MODEL = "claude-haiku-5-5"
CLAUDE_CODE_DEFAULT_MODEL = "haiku"
MAX_STDERR_TAIL = 300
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


def _provider() -> str:
    provider: str = llm_http.settings()["provider"]
    return provider


def _check_role(role: str) -> Role:
    if role not in ROLES:
        raise LLMError(f"unknown role: {role}")
    return Role(role)


def _legacy_model(role: Role) -> str:
    section, key = LEGACY_MODEL_KEY[role]
    model: str | None = config.current()[section][key]
    return model or CLAUDE_CODE_DEFAULT_MODEL


def model_for(role: str) -> str:
    checked = _check_role(role)
    models = llm_http.settings().get("models") or {}
    model: str | None = models.get(checked) or models.get("default")
    provider = _provider()
    if model:
        return model
    if provider == Provider.CLAUDE_CODE:
        return _legacy_model(checked)
    if provider == Provider.ANTHROPIC:
        return ANTHROPIC_DEFAULT_MODEL
    if provider == Provider.OPENAI_COMPATIBLE:
        raise LLMError("Set llm.models.default for openai-compatible")
    raise LLMError(f"unknown llm.provider: {provider}")


ISOLATION_FLAGS = ("--setting-sources", "project", "--settings", '{"disableAllHooks": true}')


def _run_claude(binary: str, request: Request) -> subprocess.CompletedProcess[str]:
    argv = [binary, "-p", "--model", request.model, "--tools", "", "--strict-mcp-config", *ISOLATION_FLAGS]
    try:
        with tempfile.TemporaryDirectory() as empty:
            return subprocess.run(
                [*argv, "--system-prompt", request.system],
                input=request.user,
                capture_output=True,
                text=True,
                cwd=empty,
                timeout=request.timeout,
                check=False,
            )
    except subprocess.TimeoutExpired:
        raise LLMError("claude-code: timed out") from None
    except OSError as e:
        raise LLMError(f"claude-code: could not run the binary ({type(e).__name__})") from None


def _claude_code(request: Request) -> str:
    binary = claude_bin()
    if not binary:
        raise LLMError(NO_BINARY)
    completed = _run_claude(binary, request)
    if completed.returncode != 0:
        tail = (completed.stderr or "").strip()[-MAX_STDERR_TAIL:]
        raise LLMError(f"claude-code: exit code {completed.returncode}" + (f": {tail}" if tail else ""))
    out = (completed.stdout or "").strip()
    if not out:
        raise LLMError("claude-code: empty response")
    return out


_PROVIDERS: dict[str, Callable[[Request], str]] = {
    Provider.CLAUDE_CODE: _claude_code,
    Provider.ANTHROPIC: llm_http.anthropic,
    Provider.OPENAI_COMPATIBLE: llm_http.openai_compatible,
}


def complete(role: str, system: str, user: str, *, timeout: float) -> str:
    _check_role(role)
    provider = _provider()
    send = _PROVIDERS.get(provider)
    if send is None:
        raise LLMError(f"unknown llm.provider: {provider}")
    out = (send(Request(model_for(role), system, user, timeout)) or "").strip()
    if not out:
        raise LLMError(f"{provider}: empty response")
    return out


def ask(role: str, system: str, text: str, *, timeout: float) -> str:
    try:
        return complete(role, system, text, timeout=timeout)
    except LLMError as e:
        raise LLMError(f"The model failed: {e}") from None


def _check_http(provider: str, model: str) -> tuple[bool, str]:
    if provider == Provider.ANTHROPIC:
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
    provider = _provider()
    if provider == Provider.CLAUDE_CODE:
        binary = claude_bin()
        return (True, f"claude-code: {binary}") if binary else (False, NO_BINARY)
    if provider not in (Provider.ANTHROPIC, Provider.OPENAI_COMPATIBLE):
        return False, f"unknown llm.provider: {provider}"
    try:
        model = model_for(Role.SUMMARY)
    except LLMError as e:
        return False, str(e)
    return _check_http(provider, model)
