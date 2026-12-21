from __future__ import annotations

import json
import sys
import time
from collections.abc import Callable

from tacito import config, config_write, json_line, keychain, legacy, llm, llm_http, llm_keys
from tacito.json_types import JsonObject
from tacito.settings_values import InvalidValue, parse
from tacito.settings_view import view

USAGE = "usage: tacito settings get | set <key> <json-value> | secret <provider> [--unset] | test-llm"
SECRET_KEYS = {
    llm.Provider.ANTHROPIC.value: ("llm", "anthropic", "api_key_secret"),
    llm.Provider.OPENAI_COMPATIBLE.value: llm_keys.SECRET_PATH,
}
PROVIDER_KEY = "llm.provider"
TEST_SYSTEM = "You are a connection check. Answer with the single word OK."
TEST_USER = "Reply OK."
TEST_TIMEOUT_S = 60.0


def _settings() -> JsonObject:
    return {"ok": True, "settings": view()}


def _put(path: tuple[str, ...], value: object) -> Callable[[JsonObject], bool]:
    def apply(doc: JsonObject) -> bool:
        if legacy.has_conflict("config", doc):
            raise ValueError("config.json has an old and a new name for the same setting: open the app first")
        upgraded = legacy.upgrade("config", doc)
        node = upgraded
        for key in path[:-1]:
            child = node.get(key)
            node[key] = child if isinstance(child, dict) else {}
            node = node[key]
        if path[-1] in node and node[path[-1]] == value and upgraded == doc:
            return False
        node[path[-1]] = value
        doc.clear()
        doc.update(upgraded)
        return True

    return apply


def _put_all(values: dict[tuple[str, ...], object]) -> Callable[[JsonObject], bool]:
    def apply(doc: JsonObject) -> bool:
        return any([_put(path, value)(doc) for path, value in values.items()])

    return apply


def _chosen_models() -> list[tuple[str, ...]]:
    chosen = llm_http.settings().get("models") or {}
    return [("llm", "models", role) for role, name in chosen.items() if name]


def set_value(key: str, value: object) -> JsonObject:
    values: dict[tuple[str, ...], object] = {tuple(key.split(".")): value}
    another_provider = key == PROVIDER_KEY and value != llm.provider()
    another_server = key == llm_keys.BASE_URL_KEY and not llm_keys.same_host(str(value), llm_keys.current_base_url())
    if another_server:
        values[llm_keys.SECRET_PATH] = llm_keys.stored_secret_name(str(value))
    if another_provider or (another_server and llm.provider() == llm.Provider.OPENAI_COMPATIBLE):
        values |= dict.fromkeys(_chosen_models())
    config_write.edit(_put_all(values))
    return _settings()


def _service(name: str) -> str:
    prefix: str = config.current()["secrets"]["keychain_service_prefix"]
    return f"{prefix}{name}"


def _secret_name(provider: str) -> str | None:
    node: object = config.current()
    for key in SECRET_KEYS[provider]:
        node = node.get(key) if isinstance(node, dict) else None
    return node if isinstance(node, str) and node else None


def store_secret(provider: str, value: str) -> JsonObject:
    name = _secret_name(provider)
    if name is None:
        name = llm_keys.secret_name(llm_keys.current_base_url())
        config_write.edit(_put(SECRET_KEYS[provider], name))
    keychain.store(_service(name), value)
    return _settings()


def remove_secret(provider: str) -> JsonObject:
    name = _secret_name(provider)
    if name is not None:
        keychain.delete(_service(name))
        if provider == llm.Provider.OPENAI_COMPATIBLE:
            config_write.edit(_put(SECRET_KEYS[provider], None))
    return _settings()


def test_llm() -> JsonObject:
    started = time.monotonic()
    try:
        reply = llm.complete(llm.Role.SUMMARY, TEST_SYSTEM, TEST_USER, timeout=TEST_TIMEOUT_S)
        working, detail = True, f"{llm.model_for(llm.Role.SUMMARY)}: {reply}"
    except Exception as e:
        working, detail = False, str(e) or type(e).__name__
    seconds = round(time.monotonic() - started, 2)
    return {"ok": True, "working": working, "detail": json_line.error_text(detail), "seconds": seconds}


def _secret_command(rest: list[str]) -> Callable[[], JsonObject]:
    words = [w for w in rest if w != "--unset"]
    if len(words) != 1 or words[0] not in SECRET_KEYS or len(rest) > 2:
        raise InvalidValue(USAGE)
    provider = words[0]
    if "--unset" in rest:
        return lambda: remove_secret(provider)
    value = sys.stdin.readline().strip()
    if not value:
        raise InvalidValue("pass the key as one line on stdin, or --unset")
    return lambda: store_secret(provider, value)


def command(args: list[str]) -> Callable[[], JsonObject]:
    action, rest = (args[0], args[1:]) if args else ("", [])
    if action == "get" and not rest:
        return _settings
    if action == "test-llm" and not rest:
        return test_llm
    if action == "set" and len(rest) == 2:
        key, value = rest[0], parse(rest[0], rest[1])
        return lambda: set_value(key, value)
    if action == "secret":
        return _secret_command(rest)
    raise InvalidValue(USAGE)


def main(args: list[str]) -> int:
    try:
        produce = command(args)
    except InvalidValue as e:
        print(json.dumps({"ok": False, "error": json_line.error_text(str(e))}, ensure_ascii=False))
        return 2
    result = json_line.answer(produce, sys.stdout)
    return 0 if result is not None else 1


SETTINGS_COMMANDS: dict[str, Callable[[list[str]], int]] = {"settings": main}
