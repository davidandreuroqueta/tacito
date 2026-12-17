import os
import unittest
from unittest import mock

import fake_keyring
import support

from tacito import keychain, platforms, secrets


class SecretTests(support.IsolatedCase):
    def setUp(self):
        support.use_config(self, {"secrets": {"keychain_service_prefix": "pfx/"}})
        env = mock.patch.dict(os.environ)
        env.start()
        self.addCleanup(env.stop)
        os.environ.pop("TACITO_TEST_X", None)
        self.store = fake_keyring.install(self)

    def test_environment_variable_wins(self):
        os.environ["TACITO_TEST_X"] = "v"
        self.assertEqual(secrets.secret("TACITO_TEST_X"), "v")
        keychain.backend.assert_not_called()

    def test_the_store_is_read_with_the_prefix(self):
        self.store.set_password("pfx/TACITO_TEST_X", platforms.account(), "k")
        self.assertEqual(secrets.secret("TACITO_TEST_X"), "k")

    def test_missing_secret_names_it_and_the_store(self):
        with self.assertRaises(RuntimeError) as cm:
            secrets.secret("TACITO_TEST_X")
        self.assertIn("missing secret TACITO_TEST_X", str(cm.exception))
        self.assertIn(f"{platforms.secret_store_name()} (pfx/TACITO_TEST_X)", str(cm.exception))


if __name__ == "__main__":
    unittest.main()
