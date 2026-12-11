import contextlib
import io
import json
import os
import unittest
from unittest import mock

import support

from tacito import cli, config, glossary


def run_glossary(*args):
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        code = glossary.main(list(args))
    return code, json.loads(out.getvalue())


class GlossaryCase(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        self.path = support.TMP_CONFIG
        self.addCleanup(self.remove_files)
        self.addCleanup(config.reset)
        self.remove_files()
        config.reset()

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


class Listing(GlossaryCase):
    def test_list_without_a_config_file_creates_nothing(self):
        self.assertEqual(run_glossary("list"), (0, {"ok": True, "terms": [], "base": []}))
        self.assertFalse(os.path.exists(self.path))

    def test_list_shows_base_and_user_terms(self):
        self.write_config({"glossary": ["Tácito"], "extra_glossary": ["Globex", "Entra ID"]})
        self.assertEqual(run_glossary("list"), (0, {"ok": True, "terms": ["Globex", "Entra ID"], "base": ["Tácito"]}))

    def test_list_hides_repeats_of_a_hand_edited_config(self):
        self.write_config({"glossary": ["MCP", "mcp"], "extra_glossary": ["Globex", "globex", "OKR"]})
        self.assertEqual(run_glossary("list"), (0, {"ok": True, "terms": ["Globex", "OKR"], "base": ["MCP"]}))


class Adding(GlossaryCase):
    def test_add_creates_the_config_with_only_the_user_terms(self):
        self.assertEqual(run_glossary("add", "  Globex  "), (0, {"ok": True, "terms": ["Globex"], "base": []}))
        self.assertEqual(self.read_config(), {"extra_glossary": ["Globex"]})
        self.assertFalse(os.path.exists(self.path + ".bak"))
        self.assertEqual(config.current()["extra_glossary"], ["Globex"])

    def test_add_keeps_order_other_keys_and_a_backup(self):
        self.write_config({"me": "Sam", "glossary": ["Tácito"], "extra_glossary": ["Globex"]})
        code, result = run_glossary("add", "Entra", "ID")
        self.assertEqual((code, result["terms"], result["base"]), (0, ["Globex", "Entra ID"], ["Tácito"]))
        self.assertEqual(
            self.read_config(), {"me": "Sam", "glossary": ["Tácito"], "extra_glossary": ["Globex", "Entra ID"]}
        )
        with open(self.path + ".bak", encoding="utf-8") as f:
            self.assertEqual(json.load(f)["extra_glossary"], ["Globex"])

    def test_add_ignores_a_term_already_there_in_any_case(self):
        self.write_config({"extra_glossary": ["Globex"]})
        self.assertEqual(run_glossary("add", "GLOBEX")[1]["terms"], ["Globex"])
        self.assertFalse(os.path.exists(self.path + ".bak"))

    def test_add_upgrades_the_old_key(self):
        self.write_config({"glosario_extra": ["Globex"]})
        self.assertEqual(run_glossary("add", "Initech")[1]["terms"], ["Globex", "Initech"])
        self.assertEqual(self.read_config(), {"extra_glossary": ["Globex", "Initech"]})

    def test_add_dedupes_what_was_already_in_the_file(self):
        self.write_config({"extra_glossary": ["Globex", "globex"]})
        self.assertEqual(run_glossary("add", "Initech")[1]["terms"], ["Globex", "Initech"])

    def test_a_full_dictionary_refuses_more_terms(self):
        self.write_config({"extra_glossary": [f"term {i}" for i in range(glossary.MAX_TERMS)]})
        code, result = run_glossary("add", "one more")
        self.assertEqual(code, 1)
        self.assertIn("full", result["error"])
        self.assertEqual(len(self.read_config()["extra_glossary"]), glossary.MAX_TERMS)

    def test_a_broken_user_list_is_an_error(self):
        self.write_config({"extra_glossary": "Globex"})
        code, result = run_glossary("add", "Initech")
        self.assertEqual(code, 1)
        self.assertIn("extra_glossary", result["error"])
        self.assertEqual(self.read_config(), {"extra_glossary": "Globex"})

    def test_an_old_config_that_would_be_hidden_is_not_shadowed(self):
        legacy = os.path.join(support.TMP_HOME, ".config", "reuniones")
        os.makedirs(legacy, exist_ok=True)
        self.addCleanup(os.remove, os.path.join(legacy, "config.json"))
        with open(os.path.join(legacy, "config.json"), "w", encoding="utf-8") as f:
            f.write("{}")
        with (
            mock.patch.dict(os.environ, {"TACITO_CONFIG": ""}),
            mock.patch.object(config, "config_path", return_value=self.path),
        ):
            code, result = run_glossary("add", "Globex")
        self.assertEqual(code, 1)
        self.assertIn("open the app first", result["error"])
        self.assertFalse(os.path.exists(self.path))


class Removing(GlossaryCase):
    def test_remove_ignores_case(self):
        self.write_config({"extra_glossary": ["Globex", "Initech"]})
        self.assertEqual(run_glossary("remove", "globex")[1]["terms"], ["Initech"])
        self.assertEqual(self.read_config(), {"extra_glossary": ["Initech"]})

    def test_remove_of_a_missing_term_writes_nothing(self):
        self.assertEqual(run_glossary("remove", "Globex"), (0, {"ok": True, "terms": [], "base": []}))
        self.assertFalse(os.path.exists(self.path))


class Usage(GlossaryCase):
    def test_bad_terms_and_usage_exit_two(self):
        for args in (
            ("add",),
            ("add", "   "),
            ("add", "x" * (glossary.MAX_TERM + 1)),
            ("add", "two\nlines"),
            ("remove", "tab\there"),
            ("list", "extra"),
            ("rename", "x"),
            (),
        ):
            with self.subTest(args=args):
                code, result = run_glossary(*args)
                self.assertEqual(code, 2)
                self.assertFalse(result["ok"])
                self.assertTrue(result["error"])
        self.assertFalse(os.path.exists(self.path))

    def test_a_term_of_exactly_the_limit_is_accepted(self):
        self.assertEqual(run_glossary("add", "x" * glossary.MAX_TERM)[0], 0)

    def test_through_the_command_line(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = cli.main(["glossary", "add", "Globex"])
        self.assertEqual((code, json.loads(out.getvalue())["terms"]), (0, ["Globex"]))


if __name__ == "__main__":
    unittest.main()
