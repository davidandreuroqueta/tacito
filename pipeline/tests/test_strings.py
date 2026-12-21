import json
import tempfile
import unittest
from pathlib import Path

import support
import transcript_example
from support import use_config

from tacito import brief, brief_meetings, brief_tasks, engines, strings, voices

DATA = Path(__file__).parent / "data"


def load(code: str) -> dict:
    with open(Path(strings.LOCALES_DIR) / f"{code}.json", encoding="utf-8") as f:
        return json.load(f)


def flat(doc: dict, prefix: str = "") -> set[str]:
    keys: set[str] = set()
    for key, value in doc.items():
        path = f"{prefix}.{key}" if prefix else key
        keys |= flat(value, path) if isinstance(value, dict) and key != "language_names" else {path}
    return keys


class StringsTests(support.IsolatedCase):
    def test_spanish_and_english(self):
        use_config(self, {"language": "es"})
        self.assertEqual(strings.t("transcript.summary_heading"), "Resumen")
        use_config(self, {"language": "en"})
        self.assertEqual(strings.t("transcript.summary_heading"), "Summary")

    def test_unknown_language_falls_back_to_english(self):
        use_config(self, {"language": "ca"})
        self.assertEqual(strings.t("transcript.summary_heading"), "Summary")
        self.assertEqual(strings.language_name(), "Catalan")
        use_config(self, {"language": "xx"})
        self.assertEqual(strings.language_name(), "xx")

    def test_language_code_cannot_escape_the_locales_folder(self):
        use_config(self, {"language": "../config"})
        self.assertEqual(strings.t("transcript.summary_heading"), "Summary")

    def test_missing_key_and_missing_field_never_raise(self):
        self.assertEqual(strings.t("no.such.key"), "no.such.key")
        self.assertEqual(strings.t("transcript"), "transcript")
        self.assertIn("{n}", strings.t("speaker.placeholder"))
        self.assertEqual(strings.t("speaker.placeholder", n=3).split()[-1], "3")

    def test_locales_have_the_same_keys(self):
        self.assertEqual(flat(load("en")) - {"language_names"}, flat(load("es")) - {"language_names"})

    def test_locales_have_the_same_fields_in_each_text(self):
        import string

        en, es = load("en"), load("es")

        def fields(doc, key):
            node = doc
            for part in key.split("."):
                node = node[part]
            return {f for _, f, _, _ in string.Formatter().parse(node) if f}

        for key in flat(en) - {"language_names"}:
            if not key.startswith("patterns."):
                self.assertEqual(fields(en, key), fields(es, key), key)

    def test_whisper_prompt_does_not_fix_a_language(self):
        use_config(self, {"language": "ca", "glossary": ["Acme"]})
        prompt = engines.glossary_prompt()
        self.assertIn("Acme", prompt)
        self.assertNotIn("English", prompt)

    def test_whisper_prompt_does_not_suggest_a_subject(self):
        for language in ("en", "es"):
            use_config(self, {"language": language, "glossary": ["Acme"], "extra_glossary": []})
            for word in ("financ", "finanz", "technolog", "tecnolog", "work", "trabajo"):
                self.assertNotIn(word, engines.glossary_prompt().lower())

    def test_there_is_no_whisper_prompt_without_terms(self):
        use_config(self, {"glossary": [], "extra_glossary": []})
        self.assertEqual(engines.glossary_prompt(), "")

    def test_patterns_compile_in_every_language(self):
        for key in {k.split(".", 1)[1] for k in flat(load("en")) if k.startswith("patterns.")}:
            self.assertEqual(len(strings.patterns(key)), 2, key)

    def test_task_signal_matches_both_languages(self):
        self.assertTrue(any(p.search("queda pendiente enviar el contrato") for p in strings.patterns("task_signal")))
        self.assertTrue(any(p.search("Bob will send the contract") for p in strings.patterns("task_signal")))

    def test_patterns_do_not_depend_on_the_configured_language(self):
        use_config(self, {"language": "en"})
        self.assertTrue(strings.matches("task_signal", "queda pendiente enviar el contrato"))
        use_config(self, {"language": "es"})
        self.assertTrue(strings.matches("task_signal", "Bob will send the contract"))

    def test_own_warnings_are_recognised_in_both_languages(self):
        for language in ("es", "en"):
            use_config(self, {"language": language})
            for warning in (
                strings.t("warning.echo_removed", count=3),
                strings.t("warning.loop_removed", text="thanks"),
                strings.t("warning.silent_track", track="others", db=-91),
                strings.t("warning.silent_track_system_audio", track="others", db=-91),
                strings.t("warning.voices_failed", track="others", error="boom"),
                strings.t("warning.recovered_track", track="me", file="me.recovered.wav"),
            ):
                self.assertTrue(strings.matches("own_warning", warning), warning)
        self.assertFalse(strings.matches("own_warning", strings.t("warning.recording_not_closed")))

    def test_voice_placeholders_follow_the_language_and_both_are_recognised(self):
        use_config(self, {"language": "es"})
        self.assertEqual(strings.t("speaker.placeholder", n=2), "Persona 2")
        use_config(self, {"language": "en"})
        self.assertEqual(strings.t("speaker.placeholder", n=2), "Speaker 2")
        self.assertTrue(voices.is_placeholder("Persona 2") and voices.is_placeholder("Speaker 2"))

    def test_brief_dates_use_the_language(self):
        use_config(self, {"language": "es"})
        self.assertEqual(brief.short_date("2026-12-03"), "3 dic")
        use_config(self, {"language": "en"})
        self.assertEqual(brief.short_date("2026-12-03"), "3 Dec")

    def test_brief_task_signal_and_stopwords_cover_both_languages(self):
        use_config(self, {"language": "en"})
        self.assertEqual(
            brief_tasks.tasks_in_summary("- queda pendiente enviar el contrato\n- Bob will send it\n- weather"),
            ["queda pendiente enviar el contrato", "Bob will send it"],
        )
        self.assertTrue(brief_meetings.similar_titles("Review for the launch", "launch review with the team"))


class TranscriptMdTests(support.IsolatedCase):
    def render(self, language: str) -> str:
        use_config(self, {"language": language})
        with tempfile.TemporaryDirectory() as d:
            return transcript_example.render(d)

    def test_transcript_md_in_spanish_is_unchanged(self):
        with open(DATA / "transcript.es.md", encoding="utf-8") as f:
            self.assertEqual(self.render("es"), f.read())

    def test_transcript_md_in_english(self):
        md = self.render("en")
        for heading in ("## Summary", "## Your notes", "## Screenshots", "## Transcript"):
            self.assertIn(heading, md)
        self.assertIn("**Date:** 2026-11-24 10:30–11:15 (45 min) · **App:** Teams", md)
        self.assertIn("**Transcription:** whisper.cpp large-v3-turbo · language en", md)
        self.assertNotIn("Resumen", md)

    def test_unknown_language_writes_english_headings(self):
        self.assertIn("## Transcript", self.render("ca"))


if __name__ == "__main__":
    unittest.main()
