import contextlib
import io
import json
import os
import unittest
from unittest import mock

import fake_keyring
import support

from tacito import cli, cli_settings, config, engines, keychain, llm, llm_http, llm_keys, platforms

CLAUDE = "/opt/tools/claude"
SECRET_VALUE = "fake-value"


def run_settings(*args, stdin=""):
    out = io.StringIO()
    with contextlib.redirect_stdout(out), mock.patch("sys.stdin", io.StringIO(stdin)):
        code = cli_settings.main(list(args))
    lines = out.getvalue().splitlines()
    return code, json.loads(lines[-1]), out.getvalue()


class SettingsCase(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        self.path = support.TMP_CONFIG
        self.addCleanup(self.remove_files)
        self.addCleanup(config.reset)
        self.remove_files()
        config.reset()
        env = mock.patch.dict(os.environ)
        env.start()
        self.addCleanup(env.stop)
        for name in ("ANTHROPIC_API_KEY", "OPENAI_API_KEY", "LOCAL_KEY"):
            os.environ.pop(name, None)
        self.keychain = fake_keyring.install(self)
        claude = mock.patch.object(llm, "claude_bin", return_value=CLAUDE)
        claude.start()
        self.addCleanup(claude.stop)

    def remove_files(self):
        for suffix in ("", ".bak", ".lock"):
            with contextlib.suppress(FileNotFoundError):
                os.remove(self.path + suffix)

    def write_config(self, doc):
        with open(self.path, "w", encoding="utf-8") as f:
            json.dump(doc, f)

    def read_config(self):
        with open(self.path, encoding="utf-8") as f:
            return json.load(f)


class Getting(SettingsCase):
    def test_defaults_without_a_config_file(self):
        code, out, _ = run_settings("get")
        self.assertEqual(code, 0)
        s = out["settings"]
        self.assertEqual(
            (s["me"], s["language"], s["engine"], s["voices_enabled"], s["email_style"], s["my_email"]),
            ("Me", "en", "whisper_cpp", True, None, None),
        )
        self.assertEqual(s["engines"], [e.value for e in engines.available()])
        self.assertEqual(s["llm"]["providers"], ["claude-code", "anthropic", "openai-compatible"])
        self.assertEqual(set(s["llm"]["models"]), {"default", "summary", "after", "email", "live", "brief"})
        self.assertEqual(s["llm"]["effective"]["summary"], "haiku")
        self.assertEqual(s["llm"]["anthropic"], {"base_url": "https://api.anthropic.com", "key_set": False})
        self.assertEqual(
            s["llm"]["openai_compatible"],
            {"base_url": "http://localhost:11434/v1", "key_set": False, "key_required": False},
        )
        self.assertEqual(s["llm"]["claude_code"], {"found": True, "path": CLAUDE})
        self.assertFalse(os.path.exists(self.path))

    def test_keys_come_from_the_environment_or_the_keychain_without_their_value(self):
        self.write_config({"llm": {"openai_compatible": {"api_key_secret": "LOCAL_KEY"}}})
        os.environ["ANTHROPIC_API_KEY"] = SECRET_VALUE
        run_settings("secret", "openai-compatible", stdin=SECRET_VALUE + "\n")
        code, out, raw = run_settings("get")
        self.assertEqual(code, 0)
        self.assertTrue(out["settings"]["llm"]["anthropic"]["key_set"])
        self.assertEqual(
            out["settings"]["llm"]["openai_compatible"],
            {"base_url": "http://localhost:11434/v1", "key_set": True, "key_required": True},
        )
        self.assertNotIn(SECRET_VALUE, raw)

    def test_showing_the_settings_never_reads_a_key(self):
        run_settings("secret", "anthropic", stdin=SECRET_VALUE + "\n")
        with mock.patch.object(keychain, "find", side_effect=AssertionError("read a secret")):
            code, out, _ = run_settings("get")
        self.assertEqual((code, out["settings"]["llm"]["anthropic"]["key_set"]), (0, True))

    def test_effective_model_is_null_when_it_cannot_be_resolved(self):
        self.write_config({"llm": {"provider": "openai-compatible", "models": {"live": "llama3.1:8b"}}})
        effective = run_settings("get")[1]["settings"]["llm"]["effective"]
        self.assertEqual((effective["summary"], effective["live"]), (None, "llama3.1:8b"))

    def test_a_list_of_style_guides_is_shown_one_per_line(self):
        self.write_config({"email": {"style": ["~/a", "~/b"]}})
        self.assertEqual(run_settings("get")[1]["settings"]["email_style"], "~/a\n~/b")

    def test_claude_code_not_found(self):
        with mock.patch.object(llm, "claude_bin", return_value=None):
            self.assertEqual(run_settings("get")[1]["settings"]["llm"]["claude_code"], {"found": False, "path": None})

    def test_the_main_cli_dispatches_settings(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(cli.main(["settings", "get"]), 0)
        self.assertTrue(json.loads(out.getvalue())["ok"])


class Setting(SettingsCase):
    VALID = {
        "me": ('"Sam Taylor"', "Sam Taylor"),
        "language": ('"es"', "es"),
        "engine": ('"elevenlabs"', "elevenlabs"),
        "use_calendar": ("false", False),
        "voices.enabled": ("false", False),
        "summary.enabled": ("false", False),
        "summary.structured": ("false", False),
        "email.style": ('"~/style"', "~/style"),
        "email.my_email": ('"sam@acme.example"', "sam@acme.example"),
        "llm.provider": ('"anthropic"', "anthropic"),
        "llm.models.default": ('"claude-haiku-5-5"', "claude-haiku-5-5"),
        "llm.models.brief": ("null", None),
        "llm.anthropic.base_url": ('"https://llm.acme.example"', "https://llm.acme.example"),
        "llm.openai_compatible.base_url": ('"http://127.0.0.1:8080/v1"', "http://127.0.0.1:8080/v1"),
    }

    def test_every_key_writes_only_that_nested_key(self):
        for key, (raw, value) in self.VALID.items():
            with self.subTest(key=key):
                self.write_config({"meetings_dir": "~/Meetings", "llm": {"max_tokens": 1000}})
                code, out, _ = run_settings("set", key, raw)
                self.assertEqual(code, 0, out)
                doc = self.read_config()
                node = doc
                for part in key.split("."):
                    node = node[part]
                self.assertEqual(node, value)
                self.assertEqual((doc["meetings_dir"], doc["llm"]["max_tokens"]), ("~/Meetings", 1000))
                self.assertTrue(os.path.exists(self.path + ".bak"))

    def test_output_is_the_fresh_settings(self):
        code, out, _ = run_settings("set", "me", '"  Sam Taylor "')
        self.assertEqual((code, out["settings"]["me"]), (0, "Sam Taylor"))
        self.assertEqual(self.read_config(), {"me": "Sam Taylor"})

    def with_models(self, provider, url="http://localhost:11434/v1"):
        models = {"default": "some-model", "live": "small-model", "brief": None}
        self.write_config({"llm": {"provider": provider, "models": models, "openai_compatible": {"base_url": url}}})
        config.reset()
        return models

    def test_another_provider_forgets_the_models_of_the_previous_one(self):
        for provider in ("anthropic", "openai-compatible"):
            with self.subTest(provider=provider):
                self.with_models("claude-code")
                code, out, _ = run_settings("set", "llm.provider", json.dumps(provider))
                self.assertEqual(code, 0)
                self.assertEqual(set(out["settings"]["llm"]["models"].values()), {None})
                self.assertEqual(self.read_config()["llm"]["provider"], provider)

    def test_another_server_forgets_the_models_of_the_previous_one(self):
        self.with_models("openai-compatible", "https://api.openai.com/v1")
        out = run_settings("set", "llm.openai_compatible.base_url", '"http://localhost:11434/v1"')[1]
        self.assertEqual(set(out["settings"]["llm"]["models"].values()), {None})

    def test_the_models_stay_when_the_provider_and_the_server_are_the_same(self):
        cases = [
            ("openai-compatible", "llm.provider", "openai-compatible"),
            ("openai-compatible", "llm.openai_compatible.base_url", "http://localhost:11434/v2"),
            ("claude-code", "llm.openai_compatible.base_url", "https://api.openai.com/v1"),
            ("anthropic", "llm.anthropic.base_url", "https://llm.acme.example"),
        ]
        for provider, key, value in cases:
            with self.subTest(provider=provider, key=key):
                models = self.with_models(provider)
                self.assertEqual(run_settings("set", key, json.dumps(value))[0], 0)
                self.assertEqual(self.read_config()["llm"]["models"], models)

    def test_nothing_changes_nothing_is_written(self):
        self.write_config({"language": "es"})
        before = os.stat(self.path).st_mtime_ns
        self.assertEqual(run_settings("set", "language", '"es"')[0], 0)
        self.assertEqual(os.stat(self.path).st_mtime_ns, before)
        self.assertFalse(os.path.exists(self.path + ".bak"))

    def test_an_old_config_is_written_with_the_new_names(self):
        self.write_config({"idioma": "es", "yo": "Ana"})
        self.assertEqual(run_settings("set", "language", '"en"')[0], 0)
        self.assertEqual(self.read_config(), {"language": "en", "me": "Ana"})

    def test_a_config_with_old_and_new_names_in_conflict_is_left_alone(self):
        self.write_config({"idioma": "es", "language": "en"})
        code, out, _ = run_settings("set", "me", '"Ana"')
        self.assertEqual(code, 1)
        self.assertIn("old and a new name", out["error"])
        self.assertEqual(self.read_config(), {"idioma": "es", "language": "en"})

    def test_invalid_values_are_usage_errors(self):
        cases = [
            ("me", '""'),
            ("me", json.dumps("x" * 81)),
            ("me", '"two\\nlines"'),
            ("language", '"fr"'),
            ("engine", '"whisper"'),
            ("voices.enabled", '"yes"'),
            ("email.style", json.dumps("x" * 2001)),
            ("email.my_email", '"not an email"'),
            ("llm.provider", '"gemini"'),
            ("llm.models.summary", '"two words"'),
            ("llm.models.summary", '""'),
            ("llm.anthropic.base_url", '"ftp://acme.example"'),
            ("llm.anthropic.base_url", '"https://"'),
            ("llm.openai_compatible.base_url", "null"),
            ("meetings_dir", '"/tmp"'),
            ("me", "not json"),
        ]
        for key, raw in cases:
            with self.subTest(key=key, raw=raw):
                code, out, _ = run_settings("set", key, raw)
                self.assertEqual(code, 2)
                self.assertFalse(out["ok"])
        self.assertFalse(os.path.exists(self.path))

    def test_wrong_usage(self):
        for args in ([], ["set", "me"], ["get", "x"], ["secret"], ["secret", "gemini"], ["test-llm", "x"], ["nope"]):
            with self.subTest(args=args):
                self.assertEqual(run_settings(*args)[0], 2)


class Secrets(SettingsCase):
    def test_anthropic_key_goes_to_the_keychain_and_never_to_stdout(self):
        code, out, raw = run_settings("secret", "anthropic", stdin=SECRET_VALUE + "\n")
        self.assertEqual(code, 0)
        self.assertTrue(out["settings"]["llm"]["anthropic"]["key_set"])
        self.assertNotIn(SECRET_VALUE, raw)
        user = platforms.account()
        self.assertEqual(self.keychain.values(), {f"tacito/ANTHROPIC_API_KEY|{user}": SECRET_VALUE})
        self.assertFalse(os.path.exists(self.path))

    def test_openai_compatible_without_a_secret_name_gets_one(self):
        code, out, _ = run_settings("secret", "openai-compatible", stdin=SECRET_VALUE + "\n")
        self.assertEqual(code, 0)
        name = "SERVER_LOCALHOST_11434_API_KEY"
        self.assertEqual(self.read_config(), {"llm": {"openai_compatible": {"api_key_secret": name}}})
        compatible = out["settings"]["llm"]["openai_compatible"]
        self.assertEqual((compatible["key_set"], compatible["key_required"]), (True, True))

    def test_unset_deletes_the_key_and_leaves_the_config(self):
        run_settings("secret", "anthropic", stdin=SECRET_VALUE + "\n")
        code, out, _ = run_settings("secret", "anthropic", "--unset")
        self.assertEqual(code, 0)
        self.assertFalse(out["settings"]["llm"]["anthropic"]["key_set"])
        self.assertEqual(self.keychain.values(), {})
        self.assertEqual(run_settings("secret", "openai-compatible", "--unset")[0], 0)
        self.assertFalse(os.path.exists(self.path))

    def use_server(self, url):
        code, out, _ = run_settings("set", "llm.openai_compatible.base_url", json.dumps(url))
        self.assertEqual(code, 0)
        return out["settings"]["llm"]["openai_compatible"]

    def test_a_key_stays_with_its_server_and_comes_back_with_it(self):
        self.use_server("https://api.openai.com/v1")
        run_settings("secret", "openai-compatible", stdin=SECRET_VALUE + "\n")
        self.assertEqual(self.read_config()["llm"]["openai_compatible"]["api_key_secret"], "OPENAI_API_KEY")
        other = self.use_server("https://openrouter.ai/api/v1")
        self.assertEqual((other["key_set"], other["key_required"]), (False, False))
        self.assertEqual(
            llm_http.openai_headers(llm_http.settings()["openai_compatible"]["api_key_secret"], required=True), {}
        )
        run_settings("secret", "openai-compatible", stdin="other-value\n")
        back = self.use_server("https://api.openai.com/v1")
        self.assertTrue(back["key_set"])
        secret = self.read_config()["llm"]["openai_compatible"]["api_key_secret"]
        self.assertEqual(llm_http.openai_headers(secret, required=True), {"Authorization": f"Bearer {SECRET_VALUE}"})

    def test_another_path_on_the_same_server_keeps_a_custom_secret_name(self):
        self.write_config({"llm": {"openai_compatible": {"api_key_secret": "LOCAL_KEY"}}})
        self.use_server("http://localhost:11434/v2")
        self.assertEqual(self.read_config()["llm"]["openai_compatible"]["api_key_secret"], "LOCAL_KEY")

    def test_removing_the_key_of_a_server_makes_it_optional_again(self):
        run_settings("secret", "openai-compatible", stdin=SECRET_VALUE + "\n")
        out = run_settings("secret", "openai-compatible", "--unset")[1]
        compatible = out["settings"]["llm"]["openai_compatible"]
        self.assertEqual((compatible["key_set"], compatible["key_required"]), (False, False))
        self.assertEqual(self.keychain.values(), {})

    def test_secret_names_do_not_collide_between_hosts(self):
        names = {
            llm_keys.secret_name(u)
            for u in ("https://a.b-c.example", "https://a-b.c.example", "https://api.openai.com")
        }
        self.assertEqual(len(names), 3)

    def test_an_empty_line_is_a_usage_error(self):
        self.assertEqual(run_settings("secret", "anthropic", stdin="\n")[0], 2)
        self.assertEqual(self.keychain.values(), {})

    def test_a_keychain_failure_never_shows_the_value(self):
        fake_keyring.install(self, keep_chars=3)
        code, out, raw = run_settings("secret", "anthropic", stdin=SECRET_VALUE + "\n")
        self.assertEqual(code, 1)
        self.assertFalse(out["ok"])
        self.assertNotIn(SECRET_VALUE, raw)


class TestingTheModel(SettingsCase):
    def test_a_working_model(self):
        with mock.patch.object(llm, "complete", return_value="OK") as complete:
            code, out, _ = run_settings("test-llm")
        self.assertEqual(code, 0)
        self.assertEqual((out["working"], out["detail"]), (True, "haiku: OK"))
        self.assertIsInstance(out["seconds"], float)
        self.assertEqual(complete.call_args.args[0], "summary")
        self.assertEqual(complete.call_args.kwargs, {"timeout": 60.0})

    def test_a_failing_model_still_answers(self):
        with mock.patch.object(llm, "complete", side_effect=llm.LLMError("anthropic: missing api key")):
            code, out, _ = run_settings("test-llm")
        self.assertEqual(code, 0)
        self.assertEqual((out["ok"], out["working"], out["detail"]), (True, False, "anthropic: missing api key"))


if __name__ == "__main__":
    unittest.main()
