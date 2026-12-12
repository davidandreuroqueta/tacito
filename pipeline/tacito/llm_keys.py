from __future__ import annotations

import re
from urllib.parse import urlsplit

from tacito import config, llm_http
from tacito.llm_types import LLMError

BASE_URL_KEY = "llm.openai_compatible.base_url"
SECRET_PATH = ("llm", "openai_compatible", "api_key_secret")
OPENAI_HOST = "api.openai.com"
OPENAI_SECRET = "OPENAI_API_KEY"


def host(base_url: str) -> str:
    return urlsplit(base_url).netloc.rpartition("@")[2].lower()


def same_host(one: str, other: str) -> bool:
    return host(one) == host(other)


def secret_name(base_url: str) -> str:
    server = host(base_url)
    if server == OPENAI_HOST:
        return OPENAI_SECRET
    words = re.sub(r"[^A-Z0-9]", "_", server.upper().replace("-", "__"))
    return f"SERVER_{words}_API_KEY"


def stored_secret_name(base_url: str) -> str | None:
    name = secret_name(base_url)
    try:
        return name if llm_http.key(name, "openai-compatible", required=False) else None
    except LLMError:
        return None


def current_base_url() -> str:
    return str(config.current()["llm"]["openai_compatible"]["base_url"])
