from __future__ import annotations

from tacito import keychain
from tacito.messages import message
from tacito.plugins import manifest


def _service(plugin: manifest.Plugin, key: str) -> str:
    return f"tacito/plugin/{plugin.name}/{key}"


def store(plugin: manifest.Plugin, key: str, value: str | None) -> None:
    try:
        if value is None:
            keychain.delete(_service(plugin, key))
        else:
            keychain.store(_service(plugin, key), value)
    except keychain.KeychainError as e:
        problem = "plugin_secret_not_deleted" if value is None else "plugin_secret_not_stored"
        raise manifest.PluginError(message(problem, key=key, store=keychain.secret_store(), reason=e)) from None


def exists(plugin: manifest.Plugin, key: str) -> bool:
    return keychain.exists(_service(plugin, key))


def find(plugin: manifest.Plugin, key: str) -> str | None:
    return keychain.find(_service(plugin, key))
