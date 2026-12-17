import contextlib
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from unittest import mock

import support

from tacito import cli, config, config_migration, platforms, voices


def write(folder: str, name: str, doc) -> None:
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, name), "w", encoding="utf-8") as f:
        json.dump(doc, f, ensure_ascii=False)


def read(folder: str, name: str):
    with open(os.path.join(folder, name), encoding="utf-8") as f:
        return json.load(f)


def _entry_fingerprint(path: str, folder: str) -> bytes:
    info = os.stat(path)
    head = f"{os.path.relpath(path, folder)}|{info.st_mode}|{info.st_mtime_ns}|{info.st_size}".encode()
    if not os.path.isfile(path):
        return head
    with open(path, "rb") as f:
        return head + f.read()


def tree_hash(folder: str) -> str:
    digest = hashlib.sha256()
    for base, dirs, files in sorted(os.walk(folder)):
        for name in sorted(dirs + files):
            digest.update(_entry_fingerprint(os.path.join(base, name), folder))
    return digest.hexdigest()


def load_from(doc: dict) -> dict:
    with tempfile.TemporaryDirectory() as d:
        write(d, "config.json", doc)
        return config.load(os.path.join(d, "config.json"))


class DefaultsTests(support.IsolatedCase):
    FORBIDDEN = ("/users/", "~/code/", "whatsapp")

    def test_defaults_carry_no_personal_data(self):
        text = json.dumps(config.DEFAULTS, ensure_ascii=False).lower()
        for needle in self.FORBIDDEN:
            self.assertNotIn(needle, text, needle)

    def test_example_config_carries_no_personal_data(self):
        with open(
            os.path.join(os.path.dirname(config.__file__), "..", "..", "config.example.json"), encoding="utf-8"
        ) as f:
            text = f.read().lower()
        for needle in self.FORBIDDEN:
            self.assertNotIn(needle, text, needle)

    def test_neutral_values(self):
        self.assertEqual(config.DEFAULTS["me"], "Me")
        self.assertEqual(config.DEFAULTS["secrets"]["keychain_service_prefix"], "tacito/")
        self.assertEqual(config.DEFAULTS["live"]["names"], [])
        self.assertEqual(config.DEFAULTS["glossary"], [])
        self.assertEqual(config.DEFAULTS["internal_domains"], [])
        self.assertIsNone(config.DEFAULTS["email"]["style"])
        self.assertEqual(config.DEFAULTS["heavy"]["locks"], f"{platforms.cache_dir()}/locks")

    def test_new_defaults(self):
        d = config.DEFAULTS
        self.assertEqual(
            (d["meetings_dir"], d["me"], d["others"], d["room"], d["language"]),
            ("~/Documents/Tacito", "Me", "Others", "Room", "en"),
        )
        self.assertEqual(d["voices"]["library"], f"{platforms.config_dir()}/voices.json")

    def test_defaults_use_no_legacy_key(self):
        from tacito import legacy

        self.assertEqual(legacy.upgrade("config", config.DEFAULTS), config.DEFAULTS)

    def test_example_config_uses_no_legacy_key_and_only_known_ones(self):
        from tacito import legacy

        with open(
            os.path.join(os.path.dirname(config.__file__), "..", "..", "config.example.json"), encoding="utf-8"
        ) as f:
            example = json.load(f)
        self.assertEqual(legacy.upgrade("config", example), example)
        self.assertEqual(example["python"], "__PYTHON__")
        for section in ("live", "voices", "summary", "email", "audio"):
            self.assertLessEqual(set(example[section]), set(config.DEFAULTS[section]), section)


class MergeTests(support.IsolatedCase):
    def test_nested_dicts_merge_and_scalars_replace(self):
        result = config.merged({"a": {"x": 1, "y": 2}, "b": 1}, {"a": {"y": 3}, "b": [1]})
        self.assertEqual(result, {"a": {"x": 1, "y": 3}, "b": [1]})

    def test_result_never_aliases_the_base(self):
        base = {"a": {"x": [1]}}
        result = config.merged(base, {})
        result["a"]["x"].append(2)
        self.assertEqual(base, {"a": {"x": [1]}})

    def test_use_config_replaces_defaults_for_one_test(self):
        support.use_config(self, {"me": "Zed", "meetings_dir": "/tmp/tacito-meetings"})
        self.assertEqual(config.current()["me"], "Zed")
        self.assertEqual(config.meetings_dir(), "/tmp/tacito-meetings")
        self.assertEqual(config.index_path(), os.path.join("/tmp/tacito-meetings", "index.sqlite"))


class ConfigPathTests(support.IsolatedCase):
    def test_config_path_from_env(self):
        with tempfile.TemporaryDirectory() as d:
            cfg = os.path.join(d, "config.json")
            with open(cfg, "w", encoding="utf-8") as f:
                json.dump({"me": "Zed"}, f)
            code = "from tacito import config; print(config.current()['me'], config.current()['plugins']['dir'])"
            env = dict(os.environ, TACITO_CONFIG=cfg)
            out = subprocess.run([sys.executable, "-I", "-c", code], env=env, capture_output=True, text=True)
            self.assertEqual(out.stdout.strip(), f"Zed {platforms.config_dir()}/plugins", out.stderr)

    def test_missing_config_falls_back_to_defaults(self):
        self.assertFalse(os.path.exists(config.config_path()))
        self.assertEqual(config.load(), config.DEFAULTS)

    def test_default_path_is_the_tacito_folder(self):
        code = "from tacito import config; print(config.config_path())"
        env = {k: v for k, v in os.environ.items() if k != "TACITO_CONFIG"}
        out = subprocess.run([sys.executable, "-I", "-c", code], env=env, capture_output=True, text=True)
        expected = os.path.expanduser(f"{platforms.config_dir()}/config.json")
        self.assertEqual(os.path.normpath(out.stdout.strip()), os.path.normpath(expected), out.stderr)

    def test_legacy_config_file_is_understood(self):
        cfg = load_from({"carpeta": "/x", "yo": "Sam", "voces": {"umbral": 0.7}, "vivo": {"tope_s": 90}})
        self.assertEqual(
            (cfg["meetings_dir"], cfg["me"], cfg["voices"]["threshold"], cfg["live"]["budget_s"]),
            ("/x", "Sam", 0.7, 90),
        )

    def test_a_config_named_by_tacito_config_gets_no_legacy_default(self):
        cfg = load_from({"motor": "parakeet"})
        self.assertEqual(
            (cfg["engine"], cfg["meetings_dir"], cfg["language"]), ("parakeet", "~/Documents/Tacito", "en")
        )

    def test_a_config_that_is_not_an_object_is_an_error(self):
        with self.assertRaisesRegex(config.ConfigError, ": not a JSON object$"):
            load_from([1, 2])


class InvalidConfigTests(support.IsolatedCase):
    def write(self, raw: str) -> str:
        d = tempfile.mkdtemp(prefix="tacito-bad-config-")
        self.addCleanup(shutil.rmtree, d, ignore_errors=True)
        path = os.path.join(d, "config.json")
        with open(path, "w", encoding="utf-8") as f:
            f.write(raw)
        return path

    def test_a_trailing_comma_fails_instead_of_falling_back_to_another_provider(self):
        path = self.write('{"llm": {"provider": "openai-compatible"},}')
        with self.assertRaises(config.ConfigError) as caught:
            config.load(path)
        self.assertEqual(
            str(caught.exception),
            f"{path}: not valid JSON (line 1, column 42: Illegal trailing comma before end of object)",
        )

    def test_a_section_of_the_wrong_type_names_the_key(self):
        with self.assertRaisesRegex(config.ConfigError, "^llm must be an object, not text$"):
            config.load(self.write('{"llm": "x"}'))

    def test_a_nested_value_of_the_wrong_type_names_its_path(self):
        with self.assertRaisesRegex(config.ConfigError, "^live.chunk_s must be a number, not text$"):
            config.load(self.write('{"live": {"chunk_s": "120"}}'))

    def test_the_error_never_quotes_the_value(self):
        with self.assertRaises(config.ConfigError) as caught:
            config.load(self.write('{"me": ["secret-looking value"]}'))
        self.assertNotIn("secret-looking", str(caught.exception))

    def test_keys_whose_default_is_null_are_checked_by_their_declared_type(self):
        for raw, message in (
            ('{"email": {"style": 5}}', "email.style must be text or a list or null, not a number"),
            ('{"email": {"my_email": ["a"]}}', "email.my_email must be text or null, not a list"),
            ('{"live": {"engine": true}}', "live.engine must be text or null, not a boolean"),
            ('{"plugins": {"inline": "x"}}', "plugins.inline must be an object or null, not text"),
            ('{"llm": {"models": {"summary": 3}}}', "llm.models.summary must be text or null, not a number"),
            (
                '{"plugins": {"secrets": {"linear": {"KEY": 1}}}}',
                "plugins.secrets.linear.KEY must be text, not a number",
            ),
            ('{"corrections": {"x": null}}', "corrections.x must be text, not null"),
            ('{"me": null}', "me must be text, not null"),
        ):
            with self.subTest(raw=raw), self.assertRaises(config.ConfigError) as caught:
                config.load(self.write(raw))
            self.assertEqual(str(caught.exception), message)

    def test_declared_null_and_list_values_are_accepted(self):
        raw = json.dumps(
            {"email": {"style": ["a.md"], "my_email": None}, "plugins": {"inline": None}, "llm": {"models": {"x": "m"}}}
        )
        self.assertEqual(config.load(self.write(raw))["email"]["style"], ["a.md"])

    def test_the_example_config_with_the_app_keys_is_accepted(self):
        example = os.path.join(os.path.dirname(support.SAMPLES_DIR.parent), "config.example.json")
        with open(example, encoding="utf-8") as f:
            raw = f.read().replace("__PYTHON__", "/usr/bin/python3")
        cfg = config.load(self.write(raw))
        self.assertEqual((cfg["prompt"], cfg["system_audio"], cfg["detect_after_s"]), ("auto", "app", 5))

    def test_numbers_booleans_and_unknown_keys_are_accepted(self):
        cfg = config.load(self.write('{"voices": {"threshold": 1, "enabled": false}, "python": "/x", "x": {"y": 1}}'))
        self.assertEqual((cfg["voices"]["threshold"], cfg["voices"]["enabled"], cfg["x"]), (1, False, {"y": 1}))

    def test_a_command_fails_early_with_one_json_line(self):
        path = self.write("{")
        out, err = io.StringIO(), io.StringIO()
        with (
            mock.patch.dict(os.environ, {"TACITO_CONFIG": path}),
            contextlib.redirect_stdout(out),
            contextlib.redirect_stderr(err),
        ):
            config.reset()
            self.addCleanup(config.reset)
            code = cli.main(["pending", "--json"])
        self.assertEqual(code, 2)
        self.assertEqual(json.loads(out.getvalue())["ok"], False)
        self.assertIn(f"{path}: not valid JSON", json.loads(out.getvalue())["error"])
        self.assertIn(f"{path}: not valid JSON", err.getvalue())


class HomeCase(support.IsolatedCase):
    def setUp(self):
        self.home = os.path.realpath(tempfile.mkdtemp(prefix="tacito-home-"))
        self.addCleanup(shutil.rmtree, self.home, ignore_errors=True)
        self.old = os.path.join(self.home, ".config", "reuniones")
        self.new = os.path.normpath(platforms.config_dir().replace("~", self.home))

    def run_python(self, code: str, *args: str) -> subprocess.CompletedProcess:
        env = {k: v for k, v in os.environ.items() if k != "TACITO_CONFIG"}
        env["HOME"] = env["USERPROFILE"] = self.home
        return subprocess.run([sys.executable, "-I", "-c", code, *args], env=env, capture_output=True, text=True)


class MigrationTests(HomeCase):
    def setUp(self):
        super().setUp()
        old, new = self.old, self.new
        self.migrate = lambda: config_migration.migrate_config_dir(old, new)

    def test_migration_pins_changed_defaults(self):
        write(self.old, "config.json", {"motor": "whisper_cpp"})
        self.assertTrue(config_migration.migrate_config_dir(self.old, self.new))
        c = read(self.new, "config.json")
        self.assertEqual(
            (c["meetings_dir"], c["language"], c["me"], c["others"], c["room"]),
            ("~/Recordings/meetings", "es", "Yo", "Otros", "Sala"),
        )
        self.assertEqual(c["ignored_calendars"], ["cumpleaños", "birthdays", "festivos", "holidays"])
        self.assertEqual(c["engine"], "whisper_cpp")

    def test_migration_keeps_explicit_values_and_unknown_keys(self):
        write(self.old, "config.json", {"carpeta": "/mine", "idioma": "en", "mi_clave": 1})
        config_migration.migrate_config_dir(self.old, self.new)
        c = read(self.new, "config.json")
        self.assertEqual((c["meetings_dir"], c["language"], c["mi_clave"]), ("/mine", "en", 1))

    def test_migrated_config_behaves_like_the_legacy_one_did(self):
        legacy_doc = {
            "yo": "Sam",
            "glosario": ["Acme"],
            "correcciones": {"\\bacme\\b": "Acme"},
            "python": "/venv/python",
            "voces": {"umbral": 0.7},
            "vivo": {"nombres": ["Sam"]},
            "secretos": {"prefijo_keychain": "legacy/"},
            "pesados": {"locks": "/locks"},
            "plugins": {"secrets": {"linear": {"LINEAR_API_KEY": "LINEAR_API_KEY"}}},
            "calendariosIgnorados": ["festivos"],
            "aviso": "ambos",
        }
        write(self.old, "config.json", legacy_doc)
        self.assertTrue(self.migrate())
        c = read(self.new, "config.json")
        self.assertEqual(
            c,
            {
                "me": "Sam",
                "glossary": ["Acme"],
                "corrections": {"\\bacme\\b": "Acme"},
                "python": "/venv/python",
                "voices": {"threshold": 0.7},
                "live": {"names": ["Sam"]},
                "secrets": {"keychain_service_prefix": "legacy/"},
                "heavy": {"locks": "/locks"},
                "plugins": {"secrets": {"linear": {"LINEAR_API_KEY": "LINEAR_API_KEY"}}},
                "ignored_calendars": ["festivos"],
                "prompt": "both",
                "meetings_dir": "~/Recordings/meetings",
                "others": "Otros",
                "room": "Sala",
                "language": "es",
            },
        )

    def test_migration_copies_and_upgrades_the_voice_library(self):
        write(
            self.old,
            "voces.json",
            {
                "version": 1,
                "personas": {"Bob Chen": [{"huella": [0.1], "reunion": "m", "voz": "Persona 1", "segundos": 20}]},
            },
        )
        write(self.old, "config.json", {})
        config_migration.migrate_config_dir(self.old, self.new)
        self.assertEqual(read(self.new, "voices.json")["people"]["Bob Chen"][0]["voice"], "Persona 1")
        self.assertEqual(read(self.new, "voices.json")["people"]["Bob Chen"][0]["embedding"], [0.1])

    def test_an_explicit_library_path_is_respected_and_not_copied(self):
        write(self.old, "voces.json", {"version": 1, "personas": {}})
        write(self.old, "config.json", {"voces": {"biblioteca": "/elsewhere/voces.json"}})
        self.assertTrue(self.migrate())
        self.assertEqual(read(self.new, "config.json")["voices"]["library"], "/elsewhere/voces.json")
        self.assertFalse(os.path.exists(os.path.join(self.new, "voices.json")))

    def test_an_existing_new_library_is_not_overwritten(self):
        write(self.old, "voces.json", {"version": 1, "personas": {"Bob Chen": []}})
        write(self.old, "config.json", {})
        write(self.new, "voices.json", {"version": 1, "people": {"Alice Martin": []}})
        self.assertTrue(self.migrate())
        self.assertEqual(read(self.new, "voices.json"), {"version": 1, "people": {"Alice Martin": []}})

    def test_migration_never_touches_the_old_dir_and_runs_once(self):
        write(self.old, "config.json", {"yo": "Sam"})
        write(self.old, "voces.json", {"version": 1, "personas": {}})
        write(self.old, "agenda-hoy.json", {"fecha": "2026-12-02", "eventos": []})
        before = tree_hash(self.old)
        self.assertTrue(config_migration.migrate_config_dir(self.old, self.new))
        self.assertEqual(tree_hash(self.old), before)
        write(self.new, "config.json", {"me": "Edited"})
        self.assertFalse(config_migration.migrate_config_dir(self.old, self.new))
        self.assertEqual(read(self.new, "config.json"), {"me": "Edited"})
        self.assertEqual(tree_hash(self.old), before)

    def test_migration_keeps_existing_files_in_the_new_dir(self):
        write(self.new, "plugins-state.json", {"x": 1})
        with open(os.path.join(self.new, "privacy-gate.sh"), "w", encoding="utf-8") as f:
            f.write("#!/bin/sh\n")
        write(self.old, "config.json", {})
        before = {name: tree_hash(os.path.join(self.new, name)) for name in ("plugins-state.json", "privacy-gate.sh")}
        self.assertTrue(self.migrate())
        self.assertEqual(read(self.new, "plugins-state.json"), {"x": 1})
        self.assertEqual({name: tree_hash(os.path.join(self.new, name)) for name in before}, before)
        self.assertEqual(sorted(os.listdir(self.new)), ["config.json", "plugins-state.json", "privacy-gate.sh"])

    def test_nothing_to_migrate_without_a_legacy_config(self):
        self.assertFalse(self.migrate())
        self.assertFalse(os.path.exists(self.new))
        write(self.old, "voces.json", {"version": 1, "personas": {}})
        self.assertFalse(self.migrate())
        self.assertFalse(os.path.exists(self.new))

    def test_unwritable_new_dir_does_not_break_the_pipeline(self):
        write(self.old, "config.json", {})
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            self.assertFalse(
                config_migration.migrate_config_dir(self.old, os.path.join(self.old, "config.json", "tacito"))
            )
        self.assertIn("config migration", err.getvalue())

    def test_a_broken_legacy_config_is_left_alone(self):
        os.makedirs(self.old)
        with open(os.path.join(self.old, "config.json"), "w", encoding="utf-8") as f:
            f.write("{not json")
        before = tree_hash(self.old)
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertFalse(self.migrate())
        self.assertEqual(tree_hash(self.old), before)
        self.assertFalse(os.path.exists(os.path.join(self.new, "config.json")))

    def test_failure_message_carries_no_config_content(self):
        os.makedirs(self.old)
        with open(os.path.join(self.old, "config.json"), "w", encoding="utf-8") as f:
            f.write('{"secretos": "hunter2"')
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            self.migrate()
        self.assertNotIn("hunter2", err.getvalue())

    def test_two_processes_at_once_write_one_complete_config(self):
        write(self.old, "config.json", {"yo": "Sam", "glosario": ["x" * 200_000]})
        results: list[bool] = []
        barrier = threading.Barrier(8)

        def race():
            barrier.wait()
            results.append(self.migrate())

        threads = [threading.Thread(target=race) for _ in range(8)]
        for t in threads:
            t.start()
        for t in threads:
            t.join()
        self.assertEqual(results.count(True), 1)
        self.assertEqual(read(self.new, "config.json")["me"], "Sam")
        self.assertEqual(os.listdir(self.new), ["config.json"])

    def test_a_loser_of_the_race_does_not_overwrite(self):
        write(self.old, "config.json", {"yo": "Sam"})
        original = config_migration._create_exclusive

        def late(path, doc):
            if path.endswith("config.json"):
                write(self.new, "config.json", {"me": "Winner"})
            return original(path, doc)

        with mock.patch.object(config_migration, "_create_exclusive", late):
            self.assertFalse(self.migrate())
        self.assertEqual(read(self.new, "config.json"), {"me": "Winner"})
        self.assertEqual(os.listdir(self.new), ["config.json"])


class SetPythonTests(HomeCase):
    TEXT = (
        '{\n  "me": "Sam",\n\n  "python": "/opt/homebrew/bin/python3",\n'
        '  "mi_clave": {"b": 1, "a": [1, 2]},\n  "glossary": ["ñu"]\n}\n'
    )

    def setUp(self):
        super().setUp()
        os.makedirs(self.new)
        self.path = os.path.join(self.new, "config.json")
        with open(self.path, "w", encoding="utf-8") as f:
            f.write(self.TEXT)

    def test_rewrites_only_the_python_key_and_backs_up_the_file(self):
        self.assertTrue(config.set_python(self.path, "/repo/pipeline/.venv/bin/python"))
        doc = read(self.new, "config.json")
        self.assertEqual(
            doc,
            {
                "me": "Sam",
                "python": "/repo/pipeline/.venv/bin/python",
                "mi_clave": {"b": 1, "a": [1, 2]},
                "glossary": ["ñu"],
            },
        )
        self.assertEqual(list(doc), ["me", "python", "mi_clave", "glossary"])
        with open(self.path + ".bak", encoding="utf-8") as f:
            self.assertEqual(f.read(), self.TEXT)
        with open(self.path, encoding="utf-8") as f:
            self.assertIn('"glossary": [\n    "ñu"\n  ]', f.read())
        self.assertEqual(sorted(os.listdir(self.new)), ["config.json", "config.json.bak"])

    def test_adds_the_key_when_missing(self):
        write(self.new, "config.json", {"me": "Sam"})
        self.assertTrue(config.set_python(self.path, "/venv/python"))
        self.assertEqual(read(self.new, "config.json"), {"me": "Sam", "python": "/venv/python"})

    def test_a_config_already_pointing_at_it_is_not_touched(self):
        self.assertFalse(config.set_python(self.path, "/opt/homebrew/bin/python3"))
        with open(self.path, encoding="utf-8") as f:
            self.assertEqual(f.read(), self.TEXT)
        self.assertEqual(os.listdir(self.new), ["config.json"])

    def test_a_broken_config_is_not_overwritten(self):
        with open(self.path, "w", encoding="utf-8") as f:
            f.write("{not json")
        with self.assertRaises(ValueError):
            config.set_python(self.path, "/venv/python")
        with open(self.path, encoding="utf-8") as f:
            self.assertEqual(f.read(), "{not json")
        self.assertEqual(os.listdir(self.new), ["config.json"])


class FirstRunTests(HomeCase):
    PENDING = "import sys; from tacito import cli; sys.exit(cli.main(['pending', '--json']))"

    def test_cli_does_not_migrate_when_tacito_config_is_set(self):
        with mock.patch.object(config_migration, "migrate_config_dir") as m, contextlib.redirect_stdout(io.StringIO()):
            cli.main(["pending", "--json"])
            m.assert_not_called()

    def test_cli_migrates_the_default_folders_when_tacito_config_is_not_set(self):
        env = {k: v for k, v in os.environ.items() if k != "TACITO_CONFIG"}
        with (
            mock.patch.dict(os.environ, env, clear=True),
            contextlib.redirect_stdout(io.StringIO()),
            mock.patch.object(config_migration, "migrate_config_dir", return_value=False) as m,
        ):
            cli.main(["pending", "--json"])
        m.assert_called_once_with("~/.config/reuniones", platforms.config_dir())

    def test_importing_the_config_never_migrates(self):
        write(self.old, "config.json", {"yo": "Sam"})
        before = tree_hash(self.old)
        out = self.run_python(
            "from tacito import config; print(config.current()['me'], config.current()['meetings_dir'])"
        )
        self.assertEqual(out.stdout.strip(), "Sam ~/Recordings/meetings", out.stderr)
        self.assertFalse(os.path.exists(self.new))
        self.assertEqual(tree_hash(self.old), before)

    def test_first_command_migrates_and_uses_the_migrated_config(self):
        meetings = os.path.join(self.home, "meetings")
        os.makedirs(meetings)
        write(self.old, "config.json", {"carpeta": meetings, "yo": "Sam"})
        before = tree_hash(self.old)
        out = self.run_python(self.PENDING)
        self.assertEqual((out.returncode, out.stdout.strip()), (0, "[]"), out.stderr)
        self.assertEqual(read(self.new, "config.json")["meetings_dir"], meetings)
        self.assertEqual(read(self.new, "config.json")["language"], "es")
        self.assertEqual(tree_hash(self.old), before)
        write(self.new, "config.json", {"meetings_dir": meetings, "me": "Edited"})
        self.assertEqual(self.run_python(self.PENDING).returncode, 0)
        self.assertEqual(read(self.new, "config.json"), {"meetings_dir": meetings, "me": "Edited"})

    def test_a_fresh_install_gets_the_new_defaults_and_writes_nothing(self):
        out = self.run_python(
            "from tacito import config; c = config.current(); print(c['me'], c['meetings_dir'], c['language'])"
        )
        self.assertEqual(out.stdout.strip(), "Me ~/Documents/Tacito en", out.stderr)
        self.assertFalse(os.path.exists(os.path.join(self.home, ".config")))

    def test_a_broken_legacy_config_is_an_error_not_the_defaults(self):
        os.makedirs(self.old)
        with open(os.path.join(self.old, "config.json"), "w", encoding="utf-8") as f:
            f.write("{not json")
        out = self.run_python("from tacito import config; config.current()")
        self.assertNotEqual(out.returncode, 0)
        self.assertIn("ConfigError", out.stderr)

    def test_new_config_wins_over_the_legacy_one(self):
        write(self.old, "config.json", {"yo": "Old"})
        write(self.new, "config.json", {"me": "New"})
        out = self.run_python("from tacito import config; print(config.current()['me'], config.current()['language'])")
        self.assertEqual(out.stdout.strip(), "New en", out.stderr)


class VoiceLibraryLocationTests(HomeCase):
    READ = (
        "import os; from tacito import voices; "
        "print(sorted(voices.read_library()['people']), os.path.normpath(voices.library_path()))"
    )

    def test_legacy_library_is_read_while_the_new_one_does_not_exist(self):
        write(self.old, "voces.json", {"version": 1, "personas": {"Bob Chen": [{"huella": [0.1], "voz": "Persona 1"}]}})
        before = tree_hash(self.old)
        out = self.run_python(self.READ)
        self.assertEqual(out.stdout.strip(), f"['Bob Chen'] {os.path.join(self.new, 'voices.json')}", out.stderr)
        self.assertEqual(tree_hash(self.old), before)

    def test_new_library_wins_once_it_exists(self):
        write(self.old, "voces.json", {"version": 1, "personas": {"Bob Chen": []}})
        write(self.new, "voices.json", {"version": 1, "people": {"Alice Martin": []}})
        self.assertEqual(self.run_python(self.READ).stdout.split("]")[0], "['Alice Martin'")

    def test_saving_writes_the_new_library_with_what_the_legacy_one_held(self):
        write(self.old, "voces.json", {"version": 1, "personas": {"Bob Chen": [{"huella": [0.1], "voz": "Persona 1"}]}})
        before = tree_hash(self.old)
        code = (
            "from tacito import voices; lib = voices.read_library(); lib['people']['Alice Martin'] = []; "
            "voices.save_library(lib)"
        )
        self.assertEqual(self.run_python(code).returncode, 0)
        self.assertEqual(sorted(read(self.new, "voices.json")["people"]), ["Alice Martin", "Bob Chen"])
        self.assertEqual(tree_hash(self.old), before)

    def test_an_explicit_library_never_falls_back_to_the_legacy_one(self):
        write(os.path.join(support.TMP_HOME, ".config", "reuniones-probe"), "x.json", {})
        support.use_config(self, {"voices": {"library": os.path.join(self.home, "mine.json")}})
        with mock.patch.object(config, "LEGACY_CONFIG_DIR", self.old):
            write(self.old, "voces.json", {"version": 1, "personas": {"Bob Chen": []}})
            self.assertEqual(voices.read_library(), {"version": 1, "people": {}})


if __name__ == "__main__":
    unittest.main()
