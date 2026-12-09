import contextlib
import io
import json
import os
import shutil
import tempfile
import unittest

import support

from tacito import storage


class ReadTurnsTests(support.IsolatedCase):
    def setUp(self):
        self.folder = tempfile.mkdtemp(prefix="tacito-turns-")
        self.addCleanup(shutil.rmtree, self.folder, ignore_errors=True)

    def write(self, doc):
        with open(os.path.join(self.folder, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump(doc, f)

    def test_a_missing_or_odd_transcript_is_none(self):
        self.assertIsNone(storage.read_turns(self.folder))
        self.write({"turns": []})
        self.assertIsNone(storage.read_turns(self.folder))

    def test_only_well_formed_turns_are_returned(self):
        good = {"start": 0, "end": 1.5, "speaker": "Ana", "text": "hello"}
        self.write([good, {"start": None, "end": 1, "speaker": "x", "text": "y"}, {"start": 0, "end": 1}, "x", 3])
        self.assertEqual(storage.read_turns(self.folder), [good])


class StorageTests(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-storage-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)

    def test_meta_round_trip_is_sorted_and_keeps_accents(self):
        storage.save_meta(self.tmp, {"title": "Comité", "a": 1})
        with open(os.path.join(self.tmp, "meta.json"), encoding="utf-8") as f:
            raw = f.read()
        self.assertLess(raw.index('"a"'), raw.index('"title"'))
        self.assertIn("Comité", raw)
        self.assertEqual(storage.read_meta(self.tmp), {"title": "Comité", "a": 1, "version": 3})

    def test_logs_go_to_stderr_so_stdout_keeps_only_the_json_line(self):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            storage.log("transcribing me")
        self.assertEqual(out.getvalue(), "")
        self.assertRegex(err.getvalue(), r"^\[\d\d:\d\d:\d\d\] transcribing me\n$")

    def test_update_meta_changes_only_its_keys_over_what_is_on_disk(self):
        storage.save_meta(self.tmp, {"title": "A", "voices": ["Dan"]})
        m = storage.update_meta(self.tmp, lambda cur: cur.update(state="summarized"))
        self.assertEqual(m, {"title": "A", "voices": ["Dan"], "state": "summarized", "version": 3})
        self.assertEqual(storage.read_meta(self.tmp), m)

    def test_read_json_default_for_missing_or_broken_files(self):
        path = os.path.join(self.tmp, "broken.json")
        self.assertEqual(storage.read_json(path, []), [])
        with open(path, "w") as f:
            f.write("{")
        self.assertEqual(storage.read_json(path, {"d": 1}), {"d": 1})

    def test_read_notes_returns_markdown_and_timed_paragraphs(self):
        self.assertEqual(storage.read_notes(self.tmp), ("", []))
        with open(os.path.join(self.tmp, "notes.md"), "w", encoding="utf-8") as f:
            f.write("\n- una nota\n")
        with open(os.path.join(self.tmp, "notes.json"), "w", encoding="utf-8") as f:
            json.dump({"paragraphs": [{"t": 1.0, "text": "a"}, {"text": "sin instante"}, "raro"]}, f)
        self.assertEqual(storage.read_notes(self.tmp), ("- una nota", [{"t": 1.0, "text": "a"}]))

    def test_meeting_folders_only_lists_folders_with_meta(self):
        support.use_config(self, {"meetings_dir": self.tmp})
        self.assertEqual(storage.meeting_folders(), [])
        for name, with_meta in (("2026-12-02_b", True), ("2026-12-01_a", True), ("stray", False)):
            os.makedirs(os.path.join(self.tmp, name))
            if with_meta:
                storage.save_meta(os.path.join(self.tmp, name), {})
        self.assertEqual(
            storage.meeting_folders(), [os.path.join(self.tmp, "2026-12-01_a"), os.path.join(self.tmp, "2026-12-02_b")]
        )


def legacy_sample(name: str):
    return support.sample(f"legacy-v2/{name}")


class LegacyFolderTests(support.IsolatedCase):
    def setUp(self):
        self.d = tempfile.mkdtemp(prefix="tacito-storage-")
        self.addCleanup(shutil.rmtree, self.d, ignore_errors=True)

    def touch(self, name: str) -> None:
        path = os.path.join(self.d, name)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w", encoding="utf-8"):
            pass

    def write(self, name: str, doc) -> None:
        with open(os.path.join(self.d, name), "w", encoding="utf-8") as f:
            json.dump(doc, f)

    def name_of(self, name: str) -> str:
        return os.path.relpath(storage.path(self.d, name), self.d)

    def test_path_prefers_new_then_legacy_then_new(self):
        self.assertEqual(self.name_of("summary.json"), "summary.json")
        self.touch("resumen.json")
        self.assertEqual(self.name_of("summary.json"), "resumen.json")
        self.touch("summary.json")
        self.assertEqual(self.name_of("summary.json"), "summary.json")

    def test_path_of_a_name_that_never_changed(self):
        self.assertEqual(self.name_of("transcript.json"), "transcript.json")
        self.assertEqual(self.name_of("live/cards.json"), os.path.join("live", "cards.json"))

    def test_path_inside_legacy_live_dir(self):
        self.touch("vivo/estado.json")
        self.assertEqual(self.name_of("live/state.json"), os.path.join("vivo", "estado.json"))
        self.assertEqual(self.name_of("live/cards.json"), os.path.join("vivo", "cards.json"))
        self.assertEqual(self.name_of("live/segments.jsonl"), os.path.join("vivo", "segments.jsonl"))
        self.assertEqual(self.name_of("live"), "vivo")

    def test_path_of_a_legacy_folder(self):
        self.touch("capturas/001.png")
        self.assertEqual(self.name_of("screenshots"), "capturas")
        self.assertEqual(self.name_of("screenshots/auto"), os.path.join("capturas", "auto"))

    def test_read_meta_upgrades_and_save_writes_v3(self):
        self.write("meta.json", legacy_sample("meta.processed"))
        m = storage.read_meta(self.d)
        self.assertEqual((m["version"], m["state"]), (3, "transcribed"))
        storage.save_meta(self.d, {"title": "Acme"})
        self.assertEqual(storage.read_json(os.path.join(self.d, "meta.json"), None), {"title": "Acme", "version": 3})

    def test_read_meta_rejects_a_document_that_is_not_an_object(self):
        self.write("meta.json", [2])
        with self.assertRaises(ValueError):
            storage.read_meta(self.d)

    def test_read_notes_from_legacy_names(self):
        self.write("notas.json", legacy_sample("notes"))
        with open(os.path.join(self.d, "notas.md"), "w", encoding="utf-8") as f:
            f.write("# Acme renewal\nSend Bob the Globex pricing sheet\n")
        md, paragraphs = storage.read_notes(self.d)
        self.assertTrue(md.startswith("# Acme renewal"))
        self.assertEqual(
            paragraphs, [{"t": 1.0, "text": "# Acme renewal"}, {"t": 4.0, "text": "Send Bob the Globex pricing sheet"}]
        )
        self.assertEqual(sorted(os.listdir(self.d)), ["notas.json", "notas.md"])

    def test_read_doc_upgrades_a_legacy_file_and_falls_back_to_the_default(self):
        self.assertEqual(storage.read_doc(self.d, "voices.json", kind="voices", default={"voices": []}), {"voices": []})
        self.write("voces.json", legacy_sample("voices"))
        doc = storage.read_doc(self.d, "voices.json", kind="voices", default=None)
        self.assertEqual(
            (doc["voices"][0]["id"], doc["voices"][0]["track"], doc["invitees"][0]),
            ("Persona 1", "others", "Alice Martin"),
        )
        self.assertEqual(sorted(os.listdir(self.d)), ["voces.json"])

    def test_write_after_legacy_read_keeps_unknown_keys(self):
        self.write("meta.json", {**legacy_sample("meta.processed"), "mi_campo": {"a": 1}})
        m = storage.read_meta(self.d)
        m["retries"] = 1
        storage.save_meta(self.d, m)
        with open(os.path.join(self.d, "meta.json"), encoding="utf-8") as f:
            on_disk = json.load(f)
        self.assertEqual(on_disk["mi_campo"], {"a": 1})
        self.assertNotIn("estado", on_disk)
        self.assertEqual(on_disk["state"], "transcribed")
        self.assertEqual(sorted(os.listdir(self.d)), ["meta.json"])


if __name__ == "__main__":
    unittest.main()
