import contextlib
import io
import json
import os
import shutil
import tempfile
import zipfile
from unittest import mock

import support

from tacito import cli, index, process, recording_phone, storage, summary, transcribe

SAMPLE = support.SAMPLES_DIR / "phone-meeting"
BUNDLED = ("meta.json", "transcript.json", "notes.md", "notes.json")
FOLDER = "2026-12-03_0905_Visit-to-the-Acme-plant"


class PhoneMeetings(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        self.tmp = tempfile.mkdtemp()
        self.addCleanup(shutil.rmtree, self.tmp)
        self.meetings = os.path.join(self.tmp, "meetings")
        support.use_config(self, {"meetings_dir": self.meetings, "room": "Meeting room"})

    def bundle(self, *, audio=b"audio", without=(), extra=None, name="visit.tacito"):
        file = os.path.join(self.tmp, name)
        with zipfile.ZipFile(file, "w") as out:
            for bundled in BUNDLED:
                if bundled not in without:
                    out.write(SAMPLE / bundled, bundled)
            if audio:
                out.writestr("room.m4a", audio)
            for path, text in (extra or {}).items():
                out.writestr(path, text)
        return file

    def run_import(self, file):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
            code = cli.main(["import", file])
        return code, json.loads(out.getvalue().strip().splitlines()[-1])

    def refused(self, file, reason):
        with self.assertRaisesRegex(RuntimeError, reason):
            recording_phone.import_phone_meeting(file)
        self.assertEqual(os.listdir(self.meetings) if os.path.isdir(self.meetings) else [], [])

    def test_with_audio_waits_to_be_transcribed_with_voices(self):
        folder, meta, _ = recording_phone.import_phone_meeting(self.bundle())
        self.assertEqual(os.path.basename(folder), FOLDER)
        self.assertEqual((meta["state"], meta["audio"], meta["app"]), ("recorded", ["room.m4a"], "In person"))
        self.assertEqual((meta["project"], meta["duration_s"]), ("Acme", 2520))
        self.assertEqual(meta["sends"]["sharepoint"]["state"], "sent")
        self.assertEqual(storage.read_meta(folder)["phone"]["system"], "ios")
        self.assertEqual(process.pending(), [folder])
        text, paragraphs = storage.read_notes(folder)
        self.assertIn("Send the list of sensors", text)
        self.assertEqual([paragraph["t"] for paragraph in paragraphs], [75, 655])

    def test_without_audio_keeps_the_transcript_of_the_phone(self):
        folder, meta, _ = recording_phone.import_phone_meeting(self.bundle(audio=None))
        self.assertEqual((meta["state"], meta["audio"]), ("transcribed", []))
        self.assertEqual({turn["speaker"] for turn in storage.read_turns(folder)}, {"Meeting room"})
        self.assertTrue(os.path.exists(os.path.join(folder, "transcript.md")))
        self.assertEqual(index.search("sensors")[0]["project"], "Acme")

    def test_a_file_cannot_ask_to_send_the_meeting(self):
        meta = json.loads((SAMPLE / "meta.json").read_text(encoding="utf-8"))
        meta["sends"] = {"sharepoint": {"state": "pending", "hook": 0}, "notes": {"state": "sent"}, "other": "sent"}
        file = self.bundle(without=("meta.json",), extra={"meta.json": json.dumps(meta)})
        imported = recording_phone.import_phone_meeting(file).meta
        self.assertEqual(imported["sends"], {"notes": {"state": "sent"}})

    def test_a_title_typed_on_the_phone_is_kept(self):
        meta = json.loads((SAMPLE / "meta.json").read_text(encoding="utf-8"))
        for source, expected in (("you", "Mine"), ("default", "From the summary")):
            with self.subTest(source=source):
                sent = {**meta, "title": "Mine", "title_source": source, "phone": {"id": source, "system": "ios"}}
                file = self.bundle(
                    without=("meta.json",), extra={"meta.json": json.dumps(sent)}, name=f"{source}.tacito"
                )
                imported = recording_phone.import_phone_meeting(file).meta
                summary._apply_title(imported, "From the summary")
                self.assertEqual(imported["title"], expected)

    def test_an_untranscribed_recording_is_accepted(self):
        imported = recording_phone.import_phone_meeting(self.bundle(without=("transcript.json", "notes.md")))
        self.assertEqual(imported.meta["state"], "recorded")

    def test_the_same_meeting_is_imported_once(self):
        folder, _, already_imported = recording_phone.import_phone_meeting(self.bundle())
        self.assertFalse(already_imported)
        with open(os.path.join(self.meetings, "stray"), "w", encoding="utf-8"):
            pass
        os.makedirs(os.path.join(self.meetings, "2026-01-01_0900_Broken"))
        with open(os.path.join(self.meetings, "2026-01-01_0900_Broken", "meta.json"), "w", encoding="utf-8") as f:
            f.write("{")
        again, meta, already_imported = recording_phone.import_phone_meeting(self.bundle(name="copy (1).tacito"))
        self.assertEqual((again, already_imported), (folder, True))
        self.assertEqual(meta["title"], "Visit to the Acme plant")

    def test_processing_right_away(self):
        with mock.patch.object(transcribe, "transcribe", side_effect=RuntimeError("boom")):
            meta = recording_phone.import_phone_meeting(self.bundle(), process_now=True).meta
        self.assertEqual((meta["state"], meta["retries"]), ("error", 1))

    def test_refuses_anything_that_is_not_a_phone_meeting(self):
        plain = os.path.join(self.tmp, "plain.tacito")
        with open(plain, "w", encoding="utf-8") as f:
            f.write("text")
        self.refused(plain, "not a meeting of the phone app")
        self.refused(self.bundle(without=("meta.json",)), "not a meeting of the phone app")
        self.refused(self.bundle(without=("transcript.json",), audio=None), "neither audio nor a transcript")

    def test_refuses_files_outside_the_contract(self):
        self.refused(self.bundle(extra={"../escape.txt": "x"}), "unexpected file in the meeting: ../escape.txt")
        self.refused(self.bundle(extra={"summary.md": "x"}), "unexpected file in the meeting: summary.md")
        with mock.patch.dict(recording_phone.MAX_BYTES, {"room.m4a": 2}):
            self.refused(self.bundle(), "unexpected file in the meeting: room.m4a")

    def test_a_file_that_cannot_be_read_is_not_called_another_format(self):
        with self.assertRaises(FileNotFoundError):
            recording_phone.import_phone_meeting(os.path.join(self.tmp, "missing.tacito"))

    def test_the_command_needs_neither_title_nor_project(self):
        code, last = self.run_import(self.bundle())
        self.assertEqual((code, last["state"], os.path.basename(last["folder"])), (0, "recorded", FOLDER))
        self.assertEqual(set(last), set(support.sample("stdout-import")))
        self.assertFalse(last["already_imported"])

    def test_the_command_says_that_the_meeting_was_already_there(self):
        _, first = self.run_import(self.bundle())
        code, again = self.run_import(self.bundle(name="copy.tacito"))
        self.assertEqual((code, again), (0, {**first, "already_imported": True}))

    def test_the_command_tells_a_file_of_another_kind_from_other_failures(self):
        plain = os.path.join(self.tmp, "notes.tacito")
        with open(plain, "w", encoding="utf-8") as f:
            f.write("text")
        code, refused = self.run_import(plain)
        sample = support.sample("stdout-import-refused")
        self.assertEqual((code, set(refused), refused["reason"]), (1, set(sample), sample["reason"]))
        code, missing = self.run_import(os.path.join(self.tmp, "missing.tacito"))
        self.assertEqual((code, missing["state"], missing["reason"]), (1, "error", None))
