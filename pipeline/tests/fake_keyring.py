import json
import os
import shutil
import tempfile
import unittest
from pathlib import Path
from unittest import mock

import keyring.backend
import keyring.errors


class FakeKeyring(keyring.backend.KeyringBackend):
    priority = 0.1

    def __init__(self, folder: str = "", keep_chars: int | None = None) -> None:
        self.items = Path(folder or os.environ["FAKE_KEYRING"]) / "items.json"
        self.keep_chars = keep_chars

    def values(self) -> dict[str, str]:
        return json.loads(self.items.read_text(encoding="utf-8")) if self.items.exists() else {}

    def _write(self, values: dict[str, str]) -> None:
        self.items.write_text(json.dumps(values), encoding="utf-8")

    def get_password(self, service: str, username: str) -> str | None:
        return self.values().get(f"{service}|{username}")

    def set_password(self, service: str, username: str, password: str) -> None:
        self._write(self.values() | {f"{service}|{username}": password[: self.keep_chars]})

    def delete_password(self, service: str, username: str) -> None:
        values = self.values()
        if values.pop(f"{service}|{username}", None) is None:
            raise keyring.errors.PasswordDeleteError(service)
        self._write(values)


def install(test: unittest.TestCase, *, keep_chars: int | None = None) -> FakeKeyring:
    from tacito import keychain

    folder = tempfile.mkdtemp(prefix="tacito-fake-keyring-")
    test.addCleanup(shutil.rmtree, folder, ignore_errors=True)
    fake = FakeKeyring(folder, keep_chars)
    patch = mock.patch.object(keychain, "backend", return_value=fake)
    patch.start()
    test.addCleanup(patch.stop)
    return fake
