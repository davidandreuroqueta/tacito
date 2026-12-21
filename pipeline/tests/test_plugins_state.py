import json
import os
import tempfile
import threading
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest import mock

import fake_keyring
import support
from test_plugins_manifest import write_plugin

from tacito import config, keychain, platforms
from tacito.plugins import manifest, state

EXT = {
    "api": 1,
    "userConfig": {
        "TOKEN": {"type": "string", "title": "Token", "sensitive": True},
        "TEAM": {"type": "string", "title": "Team", "required": True},
        "MODE": {"type": "string", "title": "Mode", "default": "fast"},
    },
}


class StateCase(support.IsolatedCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = tmp.name
        self.dir = os.path.join(self.base, "plugins")
        self.state = os.path.join(self.base, "state.json")
        patch = mock.patch.dict(
            config.current()["plugins"], {"dir": self.dir, "state": self.state, "secrets": {}, "inline": None}
        )
        patch.start()
        self.addCleanup(patch.stop)
        self.root = write_plugin(self.dir, "demo", EXT)
        self.p = manifest.load_plugin(self.root)

    def saved(self):
        with open(self.state) as f:
            return json.load(f)

    def test_disabled_by_default(self):
        self.assertEqual(state.status(self.p), "disabled")
        self.assertEqual(state.enabled_plugins(), [])

    def test_enable_requires_current_hash(self):
        with self.assertRaisesRegex(manifest.PluginError, "manifest changed: review it again"):
            state.enable(self.p, "0" * 64)
        state.enable(self.p, self.p.manifest_hash)
        self.assertEqual(state.status(self.p), "enabled")
        self.assertEqual([p.name for p in state.enabled_plugins()], ["demo"])
        state.disable("demo")
        self.assertEqual(state.status(self.p), "disabled")

    def test_concurrent_updates_are_not_lost(self):
        names = [f"plugin-{i}" for i in range(8)]
        start = threading.Barrier(len(names), timeout=10)

        def record(name):
            start.wait()
            state.record_result(name, "brief.daily", f"failed {name}")

        with ThreadPoolExecutor(len(names)) as pool:
            list(pool.map(record, names))
        self.assertEqual(sorted(self.saved()["last_error"]), names)

    def test_manifest_change_needs_approval(self):
        state.enable(self.p, self.p.manifest_hash)
        write_plugin(self.dir, "demo", {**EXT, "scopes": ["tasks"]})
        changed = manifest.load_plugin(self.root)
        self.assertEqual(state.status(changed), "needs_approval")
        self.assertEqual(state.enabled_plugins(), [])

    def test_inline_plugin_always_enabled(self):
        config.current()["plugins"]["inline"] = {"scopes": [], "mcpServers": {}, "hooks": {}}
        self.assertEqual([p.name for p in state.enabled_plugins()], ["config"])
        self.assertEqual(state.status(state.enabled_plugins()[0]), "enabled")

    def test_sensitive_value_goes_to_keychain_not_state(self):
        fake = fake_keyring.install(self)
        state.set_config(self.p, "TOKEN", "s3cr3t")
        self.assertEqual(list(fake.values().values()), ["s3cr3t"])
        self.assertEqual(next(iter(fake.values())).split("|")[0], "tacito/plugin/demo/TOKEN")
        state.set_config(self.p, "TOKEN", None)
        self.assertEqual(fake.values(), {})
        self.assertFalse(os.path.exists(self.state) and "s3cr3t" in json.dumps(self.saved()))

    def test_a_secret_with_a_line_break_is_rejected(self):
        fake = fake_keyring.install(self)
        with self.assertRaises(manifest.PluginError) as cm:
            state.set_config(self.p, "TOKEN", "a\nb")
        self.assertEqual(fake.values(), {})
        self.assertNotIn("a\nb", str(cm.exception))

    def test_keychain_failure_error_hides_value(self):
        broken = mock.Mock(**{"set_password.side_effect": OSError("s3cr3t")})
        with mock.patch.object(keychain, "backend", return_value=broken), self.assertRaises(manifest.PluginError) as cm:
            state.set_config(self.p, "TOKEN", "s3cr3t")
        self.assertNotIn("s3cr3t", str(cm.exception))

    def test_a_value_the_keychain_did_not_keep_is_an_error(self):
        fake_keyring.install(self, keep_chars=128)
        with self.assertRaises(manifest.PluginError) as cm:
            state.set_config(self.p, "TOKEN", "t" * 200)
        self.assertIn(f"could not store TOKEN in the {platforms.secret_store_name()}", str(cm.exception))
        self.assertNotIn("t" * 20, str(cm.exception))

    def test_set_config_public_value_and_delete(self):
        state.set_config(self.p, "TEAM", "ENG")
        self.assertEqual(self.saved()["config"]["demo"], {"TEAM": "ENG"})
        state.set_config(self.p, "TEAM", None)
        self.assertEqual(self.saved()["config"]["demo"], {})

    def test_set_config_rejects_undeclared_key(self):
        with self.assertRaises(manifest.PluginError):
            state.set_config(self.p, "NOPE", "x")

    def test_resolve_config_uses_state_default_and_keychain(self):
        state.set_config(self.p, "TEAM", "ENG")
        fake_keyring.install(self).set_password("tacito/plugin/demo/TOKEN", platforms.account(), "kc-value")
        public, secrets = state.resolve_config(self.p)
        self.assertEqual(public, {"TEAM": "ENG", "MODE": "fast"})
        self.assertEqual(secrets, {"TOKEN": "kc-value"})

    def test_secret_name_override_uses_user_prefix(self):
        state.set_config(self.p, "TEAM", "ENG")
        config.current()["plugins"]["secrets"] = {"demo": {"TOKEN": "MY_TOKEN"}}
        with (
            mock.patch.object(keychain, "backend") as backend,
            mock.patch.dict(os.environ, {"MY_TOKEN": "v"}),
        ):
            public, secrets = state.resolve_config(self.p)
        self.assertEqual(secrets, {"TOKEN": "v"})
        backend.assert_not_called()

    def test_describing_the_settings_never_reads_a_secret(self):
        fake = fake_keyring.install(self)
        fake.set_password("tacito/plugin/demo/TOKEN", platforms.account(), "kc-value")
        config.current()["plugins"]["secrets"] = {"other": {"TOKEN": "MY_TOKEN"}}
        with (
            mock.patch.object(keychain, "find", side_effect=AssertionError("read a secret")),
            mock.patch.dict(os.environ, {"MY_TOKEN": "v"}),
        ):
            described = {f["key"]: f["set"] for f in state.describe_config(self.p)}
            other = manifest.load_plugin(write_plugin(self.dir, "other", EXT))
            overridden = {f["key"]: f["set"] for f in state.describe_config(other)}
        self.assertEqual((described["TOKEN"], overridden["TOKEN"]), (True, True))

    def test_missing_required_names_key_not_value(self):
        state.set_config(self.p, "TEAM", None)
        with self.assertRaises(manifest.PluginError) as cm:
            state.resolve_config(self.p)
        self.assertEqual(str(cm.exception), "missing config TEAM for plugin demo")

    def test_missing_sensitive_optional_is_skipped(self):
        state.set_config(self.p, "TEAM", "ENG")
        self.assertEqual(state.resolve_config(self.p)[1], {})

    def test_record_result_and_last_error(self):
        self.assertIsNone(state.last_error("demo"))
        state.record_result("demo", "brief.daily", "x" * 500)
        e = state.last_error("demo")
        self.assertEqual((e["event"], len(e["error"])), ("brief.daily", 300))
        self.assertIn("at", e)
        state.record_result("demo", "brief.daily", None)
        self.assertIsNone(state.last_error("demo"))

    def test_non_object_state_reads_as_empty(self):
        for text in (
            "[]",
            '"x"',
            '{"enabled": [], "config": {"demo": 3}, "last_error": {"demo": "x"}}',
            '{"enabled": {"demo": "yes"}}',
        ):
            with self.subTest(text):
                with open(self.state, "w") as f:
                    f.write(text)
                self.assertEqual(state.status(self.p), "disabled")
                self.assertIsNone(state.last_error("demo"))
                state.set_config(self.p, "TEAM", "ENG")
                self.assertEqual(state.resolve_config(self.p)[0]["TEAM"], "ENG")
                os.remove(self.state)

    def test_invalid_inline_does_not_raise(self):
        for inline in ({"hooks": []}, {"hooks": {"x.y": []}}, {"mcpServers": []}, ["bad"]):
            with self.subTest(inline=inline):
                config.current()["plugins"]["inline"] = inline
                self.assertEqual(state.enabled_plugins(), [])
                self.assertIn("plugins.inline", state.last_error("config")["error"])

    def test_delete_ignores_only_item_not_found(self):
        fake_keyring.install(self)
        state.set_config(self.p, "TOKEN", None)
        broken = mock.Mock(**{"delete_password.side_effect": OSError("locked")})
        with mock.patch.object(keychain, "backend", return_value=broken), self.assertRaises(manifest.PluginError) as cm:
            state.set_config(self.p, "TOKEN", None)
        self.assertIn("TOKEN", str(cm.exception))

    def test_described_values_are_always_text(self):
        ext = {
            "api": 1,
            "userConfig": {
                "LIMIT": {"type": "number", "title": "Limit", "default": 5},
                "RATIO": {"type": "number", "title": "Ratio", "default": 0.5},
                "DRY": {"type": "boolean", "title": "Dry run", "default": True},
                "MODE": {"type": "string", "title": "Mode", "default": "fast"},
                "NONE": {"type": "string", "title": "None"},
                "TOKEN": {"type": "string", "title": "Token", "sensitive": True},
            },
        }
        p = manifest.load_plugin(write_plugin(self.dir, "typed", ext))
        values = {f["key"]: f["value"] for f in state.describe_config(p)}
        self.assertEqual(
            values, {"LIMIT": "5", "RATIO": "0.5", "DRY": "true", "MODE": "fast", "NONE": None, "TOKEN": None}
        )
        with open(self.state, "w") as f:
            json.dump({"config": {"typed": {"LIMIT": 7, "DRY": False, "MODE": ["a"]}}}, f)
        values = {f["key"]: f["value"] for f in state.describe_config(p)}
        self.assertEqual((values["LIMIT"], values["DRY"], values["MODE"]), ("7", "false", '["a"]'))

    def test_a_hung_secret_store_fails_without_the_value(self):
        never = threading.Event()
        self.addCleanup(never.set)
        wait = {f"{name}_password.side_effect": lambda *args: never.wait() for name in ("get", "set", "delete")}
        state.set_config(self.p, "TEAM", "ENG")
        with (
            mock.patch.object(keychain, "backend", return_value=mock.Mock(**wait)),
            mock.patch.object(keychain, "STORE_TIMEOUT_S", 0.05),
        ):
            with self.assertRaises(manifest.PluginError) as cm:
                state.set_config(self.p, "TOKEN", "s3cr3t")
            with self.assertRaises(manifest.PluginError):
                state.set_config(self.p, "TOKEN", None)
            self.assertEqual(state.resolve_config(self.p)[1], {})
        self.assertIn("did not answer", str(cm.exception))
        self.assertNotIn("s3cr3t", str(cm.exception))

    def typed_plugin(self):
        ext = {
            "api": 1,
            "userConfig": {
                "LIMIT": {"type": "number", "title": "Limit", "default": 5},
                "DRY": {"type": "boolean", "title": "Dry run", "default": True},
                "MODE": {"type": "string", "title": "Mode"},
            },
        }
        return manifest.load_plugin(write_plugin(self.dir, "typed", ext))

    def test_values_are_stored_with_their_declared_type(self):
        p = self.typed_plugin()
        state.set_config(p, "LIMIT", "7")
        state.set_config(p, "DRY", "false")
        state.set_config(p, "MODE", "5")
        self.assertEqual(self.saved()["config"]["typed"], {"LIMIT": 7, "DRY": False, "MODE": "5"})
        state.set_config(p, "LIMIT", "2.5")
        self.assertEqual(state.resolve_config(p)[0], {"LIMIT": 2.5, "DRY": False, "MODE": "5"})

    def test_a_value_that_does_not_fit_its_type_is_rejected(self):
        p = self.typed_plugin()
        for key, value in (("LIMIT", "five"), ("LIMIT", "nan"), ("DRY", "yes")):
            with self.subTest(key=key, value=value), self.assertRaises(manifest.PluginError) as cm:
                state.set_config(p, key, value)
            self.assertEqual(str(cm.exception), f"{key} must be a {'number' if key == 'LIMIT' else 'boolean'}")

    def test_a_stored_value_written_as_text_reaches_the_plugin_with_its_type(self):
        p = self.typed_plugin()
        with open(self.state, "w") as f:
            json.dump({"config": {"typed": {"LIMIT": "5", "DRY": "true", "MODE": "x"}}}, f)
        self.assertEqual(state.resolve_config(p)[0], {"LIMIT": 5, "DRY": True, "MODE": "x"})

    def test_a_stored_value_of_the_wrong_type_is_a_clear_error(self):
        p = self.typed_plugin()
        with open(self.state, "w") as f:
            json.dump({"config": {"typed": {"LIMIT": "many"}}}, f)
        with self.assertRaises(manifest.PluginError) as cm:
            state.resolve_config(p)
        self.assertEqual(str(cm.exception), "LIMIT must be a number")

    def test_corrupt_state_file_reads_as_empty(self):
        with open(self.state, "w") as f:
            f.write("{broken")
        self.assertEqual(state.status(self.p), "disabled")


if __name__ == "__main__":
    unittest.main()
