import ast
import json
import os
import unittest
from pathlib import Path
from unittest import mock

import support

from tacito import cli_settings, json_line, llm, messages, platforms
from tacito.messages import carried, message, shown
from tacito.plugins import manifest

PACKAGE = Path(messages.__file__).parent


def texts_in(node):
    return {n.value for n in ast.walk(node) if isinstance(n, ast.Constant) and isinstance(n.value, str)}


def asked_for(tree):
    calls = [n for n in ast.walk(tree) if isinstance(n, ast.Call) and isinstance(n.func, ast.Name)]
    return {text for call in calls if call.func.id == "message" for text in texts_in(call.args[0])}


def in_spanish(test):
    patched = mock.patch.dict(os.environ, {messages.UI_LANGUAGE: "es"})
    patched.start()
    test.addCleanup(patched.stop)


class MessageTests(support.IsolatedCase):
    def test_an_error_is_english_for_the_log_and_translated_for_the_person(self):
        in_spanish(self)
        error = RuntimeError(message("no_speech"))
        self.assertEqual(str(error), "no audio with speech in any track")
        self.assertEqual(shown(error), "no se oye a nadie en ninguna pista")

    def test_without_the_language_of_the_app_everything_is_english(self):
        self.assertEqual(shown(RuntimeError(message("no_speech"))), "no audio with speech in any track")
        with mock.patch.dict(os.environ, {messages.UI_LANGUAGE: "../es"}):
            self.assertEqual(shown(message("no_speech")), "no audio with speech in any track")

    def test_an_error_inside_another_keeps_both_languages(self):
        in_spanish(self)
        inner = llm.LLMError(message("timed_out", provider="anthropic"))
        outer = llm.LLMError(message("model_failed", reason=inner))
        self.assertEqual(str(outer), "The model failed: anthropic: timed out")
        self.assertEqual(shown(outer), "El modelo ha fallado: anthropic: ha tardado demasiado")
        self.assertEqual(shown(manifest.PluginError(carried(inner))), "anthropic: ha tardado demasiado")

    def test_other_errors_are_shown_as_they_are(self):
        in_spanish(self)
        self.assertEqual(shown(RuntimeError("raw")), "raw")
        self.assertEqual(shown(FileNotFoundError(2, "No such file", "x")), "[Errno 2] No such file: 'x'")
        self.assertEqual(shown(RuntimeError()), "")

    def test_every_message_used_exists_and_every_text_is_used(self):
        trees = [ast.parse(path.read_text(encoding="utf-8")) for path in PACKAGE.rglob("*.py")]
        written = set(json.loads((messages.LOCALES_DIR / "en.json").read_text(encoding="utf-8"))["error"])
        self.assertEqual({key for tree in trees for key in asked_for(tree)} - written, {"store_"})
        named = {text for tree in trees for text in texts_in(tree)} | {f"store_{s}" for s in platforms.System}
        self.assertEqual(written - named, set())


class JsonLineTests(support.IsolatedCase):
    def test_the_line_carries_the_english_only_when_it_is_another_text(self):
        error = ValueError(message("term_empty"))
        self.assertEqual(json_line.failure(error), {"ok": False, "error": "the term is empty"})
        in_spanish(self)
        self.assertEqual(
            json_line.failure(error := ValueError(message("term_empty"))),
            {"ok": False, "error": "el término está vacío", "error_en": str(error)},
        )
        self.assertEqual(json_line.failure(ValueError("raw")), {"ok": False, "error": "raw"})

    def test_a_setting_that_is_not_valid_is_explained_in_spanish(self):
        in_spanish(self)
        with self.assertRaises(ValueError) as cm:
            cli_settings.command(["set", "me", '""'])
        self.assertEqual(
            shown(cm.exception), "me tiene que ser una sola línea, sin estar vacía, de 80 caracteres como máximo"
        )


if __name__ == "__main__":
    unittest.main()
