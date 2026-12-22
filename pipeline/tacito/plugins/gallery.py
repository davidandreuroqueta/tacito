from __future__ import annotations

import os
import shutil
import tempfile
from enum import StrEnum
from pathlib import Path

import tacito
from tacito import config, platforms
from tacito.json_types import JsonObject
from tacito.messages import message
from tacito.plugins import display, manifest, state
from tacito.plugins.folder_digest import folder_digest

MANIFEST = "plugin.json"
MACOS_ONLY = frozenset({"apple-notes"})
LEFT_OUT = shutil.ignore_patterns("__pycache__", "*.pyc", ".DS_Store", ".mypy_cache", ".pytest_cache", ".ruff_cache")


class Source(StrEnum):
    BUNDLED = "bundled"
    CUSTOM = "custom"


def bundled_dir() -> str:
    return str(Path(tacito.__file__).resolve().parents[2] / "plugins")


def user_dir() -> str:
    plugins_dir: str = config.current()["plugins"]["dir"]
    return os.path.expanduser(plugins_dir)


def _subfolders(path: str) -> list[str]:
    if not os.path.isdir(path):
        return []
    return [os.path.join(path, e) for e in sorted(os.listdir(path)) if not e.startswith(".")]


def _has_manifest(path: str) -> bool:
    return os.path.isfile(os.path.join(path, MANIFEST))


def _runs_here(name: str) -> bool:
    return name not in MACOS_ONLY or platforms.current() is platforms.System.MACOS


def bundled_folders() -> list[str]:
    found: list[str] = []
    for path in _subfolders(bundled_dir()):
        if _has_manifest(path):
            found.append(path)
        else:
            found += [sub for sub in _subfolders(path) if _has_manifest(sub)]
    return [path for path in found if _runs_here(os.path.basename(path))]


def origin(plugin: manifest.Plugin) -> JsonObject:
    original = next((path for path in bundled_folders() if os.path.basename(path) == plugin.name), None)
    same = original is not None and folder_digest(original, LEFT_OUT) == plugin.manifest_hash
    return {"source": Source.BUNDLED if same else Source.CUSTOM, "modified": original is not None and not same}


def bundled() -> tuple[list[manifest.Plugin], list[JsonObject]]:
    plugins: list[manifest.Plugin] = []
    invalid: list[JsonObject] = []
    for path in bundled_folders():
        try:
            plugins.append(manifest.load_plugin(path))
        except (manifest.PluginError, OSError) as e:
            invalid.append({"dir": path, "error": str(e)})
    return plugins, invalid


def _installed(name: str) -> bool:
    return os.path.lexists(os.path.join(user_dir(), name))


def _item(p: manifest.Plugin) -> JsonObject:
    return {
        "name": p.name,
        "version": p.version,
        "description": p.description,
        **display.fields(p),
        "scopes": list(p.scopes),
        "events": sorted({h.event.value for h in p.hooks}),
        "installed": _installed(p.name),
    }


def catalog() -> JsonObject:
    plugins, invalid = bundled()
    return {"ok": True, "dir": bundled_dir(), "plugins": [_item(p) for p in plugins], "invalid": invalid}


def _bundled_plugin(name: str) -> manifest.Plugin:
    plugin = next((p for p in bundled()[0] if p.name == name), None)
    if plugin is None:
        raise manifest.PluginError(f"{name} is not a bundled plugin")
    return plugin


def install(name: str) -> JsonObject:
    plugin = _bundled_plugin(name)
    base = user_dir()
    target = os.path.join(base, plugin.name)
    if os.path.lexists(target):
        raise manifest.PluginError(message("plugin_installed", name=plugin.name))
    os.makedirs(base, exist_ok=True)
    staging = tempfile.mkdtemp(prefix=".install-", dir=base)
    try:
        shutil.copytree(plugin.root, os.path.join(staging, plugin.name), symlinks=True, ignore=LEFT_OUT)
        os.rename(os.path.join(staging, plugin.name), target)
    finally:
        shutil.rmtree(staging, ignore_errors=True)
    state.disable(plugin.name)
    return {"ok": True, "name": plugin.name, "status": state.status(manifest.load_plugin(target))}


def _installed_copy(path: str) -> list[manifest.Plugin]:
    try:
        return [manifest.load_plugin(path)]
    except (manifest.PluginError, OSError):
        return []


def uninstall(name: str) -> JsonObject:
    original = next((p for p in bundled()[0] if p.name == name), None)
    if original is None:
        raise manifest.PluginError(
            f"{name} is not a bundled plugin: custom plugins are removed by deleting their folder"
        )
    target = os.path.join(user_dir(), name)
    state.disable(name)
    for plugin in (*_installed_copy(target), original):
        state.forget_secrets(plugin)
    if os.path.islink(target):
        os.unlink(target)
    elif os.path.isdir(target):
        shutil.rmtree(target)
    return {"ok": True, "name": name, "status": state.Status.DISABLED}
