import unittest

import fake_security
import support

from tacito import keychain, secrets

SERVICE = "tacito/test/TOKEN"


class KeychainTests(support.IsolatedCase):
    def setUp(self):
        self.fake = fake_security.install(self)

    def test_a_secret_longer_than_getpass_keeps_every_character(self):
        value = "t" * 200 + "-end"
        keychain.store(SERVICE, value)
        self.assertEqual(keychain.find(SERVICE), value)

    def test_quotes_backslashes_and_spaces_survive_the_interactive_line(self):
        value = "a \"quoted\" \\ back\\\\slash 'single' $HOME `x` end "
        keychain.store(SERVICE, value)
        self.assertEqual(keychain.find(SERVICE), value)

    def test_the_value_never_travels_in_argv(self):
        keychain.store(SERVICE, "s3cr3t-value")
        self.assertEqual(self.fake.argv_seen()[0], ["-i"])
        self.assertTrue(all("s3cr3t-value" not in " ".join(argv) for argv in self.fake.argv_seen()))

    def test_a_value_too_long_for_the_command_line_is_refused_before_running(self):
        with self.assertRaisesRegex(keychain.KeychainError, "too long"):
            keychain.store(SERVICE, "x" * 5000)
        self.assertEqual(self.fake.argv_seen(), [])

    def test_line_breaks_and_nul_are_refused(self):
        for value in ("a\nb", "a\rb", "a\0b"):
            with self.assertRaises(keychain.KeychainError):
                keychain.store(SERVICE, value)
        self.assertEqual(self.fake.argv_seen(), [])

    def test_delete_is_quiet_when_missing(self):
        keychain.delete(SERVICE)
        keychain.store(SERVICE, "v")
        keychain.delete(SERVICE)
        self.assertIsNone(keychain.find(SERVICE))

    def test_secrets_read_through_the_same_lookup(self):
        support.use_config(self, {"secrets": {"keychain_service_prefix": "tacito/test/"}})
        keychain.store(SERVICE, "k" * 300)
        self.assertEqual(secrets.secret("TOKEN"), "k" * 300)


class TruncatingKeychainTests(support.IsolatedCase):
    def test_a_truncated_value_fails_loudly(self):
        fake_security.install(self, keep_chars=128)
        with self.assertRaisesRegex(keychain.KeychainError, "different value"):
            keychain.store(SERVICE, "t" * 200)

    def test_a_short_value_is_unaffected(self):
        fake_security.install(self, keep_chars=128)
        keychain.store(SERVICE, "short")
        self.assertEqual(keychain.find(SERVICE), "short")


if __name__ == "__main__":
    unittest.main()
