from __future__ import annotations

import contextlib
import json
import os
from collections.abc import Iterator
from datetime import UTC, datetime
from enum import StrEnum

from tacito import config, files, json_line, secrets
from tacito.json_types import JsonObject
from tacito.messages import message
from tacito.plugins import config_values, keychain, manifest


class Status(StrEnum):
    DISABLED = "disabled"
    ENABLED = "enabled"
    NEEDS_APPROVAL = "needs_approval"


STATE_KEYS = ("enabled", "config", "last_error")


def _cfg() -> JsonObject:
    cfg: JsonObject = config.current()["plugins"]
    return cfg


def _state_path() -> str:
    path: str = _cfg()["state"]
    return os.path.expanduser(path)


def _read_state() -> dict[str, dict[str, JsonObject]]:
    try:
        with open(_state_path(), encoding="utf-8") as f:
            data = json.load(f)
    except (OSError, ValueError):
        data = {}
    data = data if isinstance(data, dict) else {}
    return {k: _dict_of_dicts(data.get(k)) for k in STATE_KEYS}


def _dict_of_dicts(value: object) -> dict[str, JsonObject]:
    return {k: v for k, v in value.items() if isinstance(v, dict)} if isinstance(value, dict) else {}


@contextlib.contextmanager
def _update() -> Iterator[dict[str, dict[str, JsonObject]]]:
    path = _state_path()
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with files.file_lock(path + ".lock"):
        state = _read_state()
        yield state
        files.write_json_atomic(path, state, indent=2, sort_keys=True)


def status(p: manifest.Plugin) -> Status:
    if p.name == manifest.INLINE_NAME:
        return Status.ENABLED
    entry = _read_state()["enabled"].get(p.name)
    if not entry:
        return Status.DISABLED
    return Status.ENABLED if entry.get("hash") == p.manifest_hash else Status.NEEDS_APPROVAL


def enable(p: manifest.Plugin, manifest_hash: str) -> None:
    if manifest_hash != p.manifest_hash:
        raise manifest.PluginError(message("plugin_changed"))
    with _update() as state:
        state["enabled"][p.name] = {"hash": manifest_hash, "approved_at": _now()}


def disable(name: str) -> None:
    with _update() as state:
        state["enabled"].pop(name, None)


def _now() -> str:
    return datetime.now(UTC).isoformat(timespec="seconds")


def set_config(p: manifest.Plugin, key: str, value: str | None) -> None:
    field = next((f for f in p.user_config if f.key == key), None)
    if field is None:
        raise manifest.PluginError(f"plugin {p.name} does not declare config {key}")
    if field.sensitive:
        keychain.store(p, key, value)
        return
    typed = None if value is None else config_values.typed(field, value)
    with _update() as state:
        values = state["config"].setdefault(p.name, {})
        if typed is None:
            values.pop(key, None)
        else:
            values[key] = typed


def forget_secrets(p: manifest.Plugin) -> None:
    for field in p.user_config:
        if field.sensitive and keychain.exists(p, field.key):
            keychain.store(p, field.key, None)


def _secret_override(p: manifest.Plugin, key: str) -> str | None:
    name: str | None = (_cfg().get("secrets") or {}).get(p.name, {}).get(key)
    return name


def _secret_is_set(p: manifest.Plugin, key: str) -> bool:
    override = _secret_override(p, key)
    return secrets.exists(override) if override else keychain.exists(p, key)


def _secret(p: manifest.Plugin, key: str) -> str | None:
    override = _secret_override(p, key)
    if override:
        try:
            return secrets.secret(override)
        except RuntimeError:
            return None
    return keychain.find(p, key)


def resolve_config(p: manifest.Plugin) -> tuple[JsonObject, dict[str, str]]:
    stored = _read_state()["config"].get(p.name, {})
    public: JsonObject = {}
    found: dict[str, str] = {}
    for f in p.user_config:
        if f.sensitive:
            secret = _secret(p, f.key)
            if secret is not None:
                found[f.key] = secret
        else:
            value = stored.get(f.key, f.default)
            if value is not None:
                public[f.key] = config_values.typed(f, value)
        if f.required and f.key not in public and f.key not in found:
            raise manifest.PluginError(message("plugin_setting_missing", key=f.key, name=p.name))
    return public, found


def describe_config(p: manifest.Plugin) -> list[JsonObject]:
    stored = _read_state()["config"].get(p.name, {})
    fields = []
    for f in p.user_config:
        value = None if f.sensitive else config_values.display(stored.get(f.key, f.default))
        is_set = _secret_is_set(p, f.key) if f.sensitive else value is not None
        fields.append(
            {
                "key": f.key,
                "type": f.type,
                "title": f.title,
                "description": f.description,
                "sensitive": f.sensitive,
                "required": f.required,
                "value": value,
                "set": is_set,
            }
        )
    return fields


def record_result(name: str, event: str, error: str | None) -> None:
    with _update() as state:
        if error is None:
            state["last_error"].pop(name, None)
        else:
            state["last_error"][name] = {"event": event, "error": json_line.error_text(error), "at": _now()}


def last_error(name: str) -> JsonObject | None:
    return _read_state()["last_error"].get(name)


def awaiting_approval() -> list[manifest.Plugin]:
    found, _ = manifest.discover(_cfg()["dir"])
    return [p for p in found if status(p) == Status.NEEDS_APPROVAL]


def enabled_plugins() -> list[manifest.Plugin]:
    cfg = _cfg()
    found, _ = manifest.discover(cfg["dir"])
    plugins = [p for p in found if status(p) == Status.ENABLED]
    try:
        inline = manifest.inline_plugin(cfg.get("inline"))
    except (manifest.PluginError, ValueError, TypeError, AttributeError, RecursionError) as e:
        record_result(manifest.INLINE_NAME, "load", f"invalid plugins.inline: {e}")
        inline = None
    return plugins + ([inline] if inline else [])
