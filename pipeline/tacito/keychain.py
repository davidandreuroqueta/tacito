from __future__ import annotations

import os
import threading
from collections.abc import Callable
from typing import TYPE_CHECKING, Protocol, TypeVar, runtime_checkable

from tacito import keychain_linux, platforms
from tacito.messages import Message, carried, message

if TYPE_CHECKING:
    from keyring.backend import KeyringBackend

BACKEND_VARIABLE = "PYTHON_KEYRING_BACKEND"
STORE_TIMEOUT_S = 60.0
T = TypeVar("T")


class KeychainError(RuntimeError):
    pass


@runtime_checkable
class EntryLookup(Protocol):
    def has_password(self, service: str, username: str) -> bool: ...


def secret_store() -> Message:
    return message(f"store_{platforms.current()}")


def backend() -> KeyringBackend:
    if platforms.current() is platforms.System.MACOS and BACKEND_VARIABLE not in os.environ:
        from tacito.keychain_macos import SecurityCommandKeyring

        return SecurityCommandKeyring()
    import keyring

    return keyring.get_keyring()


def _bounded(call: Callable[[], T]) -> T:
    results: list[T] = []
    errors: list[Exception] = []

    def run() -> None:
        try:
            results.append(call())
        except Exception as e:
            errors.append(e)

    worker = threading.Thread(target=run, daemon=True)
    worker.start()
    worker.join(STORE_TIMEOUT_S)
    if errors:
        raise errors[0]
    if not results:
        raise KeychainError(message("store_silent", store=secret_store(), seconds=f"{STORE_TIMEOUT_S:g}"))
    return results[0]


def _refusal(error: Exception, key: str) -> KeychainError:
    from keyring.errors import KeyringError, NoKeyringError

    if isinstance(error, KeychainError):
        return error
    if isinstance(error, NoKeyringError):
        return KeychainError(message("store_missing"))
    if isinstance(error, KeyringError) and isinstance(carried(error), Message):
        return KeychainError(carried(error))
    return KeychainError(message(key, store=secret_store(), detail=f" ({type(error).__name__})"))


def _read(service: str) -> str | None:
    current, account = backend(), platforms.account()
    if keychain_linux.lacks(current, service, account):
        return None
    return current.get_password(service, account)


def find(service: str) -> str | None:
    try:
        value = _bounded(lambda: _read(service))
    except Exception:
        return None
    return value if value and value.strip() else None


def _has_entry(service: str) -> bool:
    current, account = backend(), platforms.account()
    if isinstance(current, EntryLookup):
        return current.has_password(service, account)
    if keychain_linux.handles(current):
        return not keychain_linux.lacks(current, service, account)
    return current.get_password(service, account) is not None


def exists(service: str) -> bool:
    try:
        return _bounded(lambda: _has_entry(service))
    except Exception:
        return False


def store(service: str, value: str) -> None:
    if any(char in value for char in "\r\n\0"):
        raise KeychainError(message("value_one_line"))
    if not value.strip():
        raise KeychainError(message("value_empty"))
    try:
        _bounded(lambda: backend().set_password(service, platforms.account(), value))
    except Exception as e:
        raise _refusal(e, "store_refused") from None
    if find(service) != value:
        raise KeychainError(message("store_changed", store=secret_store()))


def delete(service: str) -> None:
    try:
        _bounded(lambda: _delete(service))
    except Exception as e:
        raise _refusal(e, "store_refused_to_delete") from None


def _delete(service: str) -> None:
    from keyring.errors import PasswordDeleteError

    current, account = backend(), platforms.account()
    try:
        current.delete_password(service, account)
    except PasswordDeleteError:
        if current.get_password(service, account) is not None:
            raise
