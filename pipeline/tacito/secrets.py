from __future__ import annotations

import os

from tacito import config, keychain


def secret(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if value:
        return value
    service = f"{config.current()['secrets']['keychain_service_prefix']}{name}"
    found = keychain.find(service)
    if found is None:
        raise RuntimeError(f"missing secret {name}: neither an environment variable nor a Keychain entry ({service})")
    return found
