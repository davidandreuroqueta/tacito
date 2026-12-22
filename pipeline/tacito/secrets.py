from __future__ import annotations

import os

from tacito import config, keychain
from tacito.messages import message


def _from_environment(name: str) -> str:
    return os.environ.get(name, "").strip()


def _service(name: str) -> str:
    return f"{config.current()['secrets']['keychain_service_prefix']}{name}"


def exists(name: str) -> bool:
    return bool(_from_environment(name)) or keychain.exists(_service(name))


def secret(name: str) -> str:
    value = _from_environment(name)
    if value:
        return value
    service = _service(name)
    found = keychain.find(service)
    if found is None:
        raise RuntimeError(message("secret_missing", name=name, store=keychain.secret_store(), service=service))
    return found
