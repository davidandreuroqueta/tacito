import sys
import unittest
from unittest import mock

import fake_keyring
import fake_security
import keyring.backends.fail
import keyring.backends.null
import keyring.errors
import support

from tacito import keychain, keychain_linux, keychain_macos, platforms, secrets
from tacito.keychain_macos import SecurityCommandKeyring
from tacito.platforms import System

SERVICE = "tacito/test/TOKEN"
POSIX_ONLY = unittest.skipIf(platforms.current() is System.WINDOWS, "the fake security command is a shell script")


def use_security_command(test):
    patch = mock.patch.object(keychain, "backend", return_value=SecurityCommandKeyring())
    patch.start()
    test.addCleanup(patch.stop)


class BackendTests(support.IsolatedCase):
    def test_tests_never_reach_a_real_store(self):
        self.assertIsInstance(keychain.backend(), keyring.backends.null.Keyring)

    def test_macos_keeps_reading_the_entries_of_the_security_command(self):
        with (
            mock.patch.object(platforms, "current", return_value=System.MACOS),
            mock.patch.dict(keychain.os.environ),
        ):
            keychain.os.environ.pop(keychain.BACKEND_VARIABLE)
            self.assertIsInstance(keychain.backend(), SecurityCommandKeyring)


class StoreTests(support.IsolatedCase):
    def setUp(self):
        self.fake = fake_keyring.install(self)

    def test_a_value_is_stored_under_the_user_account(self):
        keychain.store(SERVICE, "v")
        self.assertEqual(self.fake.values(), {f"{SERVICE}|{platforms.account()}": "v"})
        self.assertEqual(keychain.find(SERVICE), "v")

    def test_delete_is_quiet_when_missing(self):
        keychain.delete(SERVICE)
        keychain.store(SERVICE, "v")
        keychain.delete(SERVICE)
        self.assertIsNone(keychain.find(SERVICE))

    def test_an_entry_that_cannot_be_deleted_is_an_error(self):
        keychain.store(SERVICE, "v")
        refused = keyring.errors.PasswordDeleteError("busy")
        with (
            mock.patch.object(self.fake, "delete_password", side_effect=refused),
            self.assertRaisesRegex(keychain.KeychainError, "refused to delete"),
        ):
            keychain.delete(SERVICE)

    def test_a_blank_value_is_refused(self):
        with self.assertRaisesRegex(keychain.KeychainError, "the value is empty"):
            keychain.store(SERVICE, "  ")
        self.assertEqual(self.fake.values(), {})

    def test_an_entry_exists_only_after_it_is_stored(self):
        self.assertFalse(keychain.exists(SERVICE))
        keychain.store(SERVICE, "v")
        self.assertTrue(keychain.exists(SERVICE))

    def test_a_store_that_fails_counts_as_having_no_entry(self):
        with mock.patch.object(keychain, "backend", side_effect=OSError("locked")):
            self.assertFalse(keychain.exists(SERVICE))

    def test_without_a_secret_store_the_advice_is_an_environment_variable(self):
        with (
            mock.patch.object(keychain, "backend", return_value=keyring.backends.fail.Keyring()),
            self.assertRaisesRegex(keychain.KeychainError, "use an environment variable"),
        ):
            keychain.store(SERVICE, "v")


class SecretServiceTests(support.IsolatedCase):
    def setUp(self):
        self.queries = []
        self.entries = {}
        self.connection = mock.Mock()
        library = mock.Mock(dbus_init=lambda: self.connection, search_items=self.search)
        patch = mock.patch.dict(sys.modules, {"secretstorage": library})
        patch.start()
        self.addCleanup(patch.stop)
        kind = type("Keyring", (keyring.backends.null.Keyring,), {"__module__": keychain_linux.SECRET_SERVICE_BACKEND})
        self.backend = kind()
        self.read = mock.patch.object(kind, "get_password", side_effect=lambda service, _account: self.entries[service])
        self.reading = self.read.start()
        self.addCleanup(self.read.stop)
        patch = mock.patch.object(keychain, "backend", return_value=self.backend)
        patch.start()
        self.addCleanup(patch.stop)

    def search(self, connection, attributes):
        self.assertIs(connection, self.connection)
        self.queries.append(attributes)
        return iter([mock.Mock()] if attributes["service"] in self.entries else [])

    def test_a_missing_entry_does_not_ask_to_unlock_the_store(self):
        self.assertIsNone(keychain.find(SERVICE))
        self.assertEqual(self.queries, [{"service": SERVICE, "username": platforms.account()}])
        self.reading.assert_not_called()
        self.connection.close.assert_called_once()

    def test_an_entry_that_exists_is_read(self):
        self.entries[SERVICE] = "v"
        self.assertEqual(keychain.find(SERVICE), "v")

    def test_checking_for_an_entry_never_reads_it(self):
        self.assertFalse(keychain.exists(SERVICE))
        self.entries[SERVICE] = "v"
        self.assertTrue(keychain.exists(SERVICE))
        self.reading.assert_not_called()


@POSIX_ONLY
class SecurityCommandTests(support.IsolatedCase):
    def setUp(self):
        self.fake = fake_security.install(self)
        use_security_command(self)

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

    def test_checking_for_an_entry_never_asks_for_its_value(self):
        self.assertFalse(keychain.exists(SERVICE))
        keychain.store(SERVICE, "s3cr3t-value")
        before = len(self.fake.argv_seen())
        self.assertTrue(keychain.exists(SERVICE))
        self.assertEqual(
            self.fake.argv_seen()[before:], [["find-generic-password", "-s", SERVICE, "-a", platforms.account()]]
        )

    def test_a_secret_is_found_by_name_in_the_environment_or_the_keychain(self):
        support.use_config(self, {"secrets": {"keychain_service_prefix": "tacito/test/"}})
        self.assertFalse(secrets.exists("TOKEN"))
        with mock.patch.dict(keychain.os.environ, {"TOKEN": "v"}):
            self.assertTrue(secrets.exists("TOKEN"))
        keychain.store(SERVICE, "v")
        self.assertTrue(secrets.exists("TOKEN"))

    def test_secrets_read_through_the_same_lookup(self):
        support.use_config(self, {"secrets": {"keychain_service_prefix": "tacito/test/"}})
        keychain.store(SERVICE, "k" * 300)
        self.assertEqual(secrets.secret("TOKEN"), "k" * 300)

    def test_the_command_runs_in_its_own_session_with_a_timeout(self):
        done = keychain_macos.subprocess.CompletedProcess(["security"], 0, "v\n", "")
        with mock.patch.object(keychain_macos.subprocess, "run", return_value=done) as run:
            self.assertEqual(keychain.find(SERVICE), "v")
        self.assertTrue(run.call_args.kwargs["start_new_session"])
        self.assertEqual(run.call_args.kwargs["timeout"], keychain_macos.KEYCHAIN_TIMEOUT_S)

    def test_a_refusal_and_a_hang_are_errors_without_the_value(self):
        hung = keychain_macos.subprocess.TimeoutExpired(["security"], 1)
        with mock.patch.object(keychain_macos.subprocess, "run", side_effect=hung):
            self.assertIsNone(keychain.find(SERVICE))
            with self.assertRaisesRegex(keychain.KeychainError, "^the Keychain refused the value$"):
                keychain.store(SERVICE, "s3cr3t")
            with self.assertRaisesRegex(keychain.KeychainError, "^the Keychain refused to delete the value$"):
                keychain.delete(SERVICE)


@POSIX_ONLY
class TruncatingKeychainTests(support.IsolatedCase):
    def setUp(self):
        use_security_command(self)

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
