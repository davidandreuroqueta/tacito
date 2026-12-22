from __future__ import annotations

import copy
import json
import os
import shutil
from collections.abc import Callable

from tacito import files, legacy, platforms
from tacito.config_defaults import DEFAULTS as DEFAULTS
from tacito.config_types import ConfigError as ConfigError
from tacito.config_types import check_types
from tacito.json_types import JsonObject
from tacito.legacy_config import LEGACY_CONFIG_DIR as LEGACY_CONFIG_DIR
from tacito.legacy_config import LEGACY_DEFAULTS as LEGACY_DEFAULTS
from tacito.messages import message

CONFIG_DIR = platforms.config_dir()


def config_path() -> str:
    return os.path.expanduser(os.environ.get("TACITO_CONFIG") or f"{CONFIG_DIR}/config.json")


def merged(base: JsonObject, extra: JsonObject) -> JsonObject:
    result = copy.deepcopy(base)
    for key, value in extra.items():
        result[key] = merged(base[key], value) if isinstance(value, dict) and isinstance(base.get(key), dict) else value
    return result


def pin_legacy_defaults(upgraded: JsonObject) -> JsonObject:
    pinned = dict(upgraded)
    for key, value in LEGACY_DEFAULTS.items():
        pinned.setdefault(key, copy.deepcopy(value))
    return pinned


def read_object(path: str) -> JsonObject:
    with open(path, encoding="utf-8") as f:
        doc = json.load(f)
    if not isinstance(doc, dict):
        raise ValueError("not a JSON object")
    return doc


def _reading_problem(path: str, error: OSError | ValueError) -> str:
    if isinstance(error, json.JSONDecodeError):
        return message("config_not_json", path=path, line=error.lineno, column=error.colno, detail=error.msg)
    if isinstance(error, OSError):
        return message("config_unreadable", path=path, detail=error.strerror or type(error).__name__)
    return f"{path}: {error}"


def _read_user_config(path: str, *, upgrade: Callable[[JsonObject], JsonObject]) -> JsonObject:
    try:
        doc = upgrade(legacy.upgrade("config", read_object(path)))
    except (OSError, ValueError) as e:
        raise ConfigError(_reading_problem(path, e)) from e
    check_types(doc, DEFAULTS)
    return doc


def _user_config(path: str) -> JsonObject:
    if os.path.exists(path):
        return _read_user_config(path, upgrade=lambda doc: doc)
    legacy_config = os.path.join(os.path.expanduser(LEGACY_CONFIG_DIR), "config.json")
    if not os.environ.get("TACITO_CONFIG") and os.path.isfile(legacy_config):
        return _read_user_config(legacy_config, upgrade=pin_legacy_defaults)
    return {}


def load(path: str | None = None) -> JsonObject:
    return merged(DEFAULTS, _user_config(path or config_path()))


class _Current:
    loaded: JsonObject | None = None


def current() -> JsonObject:
    if _Current.loaded is None:
        _Current.loaded = load()
    return _Current.loaded


def replace(cfg: JsonObject) -> None:
    _Current.loaded = cfg


def reset() -> None:
    _Current.loaded = None


def set_python(path: str, python: str) -> bool:
    doc = read_object(path)
    if doc.get("python") == python:
        return False
    shutil.copy2(path, path + ".bak")
    doc["python"] = python
    files.write_text_atomic(path, files.json_text(doc, indent=2) + "\n")
    return True


def language() -> str:
    return str(current()["language"])


def meetings_dir() -> str:
    return os.path.expanduser(str(current()["meetings_dir"]))


def index_path() -> str:
    return os.path.join(meetings_dir(), "index.sqlite")
