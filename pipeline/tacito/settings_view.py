from __future__ import annotations

from tacito import config, engines, llm, llm_http
from tacito.json_types import JsonObject

ENGINES = [e.value for e in engines.available()]
PROVIDERS = [p.value for p in llm.Provider]
ROLES = ("summary", "after", "email", "live", "brief")
MODEL_KEYS = ("default", *ROLES)


def _effective(role: str) -> str | None:
    try:
        return llm.model_for(role)
    except llm.LLMError:
        return None


def key_set(secret_name: str | None, provider: str) -> bool:
    try:
        return bool(llm_http.key(secret_name, provider, required=False))
    except llm.LLMError:
        return False


def _email_style(style: object) -> str | None:
    if isinstance(style, list):
        return "\n".join(str(s) for s in style) or None
    return style if isinstance(style, str) else None


def _llm(cfg: JsonObject) -> JsonObject:
    settings = cfg["llm"]
    models = settings.get("models") or {}
    anthropic, compatible = settings["anthropic"], settings["openai_compatible"]
    claude = llm.claude_bin()
    return {
        "provider": settings["provider"],
        "providers": PROVIDERS,
        "models": {k: models.get(k) for k in MODEL_KEYS},
        "effective": {role: _effective(role) for role in ROLES},
        "anthropic": {
            "base_url": anthropic["base_url"],
            "key_set": key_set(anthropic["api_key_secret"], llm.Provider.ANTHROPIC),
        },
        "openai_compatible": {
            "base_url": compatible["base_url"],
            "key_set": key_set(compatible.get("api_key_secret"), llm.Provider.OPENAI_COMPATIBLE),
            "key_required": bool(compatible.get("api_key_secret")),
        },
        "claude_code": {"found": claude is not None, "path": claude},
    }


def view() -> JsonObject:
    cfg = config.current()
    return {
        "me": cfg["me"],
        "language": cfg["language"],
        "engine": cfg["engine"],
        "engines": ENGINES,
        "voices_enabled": bool(cfg["voices"]["enabled"]),
        "summary_enabled": bool(cfg["summary"]["enabled"]),
        "summary_structured": bool(cfg["summary"]["structured"]),
        "email_style": _email_style(cfg["email"]["style"]),
        "my_email": cfg["email"]["my_email"],
        "llm": _llm(cfg),
    }
