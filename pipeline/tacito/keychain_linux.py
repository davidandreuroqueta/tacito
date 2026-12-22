from __future__ import annotations

import importlib
from contextlib import closing
from typing import TYPE_CHECKING

if TYPE_CHECKING:
    from keyring.backend import KeyringBackend

SECRET_SERVICE_BACKEND = "keyring.backends.SecretService"


def handles(backend: KeyringBackend) -> bool:
    return type(backend).__module__ == SECRET_SERVICE_BACKEND


def lacks(backend: KeyringBackend, service: str, account: str) -> bool:
    if not handles(backend):
        return False
    library = importlib.import_module("secretstorage")
    with closing(library.dbus_init()) as connection:
        entries = library.search_items(connection, {"service": service, "username": account})
        return next(iter(entries), None) is None
