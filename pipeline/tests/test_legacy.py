import json
import unittest

import support

from tacito import legacy

SAMPLE_KINDS = {
    "meta": "meta.processed",
    "transcript": "transcript",
    "voices": "voices",
    "voice_library": "voice-library",
    "notes": "notes",
    "summary": "summary",
    "brief": "brief",
    "live_state": "live-state",
    "live_segment": "live-segment",
    "live_answer": "live-answer",
    "live_panel": "live-panel",
    "live_mention": "live-mention",
    "live_cards": "live-cards",
    "config": "config",
    "today_agenda": "today-agenda",
}

CURRENT_SAMPLES = {"meta", "today_agenda", "live_cards"}
MINUTE_SAMPLES = {
    "summary": "summary",
    "live_answer": "live-answer",
    "live_panel": "live-panel",
    "live_mention": "live-mention",
    "live_cards": "live-cards",
}

EXPECTED_PATHS = {
    "transcript": {"[].start", "[].end", "[].speaker", "[].text", "[].voice"},
    "voices": {
        "version",
        "model",
        "invitees",
        "voices",
        "voices[].id",
        "voices[].track",
        "voices[].label",
        "voices[].name",
        "voices[].source",
        "voices[].similarity",
        "voices[].seconds",
        "voices[].sample",
        "voices[].embedding",
    },
    "voice_library": {"version", "people"}
    | {
        f"people.{person}{rest}"
        for person in ("Alice Martin", "Bob Chen")
        for rest in ("", "[].embedding", "[].meeting", "[].voice", "[].seconds")
    },
    "notes": {"version", "paragraphs", "paragraphs[].t", "paragraphs[].text"},
    "summary": {
        "template",
        "sections",
        "sections[].title",
        "sections[].points",
        "sections[].points[].text",
        "sections[].points[].author",
        "sections[].points[].at_s",
        "tasks",
        "tasks[].id",
        "tasks[].text",
        "tasks[].owner",
        "tasks[].due",
        "tasks[].at_s",
        "tasks[].done",
        "tasks[].links",
        "untouched_goals",
    },
    "brief": {
        "ok",
        "brief_md",
        "goals",
        "ai",
        "previous",
        "previous[].folder",
        "previous[].date",
        "previous[].title",
        "open_tasks",
        "open_tasks[].text",
        "open_tasks[].owner",
        "open_tasks[].date",
        "open_tasks[].title",
        "open_tasks[].folder",
    },
    "live_state": {"me", "others", "covered", "updated_at"},
    "live_segment": {"start", "end", "speaker", "text"},
    "live_answer": {"ok", "mode", "question", "answer", "at_s", "time", "covered_until", "seconds"},
    "live_panel": {
        "decisions",
        "decisions[].text",
        "decisions[].at_s",
        "tasks",
        "tasks[].text",
        "tasks[].at_s",
        "tasks[].owner",
        "questions",
        "questions[].text",
        "questions[].at_s",
        "covered_until",
    },
    "live_mention": {"at_s", "text", "reason"},
    "config": {
        "meetings_dir",
        "python",
        "prompt",
        "system_audio",
        "use_meeting_microphone",
        "detect_after_s",
        "end_after_s",
        "min_seconds",
        "max_hours",
        "use_calendar",
        "calendar_margin_min",
        "ignored_calendars",
        "me",
        "others",
        "language",
        "engine",
        "extra_glossary",
        "audio",
        "audio.bitrate",
        "audio.keep_wav",
        "voices",
        "voices.enabled",
        "voices.threshold",
        "summary",
        "summary.enabled",
        "summary.structured",
        "summary.model",
        "email",
        "email.style",
        "email.my_email",
        "email.model",
        "live",
        "live.model",
        "live.engine",
        "live.names",
        "live.llm_reserve_s",
        "live.budget_s",
        "live.background_transcription",
    },
}


def legacy_sample(name: str):
    folder = "legacy-minute" if name == "live-cards" else "legacy-v2"
    return support.sample(f"{folder}/{name}")


def expected_paths(kind: str) -> set[str]:
    if kind in CURRENT_SAMPLES:
        return support.key_paths(support.sample(SAMPLE_KINDS[kind]))
    return EXPECTED_PATHS[kind]


class UpgradeTests(support.IsolatedCase):
    def test_every_kind_of_the_table_has_a_sample(self):
        self.assertEqual(set(SAMPLE_KINDS), set(legacy.TABLE["kinds"]))

    def test_every_legacy_sample_upgrades_to_the_new_sample_shape(self):
        for kind, name in SAMPLE_KINDS.items():
            with self.subTest(kind):
                self.assertEqual(support.key_paths(legacy.upgrade(kind, legacy_sample(name))), expected_paths(kind))

    def test_samples_that_say_minute_upgrade_to_the_current_samples(self):
        for kind, name in MINUTE_SAMPLES.items():
            with self.subTest(kind):
                old = support.sample(f"legacy-minute/{name}")
                self.assertIn('"minute"', json.dumps(old))
                self.assertEqual(legacy.upgrade(kind, old), support.sample(name))
                self.assertFalse(legacy.has_conflict(kind, old))

    def test_seconds_field_from_every_era_becomes_at_s(self):
        for key in ("minuto", "minute", "at_s"):
            with self.subTest(key):
                self.assertEqual(legacy.upgrade("live_mention", {key: 4.0, "text": "x"}), {"at_s": 4.0, "text": "x"})
                self.assertEqual(
                    legacy.upgrade("summary", {"tasks": [{key: 4}], "sections": [{"points": [{key: 5}]}]}),
                    {"tasks": [{"at_s": 4}], "sections": [{"points": [{"at_s": 5}]}]},
                )
                self.assertEqual(legacy.upgrade("live_panel", {"questions": [{key: 6}]}), {"questions": [{"at_s": 6}]})
                self.assertEqual(legacy.upgrade("live_answer", {key: 7.0}), {"at_s": 7.0})
        self.assertEqual(legacy.upgrade("live_answer", {"modo": "minuto"}), {"mode": "minute"})
        self.assertEqual(legacy.upgrade("live_answer", {"mode": "minute"}), {"mode": "minute"})

    def test_minute_next_to_a_different_at_s_is_a_conflict(self):
        self.assertTrue(legacy.has_conflict("summary", {"tasks": [{"minute": 4, "at_s": 5}]}))
        self.assertFalse(legacy.has_conflict("summary", {"tasks": [{"minute": 4, "at_s": 4}]}))
        self.assertTrue(legacy.has_conflict("live_cards", [{"minute": 4.0, "at_s": 5.0}]))

    def test_both_meta_samples_upgrade_to_the_current_ones(self):
        for name in ("meta.created", "meta.processed"):
            with self.subTest(name):
                current = support.sample(name)
                self.assertEqual(legacy.upgrade("meta", current), current)
                self.assertEqual(
                    support.key_paths(legacy.upgrade("meta", legacy_sample(name))), support.key_paths(current)
                )

    def test_upgrade_is_idempotent(self):
        for kind, name in SAMPLE_KINDS.items():
            with self.subTest(kind):
                once = legacy.upgrade(kind, legacy_sample(name))
                self.assertEqual(legacy.upgrade(kind, once), once)

    def test_upgrade_returns_a_copy(self):
        doc = {"evento": {"titulo": "Acme"}}
        legacy.upgrade("meta", doc)
        self.assertEqual(doc, {"evento": {"titulo": "Acme"}})

    def test_meta_values_and_version(self):
        m = legacy.upgrade(
            "meta", {"version": 2, "estado": "transcrita", "titulo_origen": "calendario", "tipo": "reunion"}
        )
        self.assertEqual(m, {"version": 3, "state": "transcribed", "title_source": "calendar", "kind": "meeting"})

    def test_meta_version_only_moves_from_two(self):
        self.assertEqual(legacy.upgrade("meta", {"version": 1})["version"], 1)
        self.assertEqual(legacy.upgrade("meta", {"version": 3})["version"], 3)
        self.assertNotIn("version", legacy.upgrade("meta", {"estado": "error"}))

    def test_meta_nested_keys_and_values(self):
        m = legacy.upgrade(
            "meta",
            {
                "app": "Presencial",
                "silencio_insertado_s": {"yo": 0.0, "otros": 0.2},
                "evento": {"titulo": "Acme", "asistentes": [{"nombre": "Alice Martin", "email": "a@acme.example"}]},
                "pantalla": {"fichero": "pantalla.mp4", "desfase_s": 0.4},
                "capturas_auto": [{"t": 1.0, "fichero": "capturas/auto/00-00-01.jpg", "motivo": "nota"}],
                "importada": {"origen": "/tmp/a.webm", "cuando": "2026-12-01T10:00:00"},
            },
        )
        self.assertEqual(
            m,
            {
                "app": "In person",
                "inserted_silence_s": {"me": 0.0, "others": 0.2},
                "event": {"title": "Acme", "attendees": [{"name": "Alice Martin", "email": "a@acme.example"}]},
                "screen": {"file": "pantalla.mp4", "offset_s": 0.4},
                "auto_screenshots": [{"t": 1.0, "file": "capturas/auto/00-00-01.jpg", "reason": "note"}],
                "imported": {"source": "/tmp/a.webm", "at": "2026-12-01T10:00:00"},
            },
        )

    def test_half_upgraded_document_is_finished(self):
        m = legacy.upgrade("meta", {"event": {"titulo": "Acme", "start": "2026-12-01"}, "state": "grabada"})
        self.assertEqual(m, {"event": {"title": "Acme", "start": "2026-12-01"}, "state": "recorded"})

    def test_new_key_wins_over_legacy_key(self):
        self.assertEqual(legacy.upgrade("meta", {"title": "New", "titulo": "Old"}), {"title": "New"})

    def test_conflict_is_a_legacy_key_next_to_its_twin_with_another_value(self):
        self.assertTrue(legacy.has_conflict("meta", {"title": "New", "titulo": "Old"}))
        self.assertFalse(legacy.has_conflict("meta", {"title": "Same", "titulo": "Same"}))
        self.assertFalse(legacy.has_conflict("meta", {"titulo": "Old", "state": "recorded"}))
        self.assertTrue(legacy.has_conflict("meta", {"event": {"titulo": "Old"}, "evento": {"titulo": "Other"}}))
        self.assertTrue(legacy.has_conflict("transcript", [{"texto": "a"}, {"texto": "b", "text": "c"}]))
        self.assertTrue(legacy.has_conflict("summary", {"tasks": [{"id": 1, "texto": "a", "text": "b"}]}))
        for kind in legacy.TABLE["kinds"]:
            self.assertFalse(legacy.has_conflict(kind, [1, "x", None]))
            self.assertFalse(legacy.has_conflict(kind, "text"))

    def test_conflict_between_legacy_linear_fields_and_an_existing_link(self):
        link = {"linear": {"ref": "ABC-1", "url": "https://linear.example/ABC-1"}}
        same = {"linear": "ABC-1", "linear_url": "https://linear.example/ABC-1", "links": link}
        self.assertFalse(legacy.has_conflict("summary", {"tasks": [same]}))
        self.assertTrue(legacy.has_conflict("summary", {"tareas": [{**same, "linear": "ABC-2"}]}))
        self.assertFalse(legacy.has_conflict("summary", {"tasks": [{"linear": "ABC-2"}, {"links": link}]}))

    def test_unknown_keys_survive(self):
        self.assertEqual(legacy.upgrade("meta", {"mi_campo": 1, "estado": "error"}), {"mi_campo": 1, "state": "error"})

    def test_data_keyed_maps_are_not_renamed(self):
        lib = legacy.upgrade("voice_library", {"personas": {"voz": [{"huella": [0.1], "voz": "Persona 1"}]}})
        self.assertEqual(lib, {"people": {"voz": [{"embedding": [0.1], "voice": "Persona 1"}]}})
        s = legacy.upgrade(
            "summary",
            {
                "tareas": [{"texto": "x", "links": {"tareas": {"ref": "A-1"}}}],
                "secciones": [{"titulo": "estado", "puntos": []}],
            },
        )
        self.assertEqual(s["tasks"][0]["links"], {"tareas": {"ref": "A-1"}})
        self.assertEqual(s["sections"][0]["title"], "estado")
        c = legacy.upgrade("config", {"correcciones": {"motor": "Motor"}})
        self.assertEqual(c["corrections"], {"motor": "Motor"})

    def test_brief_goals_as_text_or_object(self):
        b = legacy.upgrade("brief", {"objetivos": ["Close the date", {"texto": "Pricing", "tratado": True}]})
        self.assertEqual(b, {"goals": ["Close the date", {"text": "Pricing", "covered": True}]})

    def test_legacy_linear_fields_become_links(self):
        t = legacy.upgrade(
            "summary", {"tareas": [{"id": 1, "texto": "x", "linear": "ACME-1", "linear_url": "https://l/1"}]}
        )
        self.assertEqual(t["tasks"][0]["links"], {"linear": {"ref": "ACME-1", "url": "https://l/1"}})
        self.assertNotIn("linear", t["tasks"][0])
        self.assertNotIn("linear_url", t["tasks"][0])

    def test_existing_link_wins_over_legacy_linear_fields(self):
        t = legacy.upgrade(
            "summary", {"tasks": [{"linear": "OLD-1", "links": {"linear": {"ref": "NEW-1"}, "jira": {"ref": "J-1"}}}]}
        )
        self.assertEqual(t["tasks"][0], {"links": {"linear": {"ref": "NEW-1"}, "jira": {"ref": "J-1"}}})

    def test_wrong_shapes_do_not_raise(self):
        for doc in (
            [],
            "x",
            None,
            3,
            {"tareas": "no"},
            {"tareas": [1, None]},
            {"evento": [1]},
            {"evento": "x"},
            {"asistentes": {"nombre": 1}},
        ):
            for kind in legacy.TABLE["kinds"]:
                with self.subTest(kind=kind, doc=doc):
                    self.assertEqual(legacy.upgrade(kind, legacy.upgrade(kind, doc)), legacy.upgrade(kind, doc))


class FileNameTests(support.IsolatedCase):
    def test_new_and_legacy_names_never_collide(self):
        self.assertEqual(set(legacy.FILE_NAMES) & set(legacy.FILE_NAMES.values()), set())

    def test_every_track_has_its_legacy_audio_names(self):
        for new, old in (("me", "yo"), ("others", "otros"), ("room", "sala")):
            for ext in ("wav", "m4a"):
                self.assertEqual(legacy.FILE_NAMES[f"{new}.{ext}"], f"{old}.{ext}")
                self.assertEqual(legacy.FILE_NAMES[f"{new}.recovered.{ext}"], f"{old}.recuperado.{ext}")


if __name__ == "__main__":
    unittest.main()
