import contextlib
import hashlib
import io
import json
import os
import shutil
import tempfile
import time
import unittest
from unittest import mock

import support
from support import key_paths, sample

from tacito import cli, files, index, legacy, migrate, migrate_plan, platforms

LEGACY_FILES = {
    "meta.processed": "meta.json",
    "transcript": "transcript.json",
    "voices": "voces.json",
    "notes": "notas.json",
    "summary": "resumen.json",
    "brief": "brief.json",
    "live-state": "vivo/estado.json",
    "live-panel": "vivo/panel.json",
}
LEGACY_LINES = {
    "live-segment": "vivo/tramos.jsonl",
    "live-answer": "vivo/respuestas.jsonl",
    "live-mention": "vivo/menciones.jsonl",
}
CURRENT_FILES = {
    "meta.processed": "meta.json",
    "transcript": "transcript.json",
    "voices": "voices.json",
    "notes": "notes.json",
    "summary": "summary.json",
    "brief": "brief.json",
    "live-state": "live/state.json",
    "live-panel": "live/panel.json",
}
UNTOUCHABLE = {
    "yo.m4a": b"\x00audio me",
    "otros.m4a": b"\x00audio others",
    "pantalla.mp4": b"\x00video",
    "notas.md": "# Notas\n\nrevisar Acme\n",
    "resumen.md": "Resumen de Acme\n",
    "correo.md": "Hola:\n",
    "transcript.md": "**Yo:** hola\n",
    "pipeline.log": "[10:00:00] ok\n",
    "capturas/001.png": b"\x89PNG",
    "vivo/cards.json": '[{"titulo": "ACME-12"}]',
    "vivo/extra.json": '{"vistos": ["ACME-12"]}',
    "vivo/plugins.json": '{"estado": {}}',
    "desconocido.json": '{"titulo": "not ours"}',
}
LOCK_FILE = ".meeting.lock"
REWRITTEN = sorted([*LEGACY_FILES.values(), *LEGACY_LINES.values()])


def j(*parts: str) -> str:
    return os.path.join(*parts)


def write(root: str, rel: str, content) -> None:
    path = j(root, rel)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(content if isinstance(content, bytes) else content.encode("utf-8"))


def read(root: str, rel: str):
    with open(j(root, rel), encoding="utf-8") as f:
        return json.load(f)


def sha(path: str) -> str:
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def tree(root: str, skip=()) -> dict[str, str]:
    found = {}
    for folder, dirs, file_names in os.walk(root, followlinks=False):
        for name in dirs + file_names:
            path = j(folder, name)
            rel = os.path.relpath(path, root).replace(os.sep, "/")
            if rel in skip or name == LOCK_FILE:
                continue
            if os.path.islink(path):
                found[rel] = "link:" + os.readlink(path)
            elif os.path.isdir(path):
                found[rel] = "dir"
            else:
                found[rel] = sha(path)
    return found


def legacy_sample(name: str):
    return sample(f"legacy-v2/{name}")


def build_legacy_meeting(folder: str) -> None:
    for name, rel in LEGACY_FILES.items():
        write(folder, rel, json.dumps(legacy_sample(name), ensure_ascii=False, indent=2))
    for name, rel in LEGACY_LINES.items():
        line = json.dumps(legacy_sample(name), ensure_ascii=False) + "\n"
        write(folder, rel, line + line)
    for rel, content in UNTOUCHABLE.items():
        write(folder, rel, content)


def build_archive(root: str) -> None:
    for name in ("m1", "m2"):
        build_legacy_meeting(j(root, name))
    for name, rel in CURRENT_FILES.items():
        write(j(root, "m3"), rel, json.dumps(sample(name), ensure_ascii=False, indent=2))
    write(root, "2026-05-12_10-00-00/mic.wav", b"RIFFmic")
    write(root, "2026-05-12_10-00-00/sys.wav", b"RIFFsys")
    write(root, "2026-05-12_10-00-00/transcript.json", '{"texto": "an older recorder"}')
    write(root, "v1/meta.json", '{"titulo": "Reunión v1", "estado": "transcrita"}')
    write(root, "v1/transcript.json", '[{"quien": "Yo", "texto": "hola"}]')
    write(root, "indice.sqlite", b"old index")
    write(root, "INDICE.md", "# old\n")


def truncating_copy(source: str, target: str) -> None:
    with open(source, "rb") as f, open(target, "wb") as out:
        out.write(f.read()[:-1])


def fail_after(successes: int):
    real, calls = migrate._apply, []

    def apply(*args):
        if len(calls) >= successes:
            raise RuntimeError("interrupted")
        calls.append(args)
        real(*args)

    return apply


class MigrateCase(support.IsolatedCase):
    def setUp(self):
        self.tmp = os.path.realpath(tempfile.mkdtemp(prefix="tacito-test-migrate-"))
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.archive, self.backup = j(self.tmp, "meetings"), j(self.tmp, "backup")
        build_archive(self.archive)
        support.use_config(self, {"meetings_dir": self.archive})

    def run_migrate(self, backup: str | None = None, dry_run: bool = False) -> dict:
        return migrate.run(self.archive, backup or self.backup, dry_run=dry_run)


class MigrateClassifyTests(MigrateCase):
    def test_classify_tells_formats_apart(self):
        write(self.archive, "broken/meta.json", "{not json")
        write(self.archive, "list/meta.json", "[2]")
        write(self.archive, "future/meta.json", '{"version": 4}')
        kinds = {name: migrate_plan.classify(j(self.archive, name)) for name in os.listdir(self.archive)}
        self.assertEqual(
            kinds,
            {
                "m1": "legacy",
                "m2": "legacy",
                "m3": "current",
                "2026-05-12_10-00-00": "foreign",
                "v1": "foreign",
                "broken": "foreign",
                "list": "foreign",
                "future": "foreign",
                "indice.sqlite": "foreign",
                "INDICE.md": "foreign",
            },
        )

    def test_plan_only_rewrites_and_puts_meta_last(self):
        changes, info = migrate_plan.scan(self.archive)
        actions = [c.action for c in changes]
        self.assertEqual(sorted(a.path for a in actions if a.meeting == "m1"), [f"m1/{rel}" for rel in REWRITTEN])
        self.assertEqual([a.path for a in actions if a.meeting == "m1"][-1], "m1/meta.json")
        self.assertEqual({a.meeting for a in actions}, {"m1", "m2"})
        self.assertEqual((info.meetings, info.migrated, info.already), (3, 2, 1))


class MigrateRunTests(MigrateCase):
    def test_dry_run_changes_nothing(self):
        before = tree(self.tmp)
        r = self.run_migrate(dry_run=True)
        self.assertEqual(tree(self.tmp), before)
        self.assertFalse(os.path.exists(self.backup))
        self.assertTrue(r["ok"] and r["dry_run"])
        self.assertEqual((r["meetings"], r["migrated"], r["already"], r["files"]), (3, 2, 1, 2 * len(REWRITTEN)))
        self.assertEqual(
            sorted(a["path"] for a in r["actions"]), sorted(f"{m}/{rel}" for m in ("m1", "m2") for rel in REWRITTEN)
        )
        self.assertIsNone(r["indexed"])

    def test_migrates_json_in_place_and_touches_nothing_else(self):
        before = tree(self.archive)
        r = self.run_migrate()
        self.assertTrue(r["ok"])
        after = tree(self.archive, skip=["index.sqlite", "INDEX.md"])
        self.assertEqual(set(after), set(before))
        changed = {rel for rel in before if after[rel] != before[rel]}
        self.assertEqual(changed, {f"{m}/{rel}" for m in ("m1", "m2") for rel in REWRITTEN})
        self.assertEqual(r["files"], len(changed))
        self.assertEqual(read(self.archive, "m1/meta.json")["version"], 3)
        self.assertEqual(key_paths(read(self.archive, "m1/resumen.json")), key_paths(sample("summary")))
        self.assertEqual(key_paths(read(self.archive, "m1/vivo/estado.json")), key_paths(sample("live-state")))
        with open(j(self.archive, "m1/vivo/tramos.jsonl"), encoding="utf-8") as f:
            lines = [json.loads(line) for line in f]
        self.assertEqual([key_paths(line) for line in lines], [key_paths(sample("live-segment"))] * 2)

    def test_migrated_documents_equal_what_the_tolerant_readers_returned(self):
        from tacito import legacy, storage

        expected = legacy.upgrade("summary", read(self.archive, "m1/resumen.json"))
        self.run_migrate()
        self.assertEqual(read(self.archive, "m1/resumen.json"), expected)
        self.assertEqual(storage.read_doc(j(self.archive, "m1"), "summary.json", kind="summary", default={}), expected)

    def test_legacy_tasks_file_is_rewritten(self):
        write(self.archive, "m1/tareas.json", json.dumps(legacy_sample("summary")))
        self.run_migrate()
        self.assertEqual(key_paths(read(self.archive, "m1/tareas.json")), key_paths(sample("summary")))

    def test_foreign_folders_are_untouched(self):
        before = (tree(j(self.archive, "2026-05-12_10-00-00")), tree(j(self.archive, "v1")))
        r = self.run_migrate()
        self.assertEqual((tree(j(self.archive, "2026-05-12_10-00-00")), tree(j(self.archive, "v1"))), before)
        self.assertEqual({s["folder"] for s in r["skipped"]}, {"2026-05-12_10-00-00", "v1"})
        self.assertEqual(sha(j(self.archive, "indice.sqlite")), hashlib.sha256(b"old index").hexdigest())
        self.assertEqual(r["leftovers"], ["INDICE.md", "indice.sqlite"])

    def test_backup_holds_every_original_and_is_verified(self):
        actions = [c.action for c in migrate_plan.scan(self.archive)[0]]
        originals = {a.path: sha(j(self.archive, a.path)) for a in actions}
        r = self.run_migrate()
        self.assertEqual(r["backup"], self.backup)
        self.assertEqual(read(self.backup, "manifest.json")["files"], originals)
        self.assertEqual(
            {rel: digest for rel, digest in tree(self.backup).items() if digest != "dir" and rel != "manifest.json"},
            originals,
        )

    def test_backup_is_complete_before_the_first_write(self):
        seen = []

        def spy(root, change):
            seen.append(
                (
                    tree(self.archive) == before,
                    sha(j(self.backup, change.action.path)) == before[change.action.path],
                )
            )
            raise RuntimeError("stop")

        before = tree(self.archive)
        with mock.patch.object(migrate, "_apply", side_effect=spy):
            self.run_migrate()
        self.assertEqual(seen, [(True, True)])
        self.assertEqual(len(read(self.backup, "manifest.json")["files"]), 2 * len(REWRITTEN))

    def test_corrupt_backup_aborts_before_any_write(self):
        before = tree(self.archive)
        with mock.patch.object(migrate.shutil, "copy2", side_effect=truncating_copy):
            r = self.run_migrate()
        self.assertFalse(r["ok"])
        self.assertIn("does not match", r["error"])
        self.assertEqual((r["files"], r["migrated"], r["indexed"]), (0, 0, None))
        self.assertEqual(tree(self.archive), before)

    def test_backup_that_cannot_be_written_aborts_before_any_write(self):
        before = tree(self.archive)
        with mock.patch.object(migrate.shutil, "copy2", side_effect=OSError(28, "No space left on device")):
            r = self.run_migrate()
        self.assertFalse(r["ok"])
        self.assertEqual(tree(self.archive), before)

    def test_existing_backup_dir_is_never_overwritten(self):
        write(self.backup, "keep.txt", "an earlier backup")
        before = tree(self.tmp)
        r = self.run_migrate()
        self.assertEqual((r["ok"], r["error"]), (False, "backup dir already exists"))
        self.assertEqual(tree(self.tmp), before)

    def test_second_run_is_a_no_op(self):
        self.run_migrate()
        after = tree(self.archive, skip=["index.sqlite", "INDEX.md"])
        r = self.run_migrate(self.backup + "2")
        self.assertTrue(r["ok"])
        self.assertEqual((r["migrated"], r["already"], r["files"], r["backup"]), (0, 3, 0, None))
        self.assertFalse(os.path.exists(self.backup + "2"))
        self.assertEqual(tree(self.archive, skip=["index.sqlite", "INDEX.md"]), after)

    def test_interrupted_run_reports_and_can_be_finished(self):
        before = tree(self.archive)
        with mock.patch.object(migrate, "_apply", side_effect=fail_after(3)):
            r = self.run_migrate()
        self.assertFalse(r["ok"])
        self.assertEqual((r["files"], r["migrated"]), (3, 0))
        self.assertEqual(r["failed"]["error"], "interrupted")
        halfway = tree(self.archive)
        self.assertEqual(len([rel for rel in before if halfway[rel] != before[rel]]), 3)
        self.assertEqual(set(halfway), set(before))
        for rel in halfway:
            if rel.startswith(("m1/", "m2/")) and rel.endswith(".json") and halfway[rel] != "dir":
                read(self.archive, rel)
        self.assertEqual(read(self.archive, "m1/meta.json")["version"], 2)
        self.assertEqual(index.index_all(), 4)
        self.assertTrue(index.search("Acme"))
        r = self.run_migrate(self.backup + "2")
        self.assertTrue(r["ok"])
        self.assertEqual((r["migrated"], r["files"]), (2, 2 * len(REWRITTEN) - 3))
        self.assertEqual(read(self.archive, "m1/meta.json")["version"], 3)
        self.assertEqual(self.run_migrate(self.backup + "3")["files"], 0)

    def test_finished_after_interruption_equals_an_uninterrupted_run(self):
        other = j(self.tmp, "other")
        build_archive(other)
        migrate.run(other, j(self.tmp, "other-backup"), dry_run=False)
        with mock.patch.object(migrate, "_apply", side_effect=fail_after(5)):
            self.run_migrate()
        self.run_migrate(self.backup + "2")
        skip = ["index.sqlite", "INDEX.md"]
        self.assertEqual(tree(self.archive, skip=skip), tree(other, skip=skip))

    def test_file_changed_after_the_backup_stops_the_run(self):
        real = migrate._back_up

        def back_up_then_edit(root, backup_dir, changes):
            problem = real(root, backup_dir, changes)
            write(self.archive, "m1/transcript.json", "[]")
            return problem

        with mock.patch.object(migrate, "_back_up", side_effect=back_up_then_edit):
            r = self.run_migrate()
        self.assertFalse(r["ok"])
        self.assertEqual(r["failed"], {"file": "m1/transcript.json", "error": "the file changed after the backup"})
        self.assertEqual(read(self.archive, "m1/transcript.json"), [])

    def test_every_file_is_rewritten_under_the_meeting_lock(self):
        held, write_atomic = [], files.write_bytes_atomic

        def probe(path, content):
            meeting = j(self.archive, os.path.relpath(path, self.archive).split(os.sep)[0])
            with files.file_lock(j(meeting, ".meeting.lock"), timeout=0) as free:
                held.append(not free)
            write_atomic(path, content)

        with mock.patch.object(migrate.files, "write_bytes_atomic", probe):
            self.assertTrue(self.run_migrate()["ok"])
        self.assertEqual(len(held), len(REWRITTEN) * 2)
        self.assertTrue(all(held))

    def test_meeting_with_unreadable_json_is_skipped_whole(self):
        write(self.archive, "m2/resumen.json", "{not json")
        write(self.archive, "m1/vivo/tramos.jsonl", '{"quien": "Yo"}\n{"quien": "Ot')
        before = (tree(j(self.archive, "m1")), tree(j(self.archive, "m2")))
        r = self.run_migrate()
        self.assertTrue(r["ok"])
        self.assertEqual((tree(j(self.archive, "m1")), tree(j(self.archive, "m2"))), before)
        reasons = {s["folder"]: s["reason"] for s in r["skipped"]}
        self.assertEqual((reasons["m1"], reasons["m2"]), ("unreadable vivo/tramos.jsonl", "unreadable resumen.json"))
        self.assertEqual((r["migrated"], r["files"]), (0, 0))

    def test_binary_or_oddly_shaped_json_does_not_crash(self):
        write(self.archive, "m1/voces.json", b"\xff\xfe\x00binary")
        write(self.archive, "m2/resumen.json", '"just a string"')
        write(self.archive, "m2/transcript.json", '{"a": [1, null, {"quien": 3}]}')
        r = self.run_migrate()
        self.assertTrue(r["ok"])
        self.assertEqual({s["folder"]: s["reason"] for s in r["skipped"]}["m1"], "unreadable voces.json")
        self.assertEqual(read(self.archive, "m2/resumen.json"), "just a string")
        self.assertEqual(read(self.archive, "m2/meta.json")["version"], 3)

    def test_meeting_being_recorded_is_skipped(self):
        write(self.archive, "m1/yo.wav", b"RIFF")
        write(self.archive, "m2/yo.wav", b"RIFF")
        old = time.time() - 600
        os.utime(j(self.archive, "m2/yo.wav"), (old, old))
        before = tree(j(self.archive, "m1"))
        r = self.run_migrate()
        self.assertEqual(tree(j(self.archive, "m1")), before)
        self.assertIn({"folder": "m1", "reason": "recording"}, r["skipped"])
        self.assertEqual((r["meetings"], r["migrated"]), (3, 1))

    def test_backup_dir_inside_the_archive_is_rejected(self):
        before = tree(self.tmp)
        for inside in (j(self.archive, "backup"), self.archive, j(self.archive, "m1", "..", "copies")):
            r = self.run_migrate(inside)
            self.assertEqual((r["ok"], r["error"]), (False, "backup dir must be outside the meetings folder"))
        self.assertEqual(tree(self.tmp), before)

    def test_index_is_rebuilt_and_search_finds_a_migrated_meeting(self):
        r = self.run_migrate()
        self.assertEqual(r["indexed"], 4)
        self.assertTrue(index.search("Acme"))
        self.assertTrue(os.path.isfile(j(self.archive, "index.sqlite")))

    def test_missing_meetings_folder_is_an_error(self):
        r = migrate.run(j(self.tmp, "nowhere"), self.backup, dry_run=False)
        self.assertEqual((r["ok"], r["error"]), (False, "the meetings folder does not exist"))
        self.assertFalse(os.path.exists(j(self.tmp, "nowhere")))


class MigrateHalfMigratedTests(MigrateCase):
    def test_legacy_meeting_whose_meta_was_saved_by_a_new_command_is_finished(self):
        from tacito import storage

        m1 = j(self.archive, "m1")
        storage.save_meta(m1, storage.read_meta(m1))
        self.assertEqual((read(self.archive, "m1/meta.json")["version"], migrate_plan.classify(m1)), (3, "current"))
        before = tree(self.archive)
        r = self.run_migrate()
        self.assertTrue(r["ok"])
        self.assertEqual((r["meetings"], r["migrated"], r["already"]), (3, 2, 1))
        after = tree(self.archive, skip=["index.sqlite", "INDEX.md"])
        self.assertEqual(
            {rel for rel in before if after[rel] != before[rel] and rel.startswith("m1/")},
            {f"m1/{rel}" for rel in REWRITTEN if rel != "meta.json"},
        )
        self.assertEqual(key_paths(read(self.archive, "m1/resumen.json")), key_paths(sample("summary")))
        self.assertEqual(self.run_migrate(self.backup + "2")["files"], 0)

    def test_current_meeting_being_recorded_with_nothing_to_do_is_not_reported(self):
        write(self.archive, "m3/me.wav", b"RIFF")
        r = self.run_migrate(dry_run=True)
        self.assertEqual((r["already"], [s for s in r["skipped"] if s["folder"] == "m3"]), (1, []))

    def test_file_with_conflicting_legacy_and_new_keys_is_left_alone_and_reported(self):
        summary = legacy_sample("summary")
        write(self.archive, "m1/resumen.json", json.dumps({**summary, "tasks": [{"id": 99, "text": "another"}]}))
        line = json.dumps({**legacy_sample("live-segment"), "text": "another"})
        write(self.archive, "m2/vivo/tramos.jsonl", line + "\n")
        before = tree(self.archive)
        r = self.run_migrate()
        self.assertTrue(r["ok"])
        after = tree(self.archive, skip=["index.sqlite", "INDEX.md"])
        untouched = {"m1/resumen.json", "m2/vivo/tramos.jsonl"}
        self.assertEqual(
            {rel for rel in before if after[rel] != before[rel]},
            {f"{m}/{rel}" for m in ("m1", "m2") for rel in REWRITTEN} - untouched,
        )
        self.assertIn({"folder": "m1", "reason": "conflict resumen.json"}, r["skipped"])
        self.assertIn({"folder": "m2", "reason": "conflict vivo/tramos.jsonl"}, r["skipped"])
        self.assertEqual(r["migrated"], 2)
        self.assertFalse(untouched & set(read(self.backup, "manifest.json")["files"]))
        again = self.run_migrate(self.backup + "2")
        self.assertEqual((again["files"], again["already"]), (0, 3))
        self.assertIn({"folder": "m1", "reason": "conflict resumen.json"}, again["skipped"])


MINUTE_FILES = {"summary": "summary.json", "live-panel": "live/panel.json"}
MINUTE_LINES = {"live-answer": "live/answers.jsonl", "live-mention": "live/mentions.jsonl"}
MINUTE_REWRITTEN = sorted(f"m4/{rel}" for rel in [*MINUTE_FILES.values(), *MINUTE_LINES.values(), "live/cards.json"])


def text_of(root: str, rel: str) -> str:
    with open(j(root, rel), encoding="utf-8") as f:
        return f.read()


class MinuteMigrationTests(MigrateCase):
    def setUp(self):
        super().setUp()
        m4 = j(self.archive, "m4")
        write(m4, "meta.json", json.dumps(sample("meta.processed"), ensure_ascii=False, indent=2))
        for name, rel in MINUTE_FILES.items():
            write(m4, rel, json.dumps(sample(f"legacy-minute/{name}"), ensure_ascii=False, indent=2) + "\n")
        for name, rel in MINUTE_LINES.items():
            line = json.dumps(sample(f"legacy-minute/{name}"), ensure_ascii=False) + "\n"
            write(m4, rel, line + line)
        write(m4, "live/cards.json", json.dumps(sample("legacy-minute/live-cards")))

    def test_current_meeting_that_says_minute_is_rewritten_to_at_s_in_place(self):
        before = tree(self.archive)
        r = self.run_migrate()
        self.assertTrue(r["ok"])
        after = tree(self.archive, skip=["index.sqlite", "INDEX.md"])
        self.assertEqual(set(after), set(before))
        changed = {rel for rel in before if after[rel] != before[rel] and rel.startswith("m4/")}
        self.assertEqual(sorted(changed), MINUTE_REWRITTEN)
        self.assertTrue(set(MINUTE_REWRITTEN) <= set(read(self.backup, "manifest.json")["files"]))
        for name, rel in MINUTE_FILES.items():
            self.assertEqual(read(self.archive, f"m4/{rel}"), sample(name))
            self.assertTrue(text_of(self.archive, f"m4/{rel}").startswith('{\n  "'))
        for name, rel in MINUTE_LINES.items():
            lines = [json.loads(line) for line in text_of(self.archive, f"m4/{rel}").splitlines()]
            self.assertEqual(lines, [sample(name)] * 2)

    def test_seconds_field_of_spanish_meetings_also_becomes_at_s(self):
        self.run_migrate()
        for rel in ("m1/resumen.json", "m1/vivo/panel.json", "m1/vivo/respuestas.jsonl", "m1/vivo/menciones.jsonl"):
            text = text_of(self.archive, rel)
            self.assertIn('"at_s"', text, rel)
            self.assertNotIn('"minuto"', text, rel)
            self.assertNotIn('"minute"', text.replace('"mode": "minute"', ""), rel)

    def test_cards_get_at_s_meta_is_left_and_a_second_run_is_a_no_op(self):
        meta = sha(j(self.archive, "m4/meta.json"))
        self.run_migrate()
        cards = read(self.archive, "m4/live/cards.json")
        self.assertEqual(cards, legacy.upgrade("live_cards", sample("legacy-minute/live-cards")))
        self.assertTrue(all("at_s" in card and "minute" not in card for card in cards))
        self.assertEqual(sha(j(self.archive, "m4/meta.json")), meta)
        after = tree(self.archive, skip=["index.sqlite", "INDEX.md"])
        again = self.run_migrate(self.backup + "2")
        self.assertEqual((again["ok"], again["files"], again["migrated"]), (True, 0, 0))
        self.assertEqual(tree(self.archive, skip=["index.sqlite", "INDEX.md"]), after)

    def test_dry_run_lists_the_minute_files_and_writes_nothing(self):
        before = tree(self.tmp)
        r = self.run_migrate(dry_run=True)
        self.assertEqual(tree(self.tmp), before)
        self.assertEqual(sorted(a["path"] for a in r["actions"] if a["meeting"] == "m4"), MINUTE_REWRITTEN)


class MigrateIndexTests(MigrateCase):
    def test_folder_whose_meta_is_a_list_does_not_break_the_run(self):
        write(self.archive, "odd/meta.json", "[2]")
        r = self.run_migrate()
        self.assertEqual((r["ok"], r["indexed"], r["files"]), (True, 4, 2 * len(REWRITTEN)))
        self.assertNotIn("warning", r)
        self.assertIn({"folder": "odd", "reason": "not a Tácito v2 meeting"}, r["skipped"])
        self.assertEqual(self.run_migrate(self.backup + "2")["indexed"], 4)

    def test_index_failure_is_a_warning_after_a_finished_migration(self):
        with mock.patch.object(migrate.index, "index_all", side_effect=AttributeError("boom")):
            r = self.run_migrate()
        self.assertEqual((r["ok"], r["indexed"], r["files"]), (True, None, 2 * len(REWRITTEN)))
        self.assertEqual(r["warning"], "index not rebuilt (AttributeError); run `python -m tacito index`")
        self.assertEqual(read(self.archive, "m1/meta.json")["version"], 3)

    def test_index_warning_reaches_the_summary_and_the_exit_code_stays_zero(self):
        out = io.StringIO()
        with (
            mock.patch.object(migrate.index, "index_all", side_effect=AttributeError("boom")),
            contextlib.redirect_stdout(out),
        ):
            code = cli.main(["migrate", "--backup-dir", self.backup])
        self.assertEqual(code, 0)
        self.assertIn("warning: index not rebuilt (AttributeError)", out.getvalue())
        self.assertIn("22 files rewritten", out.getvalue())


class MigrateSymlinkTests(MigrateCase):
    def setUp(self):
        super().setUp()
        self.outside = j(self.tmp, "outside")
        build_legacy_meeting(j(self.outside, "elsewhere"))
        self.before = tree(self.outside)

    def test_symlinked_meeting_folder_is_not_followed(self):
        os.symlink(j(self.outside, "elsewhere"), j(self.archive, "linked"))
        r = self.run_migrate()
        self.assertTrue(r["ok"])
        self.assertEqual(tree(self.outside), self.before)
        self.assertIn({"folder": "linked", "reason": "symlink"}, r["skipped"])
        self.assertNotIn("linked", {c.action.meeting for c in migrate_plan.scan(self.archive)[0]})
        self.assertFalse(os.path.exists(j(self.backup, "linked")))

    def test_symlinked_file_or_live_folder_leaves_the_meeting_alone(self):
        os.remove(j(self.archive, "m1/resumen.json"))
        os.symlink(j(self.outside, "elsewhere/resumen.json"), j(self.archive, "m1/resumen.json"))
        shutil.rmtree(j(self.archive, "m2/vivo"))
        os.symlink(j(self.outside, "elsewhere/vivo"), j(self.archive, "m2/vivo"))
        os.remove(j(self.archive, "m3/meta.json"))
        os.symlink(j(self.outside, "elsewhere/meta.json"), j(self.archive, "m3/meta.json"))
        before = tree(self.archive)
        r = self.run_migrate()
        self.assertEqual(tree(self.outside), self.before)
        self.assertEqual(tree(self.archive, skip=["index.sqlite", "INDEX.md"]), before)
        reasons = {s["folder"]: s["reason"] for s in r["skipped"]}
        self.assertEqual((reasons["m1"], reasons["m2"]), ("symlink resumen.json", "symlink vivo"))
        self.assertIn("m3", reasons)
        self.assertEqual(r["files"], 0)

    def test_archive_reached_through_a_symlink_is_migrated_in_place(self):
        link = j(self.tmp, "link-to-meetings")
        os.symlink(self.archive, link)
        r = migrate.run(link, self.backup, dry_run=False)
        self.assertTrue(r["ok"])
        self.assertEqual(read(self.archive, "m1/meta.json")["version"], 3)
        self.assertFalse(migrate.run(link, j(self.archive, "b"), dry_run=True)["ok"])


class MigrateCommandTests(MigrateCase):
    def command(self, *args: str) -> tuple[int, str]:
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
            code = cli.main(["migrate", *args])
        return code, out.getvalue()

    def test_dry_run_lists_every_action_and_writes_nothing(self):
        before = tree(self.tmp)
        code, out = self.command("--dry-run", "--backup-dir", self.backup)
        self.assertEqual(code, 0)
        self.assertEqual(tree(self.tmp), before)
        self.assertIn("rewrite m1/resumen.json\n", out)
        self.assertIn("rewrite m2/meta.json\n", out)
        self.assertIn("skipped v1: not a Tácito v2 meeting\n", out)
        self.assertIn("dry run: nothing was written", out)
        self.assertNotIn("yo.m4a", out)

    def test_json_output_is_one_document(self):
        code, out = self.command("--json", "--backup-dir", self.backup)
        r = json.loads(out)
        self.assertEqual((code, r["ok"], r["migrated"], r["backup"]), (0, True, 2, self.backup))
        code, out = self.command("--json", "--dry-run")
        self.assertEqual((code, json.loads(out)["files"]), (0, 0))

    def test_default_backup_dir_is_dated_and_under_the_redirected_home(self):
        code, out = self.command("--json")
        backup = json.loads(out)["backup"]
        self.assertEqual(code, 0)
        self.assertTrue(backup.startswith(j(os.path.expanduser(platforms.data_dir()), "backups", "migrate-")))
        self.assertTrue(os.path.isfile(j(backup, "manifest.json")))

    def test_failure_and_bad_usage_exit_codes(self):
        self.assertEqual(self.command("--backup-dir", j(self.archive, "b"))[0], 1)
        self.assertEqual(self.command("--frobnicate")[0], 2)
        self.assertEqual(self.command("--backup-dir")[0], 2)

    def test_usage_says_the_backup_dir_must_not_exist(self):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            cli.main(["migrate", "--frobnicate"])
        self.assertIn("DIR must not exist yet", err.getvalue())
        self.assertIn("DIR must not exist yet", cli.USAGE)
        self.assertEqual(self.command(self.archive)[0], 2)


if __name__ == "__main__":
    unittest.main()
