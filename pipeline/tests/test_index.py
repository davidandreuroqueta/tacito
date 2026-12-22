import contextlib
import hashlib
import io
import json
import os
import shutil
import sqlite3
import tempfile
import unittest
from unittest import mock

import support

from tacito import cli, config, files, index, storage


class SearchQueryTests(support.IsolatedCase):
    def test_fts_query(self):
        self.assertEqual(index.fts_query("duración modificada"), '"duración" "modificada"*')
        self.assertEqual(index.fts_query('"frase exacta"'), '"frase exacta"')


class IndexTests(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-index-")
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        support.use_config(self, {"meetings_dir": self.tmp})

    def meeting(self, name, title, *, summary, start="2026-12-02T10:00:00", state="summarized"):
        d = os.path.join(self.tmp, name)
        os.makedirs(d)
        storage.save_meta(
            d,
            {
                "title": title,
                "start": start,
                "state": state,
                "app": "Teams",
                "duration_s": 600,
                "participants": ["Ana", "Luis"],
                "project": "Acme",
            },
        )
        with open(os.path.join(d, "summary.md"), "w", encoding="utf-8") as f:
            f.write(summary)
        with open(os.path.join(d, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump([{"start": 0, "end": 2, "speaker": "Ana", "text": "hablamos del lanzamiento web"}], f)
        return d

    def test_folder_whose_meta_is_not_an_object_is_left_out(self):
        good = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Duración del lanzamiento")
        for name, content in (("list", "[2]"), ("text", '"x"'), ("broken", "{not json")):
            os.makedirs(os.path.join(self.tmp, name))
            with open(os.path.join(self.tmp, name, "meta.json"), "w", encoding="utf-8") as f:
                f.write(content)
        self.assertEqual(index.index_all(), 1)
        self.assertFalse(index.index_one(os.path.join(self.tmp, "list")))
        self.assertEqual([h["folder"] for h in index.search("duración")], [good])
        self.assertEqual([h["folder"] for h in index.list_recent()], [good])

    def odd(self, name, meta, turns):
        d = os.path.join(self.tmp, name)
        os.makedirs(d)
        storage.save_meta(d, meta)
        with open(os.path.join(d, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump(turns, f)
        return d

    def test_odd_meetings_never_break_index_or_list_for_the_others(self):
        good = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Duración del lanzamiento")
        no_text = self.odd("2026-12-01_0900_A", {"title": "A", "start": "2026-12-01T09:00:00"}, [{"start": 0}, "x"])
        null_start = self.odd("2026-12-01_0800_B", {"title": None, "start": None, "duration_s": "long"}, [])
        self.odd("2026-12-01_0700_C", {"participants": "Ana", "voices": [3, None], "app": 7}, {"text": "x"})
        self.assertEqual(index.index_all(), 4)
        rows = {r["folder"]: r for r in index.list_recent(10)}
        self.assertEqual(rows[good]["participants"], ["Ana", "Luis"])
        self.assertEqual((rows[null_start]["date"], rows[null_start]["duration_min"]), ("", 0))
        self.assertIn(no_text, rows)
        self.assertEqual([h["folder"] for h in index.search("lanzamiento")], [good])

    def test_a_meeting_that_still_fails_is_skipped_and_logged(self):
        good = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Algo")
        bad = self.meeting("2026-12-03_1000_Otra", "Otra", summary="- Más")
        original = index._index_into

        def odd_on_bad(c, d):
            if d == bad:
                raise KeyError("text")
            return original(c, d)

        err = io.StringIO()
        with mock.patch.object(index, "_index_into", odd_on_bad), contextlib.redirect_stderr(err):
            self.assertEqual(index.index_all(), 1)
            self.assertFalse(index.index_one(bad))
        self.assertEqual([r["folder"] for r in index.list_recent(5)], [good])
        self.assertIn("index: skipping 2026-12-03_1000_Otra (KeyError: 'text')", err.getvalue())

    def test_rows_with_nulls_from_an_older_index_are_read(self):
        self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Algo")
        index.index_all()
        with contextlib.closing(sqlite3.connect(config.index_path())) as c, c:
            c.execute("UPDATE meetings SET date = NULL, participants = 'not json'")
        [row] = index.list_recent(5)
        self.assertEqual((row["date"], row["participants"]), ("", []))

    def test_index_all_search_and_list_recent(self):
        old = self.meeting(
            "2026-12-01_1000_Antigua", "Antigua", summary="- Plan de mudanza", start="2026-12-01T10:00:00"
        )
        new = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Duración del lanzamiento")
        self.assertEqual(index.index_all(), 2)
        hits = index.search("duración")
        self.assertEqual([h["folder"] for h in hits], [new])
        self.assertEqual(hits[0]["participants"], ["Ana", "Luis"])
        self.assertEqual(hits[0]["project"], "Acme")
        self.assertIn("«Duración»", hits[0]["snippet"])
        self.assertEqual([r["folder"] for r in index.list_recent(5)], [new, old])
        self.assertEqual(len(index.list_recent(1)), 1)
        self.assertTrue(os.path.exists(os.path.join(self.tmp, "INDEX.md")))

    def test_index_skips_placeholder_voices_old_and_new(self):
        d = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Resumen")
        meta = storage.read_meta(d)
        storage.save_meta(d, {**meta, "voices": ["Speaker 1", "Persona 2", "Dan Novak"]})
        index.index_one(d)
        self.assertEqual(index.list_recent(5)[0]["participants"], ["Ana", "Luis", "Dan Novak"])

    def test_index_reads_a_legacy_transcript_and_notes(self):
        d = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Resumen")
        with open(os.path.join(d, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump([{"a": 0, "b": 2, "quien": "Ana", "texto": "hablamos de la mudanza"}], f)
        with open(os.path.join(d, "notas.md"), "w", encoding="utf-8") as f:
            f.write("- preguntar por el plazo\n")
        index.index_one(d)
        self.assertEqual(len(index.search("mudanza")), 1)
        self.assertEqual(len(index.search("plazo")), 1)

    def test_index_one_replaces_the_previous_rows(self):
        d = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Primera versión")
        index.index_one(d)
        with open(os.path.join(d, "summary.md"), "w", encoding="utf-8") as f:
            f.write("- Segunda versión")
        index.index_one(d)
        self.assertEqual(index.search("primera"), [])
        self.assertEqual(len(index.search("segunda")), 1)
        self.assertEqual(len(index.list_recent(10)), 1)

    def test_one_meeting_spelled_two_ways_keeps_one_row(self):
        d = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Primera versión", state="recorded")
        with contextlib.closing(sqlite3.connect(config.index_path())) as connection, connection:
            index.db().close()
            odd = os.path.join(self.tmp, ".", os.path.basename(d)) + os.sep
            connection.execute(
                f"INSERT INTO meetings ({index.MEETING_COLUMNS}) VALUES (?,?,?,?,?,?,?,?)",
                (odd, "2026-12-02T10:00:00", "Comité", "Teams", 10, "[]", "recorded", ""),
            )
            connection.execute("INSERT INTO texts VALUES (?,?,?,?,?,?)", (odd, "Comité", "", "", "", ""))
        storage.update_meta(d, lambda meta: meta.update(state="transcribed"))
        index.index_one(os.path.join(self.tmp, ".", os.path.basename(d)))
        rows = index.list_recent(10)
        self.assertEqual([(row["folder"], row["state"]) for row in rows], [(os.path.normpath(d), "transcribed")])
        self.assertEqual(len(index.search("lanzamiento")), 1)

    def test_index_one_skips_a_folder_without_meta(self):
        d = os.path.join(self.tmp, "vacia")
        os.makedirs(d)
        index.index_one(d)
        self.assertEqual(index.list_recent(10), [])

    def test_indexing_one_meeting_that_was_deleted_removes_only_its_rows(self):
        kept = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Algo")
        deleted = self.meeting("2026-12-03_1000_Nota", "Nota", summary="- Algo", start="2026-12-03T10:00:00")
        index.index_all()
        shutil.rmtree(deleted)
        with (
            mock.patch.object(index, "index_all", side_effect=AssertionError("rebuilt")),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            self.assertEqual(cli.main(["index", deleted]), 0)
        self.assertEqual([r["folder"] for r in index.search("algo")], [kept])
        with open(os.path.join(self.tmp, "INDEX.md"), encoding="utf-8") as f:
            self.assertNotIn("Nota", f.read())

    def test_a_writer_waits_for_a_long_rebuild_instead_of_failing(self):
        with contextlib.closing(index.db()) as c:
            self.assertGreaterEqual(c.execute("PRAGMA busy_timeout").fetchone()[0], 60_000)

    def test_a_failed_write_keeps_the_previous_index_md(self):
        d = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Algo")
        index.index_all()
        storage.save_meta(d, {**storage.read_meta(d), "title": "Otra"})
        with mock.patch.object(files, "replace_file", side_effect=OSError("disk full")), self.assertRaises(OSError):
            index.index_one(d)
        with open(os.path.join(self.tmp, "INDEX.md"), encoding="utf-8") as f:
            self.assertIn("[Comité](2026-12-02_1000_Comité/transcript.md)", f.read())

    def test_search_falls_back_to_like_on_invalid_fts_syntax(self):
        self.meeting("2026-12-02_1000_Comité", "Comité (C-1)", summary="- Algo")
        index.index_all()
        self.assertEqual(len(index.search("(C-1")), 1)

    def test_list_recent_builds_a_missing_index(self):
        d = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Algo")
        self.assertEqual([r["folder"] for r in index.list_recent(5)], [d])

    def test_search_builds_a_missing_index(self):
        d = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Algo")
        self.assertEqual([r["folder"] for r in index.search("algo")], [d])

    def test_a_failed_rebuild_keeps_the_previous_index(self):
        first = self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Algo")
        second = self.meeting("2026-12-03_1000_Otra", "Otra", summary="- Más", start="2026-12-03T10:00:00")
        self.assertEqual(index.index_all(), 2)
        original = index._index_into
        calls = []

        def fails_on_the_second(c, d):
            calls.append(d)
            if len(calls) == 2:
                raise sqlite3.OperationalError("disk I/O error")
            return original(c, d)

        with mock.patch.object(index, "_index_into", fails_on_the_second), self.assertRaises(sqlite3.OperationalError):
            index.index_all()
        self.assertEqual([r["folder"] for r in index.list_recent(5)], [second, first])

    def test_index_schema_is_english(self):
        index.db().close()
        with contextlib.closing(sqlite3.connect(config.index_path())) as c:
            meetings = [row[1] for row in c.execute("PRAGMA table_info(meetings)")]
            texts = [row[1] for row in c.execute("PRAGMA table_info(texts)")]
        self.assertEqual(
            meetings, ["folder", "date", "title", "app", "duration_min", "participants", "state", "project"]
        )
        self.assertEqual(texts, ["folder", "title", "participants", "summary", "text", "notes"])

    def test_new_index_is_built_next_to_an_old_one(self):
        self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Algo")
        old = os.path.join(self.tmp, "indice.sqlite")
        with contextlib.closing(sqlite3.connect(old)) as c:
            c.execute("CREATE TABLE reuniones(carpeta TEXT)")
        with open(old, "rb") as f:
            before = hashlib.sha256(f.read()).hexdigest()
        self.assertEqual(len(index.list_recent(5)), 1)
        self.assertTrue(os.path.exists(os.path.join(self.tmp, "index.sqlite")))
        with open(old, "rb") as f:
            self.assertEqual(hashlib.sha256(f.read()).hexdigest(), before)

    def test_index_md_links_the_legacy_notes_file(self):
        d = self.meeting("2026-12-02_1000_Nota", "Nota", summary="- Algo", state="notes")
        os.rename(os.path.join(d, "summary.md"), os.path.join(d, "notas.md"))
        index.index_all()
        with open(os.path.join(self.tmp, "INDEX.md"), encoding="utf-8") as f:
            self.assertIn("(2026-12-02_1000_Nota/notas.md)", f.read())

    def test_index_md_links_the_notes_file(self):
        d = self.meeting("2026-12-02_1000_Nota", "Nota", summary="- Algo", state="notes")
        with open(os.path.join(d, "notes.md"), "w", encoding="utf-8") as f:
            f.write("- idea\n")
        index.index_all()
        with open(os.path.join(self.tmp, "INDEX.md"), encoding="utf-8") as f:
            self.assertIn("(2026-12-02_1000_Nota/notes.md)", f.read())

    def test_old_index_files_are_left_alone(self):
        self.meeting("2026-12-02_1000_Comité", "Comité", summary="- Algo")
        old = os.path.join(self.tmp, "INDICE.md")
        with open(old, "w", encoding="utf-8") as f:
            f.write("old")
        index.index_all()
        with open(old, encoding="utf-8") as f:
            self.assertEqual(f.read(), "old")


if __name__ == "__main__":
    unittest.main()
