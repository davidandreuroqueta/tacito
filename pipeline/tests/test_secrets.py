import os
import subprocess
import unittest

import support

from tacito import keychain, secrets


class SecretTests(support.IsolatedCase):
    def setUp(self):
        support.use_config(self, {"secrets": {"keychain_service_prefix": "pfx/"}})
        self.calls = []
        self.run, self.env = keychain.subprocess.run, dict(os.environ)
        os.environ.pop("TACITO_TEST_X", None)

    def tearDown(self):
        keychain.subprocess.run = self.run
        os.environ.clear()
        os.environ.update(self.env)

    def record(self, returncode, stdout=""):
        def fake(args, **kw):
            self.calls.append(args)
            return subprocess.CompletedProcess(args, returncode, stdout=stdout, stderr="")

        keychain.subprocess.run = fake

    def test_environment_variable_wins(self):
        self.record(0, "k\n")
        os.environ["TACITO_TEST_X"] = "v"
        self.assertEqual(secrets.secret("TACITO_TEST_X"), "v")
        self.assertEqual(self.calls, [])

    def test_keychain_with_prefix(self):
        self.record(0, "k\n")
        self.assertEqual(secrets.secret("TACITO_TEST_X"), "k")
        args = self.calls[0]
        self.assertEqual(args[args.index("-s") + 1], "pfx/TACITO_TEST_X")

    def test_missing_secret_names_it_but_leaks_nothing(self):
        self.record(44)
        with self.assertRaises(RuntimeError) as cm:
            secrets.secret("TACITO_TEST_X")
        self.assertIn("TACITO_TEST_X", str(cm.exception))
        self.assertIn("pfx/TACITO_TEST_X", str(cm.exception))

    def test_a_hung_keychain_is_a_missing_secret_after_a_bounded_wait(self):
        timeouts = []

        def hung(args, **kw):
            timeouts.append(kw.get("timeout"))
            raise subprocess.TimeoutExpired(args, kw.get("timeout"))

        keychain.subprocess.run = hung
        with self.assertRaisesRegex(RuntimeError, "missing secret TACITO_TEST_X"):
            secrets.secret("TACITO_TEST_X")
        self.assertEqual(timeouts, [keychain.KEYCHAIN_TIMEOUT_S])


if __name__ == "__main__":
    unittest.main()
