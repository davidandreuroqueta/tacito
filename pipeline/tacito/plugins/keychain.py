from __future__ import annotations

from tacito import keychain, platforms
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
        action = f"delete {key} from" if value is None else f"store {key} in"
        raise manifest.PluginError(f"could not {action} the {platforms.secret_store_name()}: {e}") from None


def exists(plugin: manifest.Plugin, key: str) -> bool:
    return keychain.exists(_service(plugin, key))


def find(plugin: manifest.Plugin, key: str) -> str | None:
    return keychain.find(_service(plugin, key))
