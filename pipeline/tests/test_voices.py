import contextlib
import io
import json
import os
import shutil
import tempfile
import unittest
from unittest import mock

import support
from meeting_case import ANA, DAN, MeetingCase

from tacito import cli, config, files, index, process, storage, transcript_md, voice_library, voice_match, voices


class VoiceLogicTests(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-voices-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        support.use_config(
            self, {"me": "Sam", "language": "en", "voices": {"library": os.path.join(self.tmp, "voices.json")}}
        )

    def test_label_by_overlap_and_by_proximity(self):
        turns = [[0.0, 2.0, "A"], [2.0, 9.0, "B"], [20.0, 22.0, "C"]]
        self.assertEqual(voices.label_of({"start": 1.0, "end": 4.0}, turns), "B")
        self.assertEqual(voices.label_of({"start": 9.5, "end": 10.0}, turns), "B")
        self.assertIsNone(voices.label_of({"start": 13.0, "end": 15.0}, turns))

    def test_broken_library_does_not_break_transcription(self):
        with open(voices.library_path(), "w") as f:
            f.write("[1, 2]")
        self.assertEqual(voices.read_library(), {"version": 1, "people": {}})

    def test_save_library_creates_the_folder_and_round_trips(self):
        support.use_config(self, {"voices": {"library": os.path.join(self.tmp, "sub", "voices.json")}})
        voices.save_library({"version": 1, "people": {"Ana": []}})
        self.assertEqual(voices.read_library(), {"version": 1, "people": {"Ana": []}})
        self.assertEqual(os.listdir(os.path.join(self.tmp, "sub")), ["voices.json"])

    def test_invitees_exclude_the_person_recording(self):
        self.assertEqual(voices.invitees_from_calendar(["Sam Taylor", "Dan  Novak", " "]), ["Dan Novak"])

    def test_speaker_of_prefers_the_voice_name(self):
        names = {"Speaker 1": "Dan", "Speaker 2": None}
        self.assertEqual(voices.speaker_of({"voice": "Speaker 1"}, names, "Otros"), "Dan")
        self.assertEqual(voices.speaker_of({"voice": "Speaker 2"}, names, "Otros"), "Speaker 2")
        self.assertEqual(voices.speaker_of({}, names, "Otros"), "Otros")

    def _voice(self, i, embedding, seconds=60.0):
        return {
            "id": f"Speaker {i}",
            "track": "others",
            "name": None,
            "source": None,
            "similarity": None,
            "seconds": seconds,
            "sample": [0, 5],
            "embedding": embedding,
        }

    def test_recognises_known_people_once_each(self):
        library = {"people": {"Dan Novak": [{"embedding": DAN}], "Ana": [{"embedding": ANA}]}}
        found = [
            self._voice(1, [0.9, 0.25, 0.05, 0.1]),
            self._voice(2, [0.95, 0.2, 0.0, 0.12]),
            self._voice(3, [0, 1, 0, 0]),
        ]
        voice_match.recognize(found, library, [])
        self.assertEqual(found[1]["name"], "Dan Novak")
        self.assertEqual(found[1]["source"], "known")
        self.assertIsNone(found[0]["name"])
        self.assertIsNone(found[2]["name"])
        little = [self._voice(1, DAN, seconds=1.0)]
        voice_match.recognize(little, library, [])
        self.assertIsNone(little[0]["name"])

    def test_calendar_names_the_only_voice_when_there_is_one_invitee(self):
        found = [self._voice(1, None)]
        voice_match.recognize(found, {"people": {}}, ["Sam Taylor", "Dan Novak"])
        self.assertEqual((found[0]["name"], found[0]["source"]), ("Dan Novak", "calendar"))
        two = [self._voice(1, None, seconds=9), self._voice(2, None, seconds=46)]
        voice_match.recognize(two, {"people": {}}, ["Sam Taylor", "Dan Novak"])
        self.assertEqual([v["name"] for v in two], [None, "Dan Novak"])
        pair = [self._voice(1, None, seconds=30), self._voice(2, None, seconds=40)]
        voice_match.recognize(pair, {"people": {}}, ["Sam Taylor", "Dan Novak"])
        self.assertEqual([v["name"] for v in pair], [None, None])
        room = [dict(self._voice(1, None), track="room")]
        voice_match.recognize(room, {"people": {}}, ["Sam Taylor", "Dan Novak"])
        self.assertIsNone(room[0]["name"])
        several = [self._voice(1, None)]
        voice_match.recognize(several, {"people": {}}, ["Sam Taylor", "Dan Novak", "Ana"])
        self.assertIsNone(several[0]["name"])

    def test_split_voices_numbers_by_appearance_and_marks_segments(self):
        tracks = {"others": [{"start": 0.0, "end": 1.0, "text": "x"}, {"start": 5.0, "end": 6.0, "text": "y"}]}
        diarizations = {"others": {"turns": [[0.0, 2.0, "S1"], [4.0, 9.0, "S0"]], "embeddings": {}}}
        found = voices.split_voices(tracks, diarizations, [])
        self.assertEqual([(v["id"], v["label"]) for v in found], [("Speaker 1", "S1"), ("Speaker 2", "S0")])
        self.assertEqual([s["voice"] for s in tracks["others"]], ["Speaker 1", "Speaker 2"])
        self.assertEqual(found[1]["sample"], [4.3, 9.0])


class NamingLockTests(support.IsolatedCase):
    def test_naming_holds_the_meeting_lock_until_it_has_written(self):
        with tempfile.TemporaryDirectory() as d:
            lock = os.path.join(d, ".meeting.lock")
            free_while_naming = []

            def naming(folder, changes):
                with files.file_lock(lock, timeout=0) as held:
                    free_while_naming.append(held)
                return {"voices": []}

            with mock.patch.object(voices, "name_voices_locked", naming), mock.patch.object(index, "index_one"):
                voices.name_voices(d, {"Speaker 1": "Dan"})
            self.assertEqual(free_while_naming, [False])
            with files.file_lock(lock, timeout=0) as held:
                self.assertTrue(held)


class LegacyVoicesTests(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-voices-legacy-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.library = os.path.join(self.tmp, "library.json")
        support.use_config(
            self,
            {"meetings_dir": self.tmp, "me": "Sam Taylor", "voices": {"library": self.library, "min_seconds_learn": 0}},
        )
        self.d = os.path.join(self.tmp, "2026-12-02_1000_Acme-quarterly-review")
        os.makedirs(self.d)
        for name, sample in (
            ("meta.json", "meta.processed"),
            ("transcript.json", "transcript"),
            ("voces.json", "voices"),
        ):
            with open(os.path.join(self.d, name), "w", encoding="utf-8") as f:
                json.dump(support.sample(f"legacy-v2/{sample}"), f)

    def read(self, name):
        with open(os.path.join(self.d, name), encoding="utf-8") as f:
            return json.load(f)

    def test_name_voices_on_legacy_meeting(self):
        voices.name_voices(self.d, {"Persona 1": "Bob Chen"})
        self.assertEqual([t["speaker"] for t in self.read("transcript.json")], ["Sam Taylor", "Bob Chen", "Persona 2"])
        stored = self.read("voces.json")
        self.assertEqual((stored["voices"][0]["name"], stored["voices"][0]["source"]), ("Bob Chen", "manual"))
        self.assertEqual(stored["invitees"], ["Alice Martin", "Bob Chen"])
        self.assertNotIn("voces", stored)
        self.assertFalse(os.path.exists(os.path.join(self.d, "voices.json")))
        self.assertEqual(self.read("meta.json")["voices"], ["Bob Chen", "Persona 2"])
        with open(self.library, encoding="utf-8") as f:
            library = json.load(f)
        self.assertEqual(library["people"]["Bob Chen"][0]["voice"], "Persona 1")
        self.assertNotIn("personas", library)

    def test_legacy_library_is_read_and_written_in_new_keys(self):
        with open(self.library, "w", encoding="utf-8") as f:
            json.dump(support.sample("legacy-v2/voice-library"), f)
        self.assertEqual(sorted(voices.read_library()["people"]), ["Alice Martin", "Bob Chen"])
        voices.name_voices(self.d, {"Persona 2": "Alice Martin"})
        with open(self.library, encoding="utf-8") as f:
            library = json.load(f)
        self.assertNotIn("personas", library)
        self.assertEqual(sorted(library["people"]["Alice Martin"][0]), ["embedding", "meeting", "seconds", "voice"])

    def test_placeholder_names(self):
        self.assertTrue(all(voices.is_placeholder(n) for n in ("Speaker 1", "Persona 12", "Speaker 003")))
        self.assertFalse(
            any(voices.is_placeholder(n) for n in ("Bob Chen", "Speaker", "Speaker 1 Chen", "Personal 1", ""))
        )


class VoiceMeetingTests(MeetingCase):
    def setUp(self):
        super().setUp()
        config.current()["language"] = "en"

    def test_new_voice_ids_are_speaker_n(self):
        self.two_voices()
        process.process(self.d)
        stored = self.read_json("voices.json")
        self.assertEqual([v["id"] for v in stored["voices"]], ["Speaker 1", "Speaker 2"])
        self.assertEqual([t.get("voice") for t in self.read_json("transcript.json")], [None, "Speaker 1", "Speaker 2"])

    def test_separated_named_and_recognised_later(self):
        self.two_voices()
        m = process.process(self.d)
        md = self.read("transcript.md")
        self.assertIn("Speaker 1:** yo veo bien el lanzamiento", md)
        self.assertIn("Speaker 2:** pues yo no lo veo", md)
        self.assertIn("**Voices:** Speaker 1, Speaker 2", md)
        self.assertEqual(m["voices"], ["Speaker 1", "Speaker 2"])
        stored = self.read_json("voices.json")
        self.assertEqual(
            [(v["id"], v["track"]) for v in stored["voices"]], [("Speaker 1", "others"), ("Speaker 2", "others")]
        )
        self.assertEqual(stored["invitees"], ["Ana", "Luis"])
        self.assertEqual(stored["voices"][0]["sample"][0], 0.7)

        self.assertEqual(self.name_from_cli({"Speaker 1": "Dan Novak", "Speaker 2": "Ana"}), (0, ["Dan Novak", "Ana"]))
        md = self.read("transcript.md")
        self.assertIn("Dan Novak:** yo veo bien el lanzamiento", md)
        self.assertIn("**Voices:** Dan Novak, Ana", md)
        self.assertEqual([t.get("voice") for t in self.read_json("transcript.json")], [None, "Speaker 1", "Speaker 2"])
        self.assertEqual(index.search("dan")[0]["title"], "Comité de producto")
        self.assertEqual(sorted(voices.read_library()["people"]), ["Ana", "Dan Novak"])

        voices.name_voices(self.d, {"Speaker 2": "Luis"})
        self.assertEqual(sorted(voices.read_library()["people"]), ["Dan Novak", "Luis"])
        voices.name_voices(self.d, {"Speaker 2": ""})
        self.assertIn("Speaker 2:** pues yo no lo veo", self.read("transcript.md"))
        self.assertEqual(sorted(voices.read_library()["people"]), ["Dan Novak"])
        with contextlib.redirect_stdout(io.StringIO()) as out:
            self.assertEqual(cli.main(["name-voices", self.d, '{"Speaker 9": "X"}']), 1)
        self.assertEqual(json.loads(out.getvalue())["error"], "voices not in this meeting: Speaker 9")

        m2, v2 = self.process_next_meeting()
        self.assertEqual(m2["voices"], ["Dan Novak", "Speaker 2"])
        self.assertEqual((v2[0]["source"], v2[0]["similarity"]), ("known", 1.0))

    def name_from_cli(self, changes):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = cli.main(["name-voices", self.d, json.dumps(changes)])
        return rc, json.loads(out.getvalue().strip().splitlines()[-1])["voices"]

    def process_next_meeting(self):
        d2 = os.path.join(self.tmp, "2026-11-25_1030_Seguimiento")
        shutil.copytree(self.d, d2, ignore=shutil.ignore_patterns("*.md", "*.json", "*.sqlite"))
        storage.save_meta(
            d2,
            {
                "title": "Seguimiento",
                "start": "2026-11-25T10:30:00+01:00",
                "duration_s": 60,
                "app": "Teams",
                "state": "recorded",
            },
        )
        return process.process(d2), self.read_json("voices.json", d2)["voices"]

    def test_redoing_keeps_names_even_if_numbering_changes(self):
        self.two_voices()
        process.process(self.d)
        with open(os.path.join(self.d, "resumen.md"), "w", encoding="utf-8") as f:
            f.write("- Speaker 1 ve bien el lanzamiento; Speaker 2 no.\n")
        voices.name_voices(self.d, {"Speaker 1": "Dan Novak", "Speaker 2": "Ana"})
        self.assertEqual(self.read("resumen.md"), "- Dan Novak ve bien el lanzamiento; Ana no.\n")
        voices.name_voices(self.d, {"Speaker 2": "Luis"})
        self.assertIn("Luis no.", self.read("resumen.md"))
        self.set_engine(
            lambda wav16, tmp: (
                (
                    [{"start": 0.0, "end": 0.3, "text": "empezamos"}]
                    if "me16" in wav16
                    else [
                        {"start": 0.4, "end": 0.9, "text": "pues yo no lo veo"},
                        {"start": 1.0, "end": 1.5, "text": "yo veo bien el lanzamiento"},
                    ]
                ),
                "fake",
            )
        )
        self.set_diarize(
            lambda wav16, tmp: {
                "turns": [[0.4, 0.95, "SPEAKER_00"], [0.95, 1.6, "SPEAKER_01"]],
                "embeddings": {"SPEAKER_00": ANA, "SPEAKER_01": DAN},
            }
        )
        m = storage.read_meta(self.d)
        m["state"] = "recorded"
        storage.save_meta(self.d, m)
        m = process.process(self.d)
        self.assertEqual(m["voices"], ["Luis", "Dan Novak"])
        stored = self.read_json("voices.json")["voices"]
        self.assertEqual(
            [(v["id"], v["name"], v["source"]) for v in stored],
            [("Speaker 1", "Luis", "manual"), ("Speaker 2", "Dan Novak", "manual")],
        )
        library = voices.read_library()["people"]
        self.assertEqual(library["Dan Novak"][0]["voice"], "Speaker 2")
        self.assertEqual(library["Luis"][0]["voice"], "Speaker 1")
        voices.name_voices(self.d, {"Speaker 1": "Luis Gil"})
        self.assertEqual(sorted(voices.read_library()["people"]), ["Dan Novak", "Luis Gil"])

    def test_every_library_write_holds_the_library_lock(self):
        held, save = [], voice_library.save_library

        def probe(library):
            with files.file_lock(voice_library.library_path() + ".lock", timeout=0) as free:
                held.append(not free)
            save(library)

        with mock.patch.object(voice_library, "save_library", probe):
            self.test_redoing_keeps_names_even_if_numbering_changes()
        self.assertGreaterEqual(len(held), 4)
        self.assertTrue(all(held))

    def test_failed_separation_shows_others(self):
        self.two_voices()

        def broken(wav16, tmp):
            raise RuntimeError("pyannote.audio falló: sin modelo")

        self.set_diarize(broken)
        m = process.process(self.d)
        self.assertTrue(any("could not separate the voices" in a for a in m["warnings"]))
        m["state"] = "recorded"
        m["warnings"].append("la app no cerró la grabación (¿se cerró o se apagó el Mac?)")
        storage.save_meta(self.d, m)
        m = process.process(self.d)
        self.assertEqual(sum("could not separate the voices" in a for a in m["warnings"]), 1)
        self.assertIn("la app no cerró la grabación (¿se cerró o se apagó el Mac?)", m["warnings"])
        self.assertNotIn("voices", m)
        self.assertFalse(os.path.exists(os.path.join(self.d, "voices.json")))
        self.assertIn("Otros:** yo veo bien el lanzamiento", self.read("transcript.md"))

    def test_a_failed_separation_keeps_the_names_given_by_hand(self):
        self.two_voices()
        process.process(self.d)
        voices.name_voices(self.d, {"Speaker 1": "Dan Novak", "Speaker 2": "Ana"})

        def broken(wav16, tmp):
            raise RuntimeError("no model")

        self.set_diarize(broken)
        m = process.process(self.d, force=True)
        self.assertEqual(m["voices"], ["Dan Novak", "Ana"])
        self.assertEqual([v["name"] for v in self.read_json("voices.json")["voices"]], ["Dan Novak", "Ana"])
        self.two_voices()
        process.process(self.d, force=True)
        self.assertIn("Dan Novak:** yo veo bien el lanzamiento", self.read("transcript.md"))

    def test_naming_a_voice_never_overwrites_a_library_that_cannot_be_read(self):
        self.two_voices()
        process.process(self.d)
        for damaged in ('{"version": 1, "people": {"Ana": [', "[1, 2]", "{}"):
            with self.subTest(damaged):
                with open(voices.library_path(), "w", encoding="utf-8") as f:
                    f.write(damaged)
                with self.assertRaisesRegex(voice_library.DamagedLibraryError, "voices.json"):
                    voices.name_voices(self.d, {"Speaker 1": "Dan Novak"})
                with open(voices.library_path(), encoding="utf-8") as f:
                    self.assertEqual(f.read(), damaged)
        self.assertEqual([v["name"] for v in self.read_json("voices.json")["voices"]], [None, None])

    def test_a_damaged_library_does_not_stop_a_new_transcription(self):
        self.two_voices()
        process.process(self.d)
        voices.name_voices(self.d, {"Speaker 1": "Dan Novak", "Speaker 2": "Ana"})
        with open(voices.library_path(), "w", encoding="utf-8") as f:
            f.write("{")
        m = process.process(self.d, force=True)
        self.assertEqual(m["voices"], ["Dan Novak", "Ana"])
        with open(voices.library_path(), encoding="utf-8") as f:
            self.assertEqual(f.read(), "{")

    def test_reprocessing_with_voices_turned_off_removes_the_old_ones(self):
        self.two_voices()
        process.process(self.d)
        with mock.patch.dict(config.current()["voices"], enabled=False):
            m = process.process(self.d, force=True)
        self.assertNotIn("voices", m)
        self.assertFalse(os.path.exists(os.path.join(self.d, "voices.json")))

    def test_unknown_voice_is_an_error_and_changes_nothing(self):
        self.two_voices()
        process.process(self.d)
        before = self.read("voices.json")
        with self.assertRaisesRegex(RuntimeError, "voices not in this meeting: Speaker 9"):
            voices.name_voices(self.d, {"Speaker 1": "Dan", "Speaker 9": "X"})
        self.assertEqual(self.read("voices.json"), before)

    def test_naming_a_voice_does_not_touch_other_summary_words(self):
        self.two_voices()
        process.process(self.d)
        with open(os.path.join(self.d, "resumen.md"), "w", encoding="utf-8") as f:
            f.write("Speaker 1 and Speaker 12 spoke.\n")
        voices.name_voices(self.d, {"Speaker 1": "Dan"})
        self.assertEqual(self.read("resumen.md"), "Dan and Speaker 12 spoke.\n")

    def test_naming_rewrites_the_speaker_of_each_turn(self):
        self.two_voices()
        process.process(self.d)
        self.assertEqual([t["speaker"] for t in self.read_json("transcript.json")], ["Sam", "Speaker 1", "Speaker 2"])
        voices.name_voices(self.d, {"Speaker 2": "Ana"})
        self.assertEqual([t["speaker"] for t in self.read_json("transcript.json")], ["Sam", "Speaker 1", "Ana"])
        self.assertEqual(transcript_md.header(storage.read_meta(self.d)).count("**Voices:** Speaker 1, Ana"), 1)


if __name__ == "__main__":
    unittest.main()
