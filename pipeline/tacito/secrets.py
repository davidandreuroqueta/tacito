from __future__ import annotations

import os

from tacito import config, keychain, platforms


def secret(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if value:
        return value
    service = f"{config.current()['secrets']['keychain_service_prefix']}{name}"
    found = keychain.find(service)
    if found is None:
        store = platforms.secret_store_name()
        raise RuntimeError(
            f"missing secret {name}: neither an environment variable nor an entry in the {store} ({service})"
        )
    return found
