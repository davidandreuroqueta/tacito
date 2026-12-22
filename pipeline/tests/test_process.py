import contextlib
import io
import json
import os
import shutil
import sqlite3
import subprocess
import unittest
from datetime import datetime
from unittest import mock

import support
from live_case import wav_recording
from meeting_case import MeetingCase

from tacito import audio, cli, files, index, process, recording_import, storage, transcribe, transcript_md, video


class CleanTitleTests(support.IsolatedCase):
    def test_same_as_the_app(self):
        self.assertEqual(recording_import.clean_title("RE: Comité de producto / Q4"), "Comité-de-producto-Q4")
        self.assertEqual(recording_import.clean_title("   "), "Meeting")

    def test_long_titles_are_cut_without_a_trailing_dash(self):
        self.assertEqual(recording_import.clean_title("aaaa bbbb cccc", maximum=6), "aaaa-b")
        self.assertEqual(recording_import.clean_title("aaaa bbbb", maximum=5), "aaaa")


class ProcessTests(MeetingCase):
    def test_process_index_search(self):
        m = process.process(self.d)
        self.assertEqual(m["state"], "transcribed")
        md = self.read("transcript.md")
        self.assertIn("**[00:00:00] Sam:** propongo adelantar el lanzamiento", md)
        self.assertIn("Otros:** de acuerdo con Acme Data", md)
        self.assertIn("**Participantes:** Ana, Luis", md)
        self.assertTrue(os.path.exists(os.path.join(self.d, "me.m4a")))
        self.assertFalse(os.path.exists(os.path.join(self.d, "me.wav")))
        r = index.search("adelantar lanzamiento")
        self.assertEqual(len(r), 1)
        self.assertIn("«adelantar»", r[0]["snippet"])
        self.assertEqual(index.search("luis")[0]["title"], "Comité de producto")
        self.assertEqual(index.list_recent(5)[0]["participants"], ["Ana", "Luis"])
        self.assertTrue(os.path.exists(os.path.join(self.tmp, "INDEX.md")))
        self.assertEqual(process.pending(), [])

    def test_process_in_spanish_uses_localized_speaker_placeholders_and_dedups_warnings(self):
        support.use_config(
            self,
            {
                "language": "es",
                "meetings_dir": self.tmp,
                "me": "Sam",
                "engine": "fake",
                "summary": {"enabled": False},
                "heavy": {"locks": os.path.join(self.tmp, ".locks"), "max": 3, "min_free_memory_pct": 0},
                "voices": {
                    "library": os.path.join(self.tmp, "voices.json"),
                    "min_seconds_learn": 0,
                    "min_seconds_recognize": 0,
                },
            },
        )
        self.two_voices()
        m = storage.read_meta(self.d)
        m["warnings"] = ["la app avisa", "pista «others» en silencio (-91 dB)"]
        storage.save_meta(self.d, m)
        process.process(self.d)
        self.assertEqual([v["id"] for v in self.read_json("voices.json")["voices"]], ["Persona 1", "Persona 2"])
        self.assertEqual([w for w in storage.read_meta(self.d)["warnings"] if "silencio" in w], [])
        self.assertIn("la app avisa", storage.read_meta(self.d)["warnings"])
        self.assertIn("**Participantes:** Ana, Luis", self.read("transcript.md"))

    def test_a_failure_is_recorded_in_meta_and_raised(self):
        with (
            mock.patch.object(transcribe, "transcribe", side_effect=RuntimeError("engine exploded")),
            self.assertRaises(RuntimeError),
        ):
            process.process(self.d)
        m = storage.read_meta(self.d)
        self.assertEqual((m["state"], m["error"]), ("error", "engine exploded"))

    def test_notes_are_in_the_transcript_and_the_index(self):
        self.write_notes()
        process.process(self.d)
        md = self.read("transcript.md")
        self.assertIn("## Tus notas", md)
        self.assertIn("Mandar el Excel de tareas", md)
        self.assertLess(md.index("## Tus notas"), md.index("## Transcripción"))
        self.assertEqual(index.search("excel tareas")[0]["title"], "Comité de producto")
        with open(os.path.join(self.d, "notes.md"), "a", encoding="utf-8") as f:
            f.write("Llamar a Globex\n")
        with contextlib.redirect_stdout(io.StringIO()) as out:
            cli.main(["notes", self.d])
        self.assertEqual(json.loads(out.getvalue())["folder"], self.d)
        self.assertIn("Llamar a Globex", self.read("transcript.md"))
        self.assertEqual(len(index.search("globex")), 1)

    def test_notes_edited_before_transcription_only_reindexes(self):
        self.write_notes()
        m = process.notes_edited(self.d)
        self.assertEqual(m["state"], "recorded")
        self.assertFalse(os.path.exists(os.path.join(self.d, "transcript.md")))
        self.assertEqual(index.search("excel")[0]["folder"], self.d)

    def test_a_loose_note_is_indexed_and_not_transcribed(self):
        d = os.path.join(self.tmp, "2026-11-26_0900_Nota")
        os.makedirs(d)
        storage.save_meta(
            d,
            {
                "kind": "notes",
                "title": "Ideas de producto",
                "start": "2026-11-26T09:00:00+01:00",
                "app": "Notes",
                "state": "notes",
            },
        )
        self.write_notes(d)
        m = process.process(d)
        self.assertEqual(m["state"], "notes")
        self.assertFalse(os.path.exists(os.path.join(d, "transcript.md")))
        self.assertNotIn(d, process.pending())
        self.assertEqual(index.search("fecha modificada")[0]["folder"], d)
        self.assertIn("Ideas de producto](2026-11-26_0900_Nota/notas.md)", self.read("INDEX.md", self.tmp))

    def test_force_on_a_compressed_meeting_keeps_its_audio_list(self):
        first = process.process(self.d)
        audio_list = list(first["audio"])
        self.assertEqual(sorted(audio_list), ["me.m4a", "others.m4a"])
        self.assertFalse(any(f.endswith(".wav") for f in os.listdir(self.d)))
        m = process.process(self.d, force=True)
        self.assertEqual(m["audio"], audio_list)
        self.assertEqual(storage.read_meta(self.d)["audio"], audio_list)

    def test_pending_when_not_processed(self):
        os.utime(os.path.join(self.d, "me.wav"), (0, 0))
        os.utime(os.path.join(self.d, "others.wav"), (0, 0))
        self.assertEqual(process.pending(), [self.d])

    def test_pending_skips_meetings_still_recording_and_exhausted_retries(self):
        m = storage.read_meta(self.d)
        storage.save_meta(self.d, {**m, "state": "recording"})
        self.assertEqual(process.pending(), [])
        for name in ("me.wav", "others.wav"):
            os.utime(os.path.join(self.d, name), (0, 0))
        m.update(state="error", retries=3)
        storage.save_meta(self.d, m)
        self.assertEqual(process.pending(), [])
        m["retries"] = 2
        storage.save_meta(self.d, m)
        self.assertEqual(process.pending(), [self.d])

    def test_prefers_the_recovered_track(self):
        os.utime(os.path.join(self.d, "others.wav"), (0, 0))
        recovered = os.path.join(self.d, "others.recovered.wav")
        shutil.copy(os.path.join(self.d, "others.wav"), recovered)
        m = process.process(self.d)
        self.assertTrue(any("pista «others» transcrita desde others.recovered.wav" in a for a in m["warnings"]))
        self.assertTrue(os.path.exists(recovered))
        self.assertTrue(os.path.exists(os.path.join(self.d, "others.m4a")))

    def test_recording_left_open_by_the_app_gets_its_duration_from_the_wav(self):
        wav_recording(os.path.join(self.d, "me.wav"), 5)
        m = storage.read_meta(self.d)
        m.update(state="recording", duration_s=0)
        storage.save_meta(self.d, m)
        m = process.process(self.d)
        self.assertEqual(m["duration_s"], 5)
        self.assertIn("la app no cerró la grabación (¿se cerró o se apagó el Mac?)", m["warnings"])

    def test_a_legacy_index_file_does_not_stop_the_new_index_from_being_built(self):
        old = os.path.join(self.tmp, "indice.sqlite")
        with contextlib.closing(sqlite3.connect(old)) as c:
            c.execute(
                "CREATE VIRTUAL TABLE textos USING fts5(carpeta UNINDEXED, titulo, participantes, resumen, texto)"
            )
            c.commit()
        self.write_notes()
        process.notes_edited(self.d)
        self.assertEqual(index.search("excel")[0]["folder"], self.d)
        self.assertTrue(os.path.exists(os.path.join(self.tmp, "index.sqlite")))


class LegacyMeetingTests(MeetingCase):
    def setUp(self):
        super().setUp()
        for new, old in (("me", "yo"), ("others", "otros")):
            os.rename(os.path.join(self.d, f"{new}.wav"), os.path.join(self.d, f"{old}.wav"))
        with open(os.path.join(self.d, "meta.json"), "w", encoding="utf-8") as f:
            json.dump(
                {
                    "version": 2,
                    "titulo": "Comité de producto",
                    "titulo_origen": "calendario",
                    "inicio": "2026-11-24T10:30:00+01:00",
                    "fin": "2026-11-24T10:31:00+01:00",
                    "duracion_s": 60,
                    "app": "Teams",
                    "estado": "grabada",
                    "participantes": ["Ana", "Luis"],
                    "mi_campo": 7,
                },
                f,
            )

    def test_process_legacy_recorded_meeting(self):
        m = process.process(self.d)
        self.assertEqual(m["state"], "transcribed")
        on_disk = self.read_json("meta.json")
        self.assertEqual((on_disk["version"], on_disk["state"], on_disk["mi_campo"]), (3, "transcribed", 7))
        self.assertEqual(on_disk["audio"], ["yo.m4a", "otros.m4a"])
        self.assertNotIn("estado", on_disk)
        self.assertEqual(
            sorted(x for x in os.listdir(self.d) if not x.startswith(("transcript", "."))),
            ["meta.json", "otros.m4a", "yo.m4a"],
        )
        self.assertIn("**[00:00:00] Sam:** propongo adelantar el lanzamiento", self.read("transcript.md"))

    def test_every_transcript_write_holds_the_meeting_lock(self):
        with open(os.path.join(self.d, "screen.mp4"), "wb") as f:
            f.write(b"video")
        held, write = [], transcript_md.write_transcript

        def probe(d, m, turns, **kwargs):
            with files.file_lock(os.path.join(d, ".meeting.lock"), timeout=0) as free:
                held.append(not free)
            write(d, m, turns, **kwargs)

        with (
            mock.patch.object(transcript_md, "write_transcript", probe),
            mock.patch.object(video, "extract_frames", lambda d, m: m),
        ):
            process.process(self.d)
            process.notes_edited(self.d)
        self.assertGreaterEqual(len(held), 3)
        self.assertTrue(all(held))

    def test_legacy_meeting_is_pending_until_processed(self):
        for name in ("yo.wav", "otros.wav"):
            os.utime(os.path.join(self.d, name), (0, 0))
        self.assertEqual(process.pending(), [self.d])
        process.process(self.d)
        self.assertEqual(process.pending(), [])

    def test_legacy_recording_left_open_gets_its_duration_from_the_wav(self):
        with open(os.path.join(self.d, "meta.json"), "w", encoding="utf-8") as f:
            json.dump({"version": 2, "titulo": "Comité", "estado": "grabando", "duracion_s": 0}, f)
        self.assertEqual(process.process(self.d)["duration_s"], 2)

    def test_legacy_screen_video_gets_its_frames_without_being_renamed(self):
        with open(os.path.join(self.d, "pantalla.mp4"), "wb") as f:
            f.write(b"video")
        seen = []

        def extract(d, m):
            seen.append(video.screen_video(d, m))
            return m

        with mock.patch.object(video, "extract_frames", extract):
            process.process(self.d)
        self.assertEqual(seen, [os.path.join(self.d, "pantalla.mp4")])
        self.assertTrue(os.path.exists(os.path.join(self.d, "pantalla.mp4")))


class ImportTests(MeetingCase):
    def _audio(self, name, extra):
        path = os.path.join(self.tmp, name)
        subprocess.run(
            [audio.ffmpeg(), "-v", "error", "-f", "lavfi", "-i", "sine=frequency=500:duration=3"] + extra + [path],
            check=True,
        )
        return path

    def test_in_person_webm_import_and_process_from_the_cli(self):
        webm = self._audio("note.webm", ["-c:a", "libopus"])
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = cli.main(
                [
                    "import",
                    webm,
                    "--title",
                    "Visita: cliente Globex",
                    "--project",
                    "Acme",
                    "--start",
                    "2026-11-25T09:30:00+01:00",
                    "--participants",
                    "Ana, Luis",
                    "--process",
                ]
            )
        self.assertEqual(rc, 0)
        res = json.loads(out.getvalue().strip().splitlines()[-1])
        d = res["folder"]
        local_start = datetime.fromisoformat("2026-11-25T09:30:00+01:00").astimezone()
        self.assertEqual(os.path.basename(d), f"{local_start:%Y-%m-%d_%H%M}_Visita-cliente-Globex")
        self.assertTrue(os.path.isabs(d))
        self.assertEqual(res["state"], "transcribed")
        self.assertEqual(res["title"], "Visita: cliente Globex")
        m = storage.read_meta(d)
        self.assertEqual((m["app"], m["project"], m["participants"]), ("In person", "Acme", ["Ana", "Luis"]))
        self.assertEqual(m["project_source"], "imported")
        self.assertEqual(m["duration_s"], 3)
        md = self.read("transcript.md", d)
        self.assertIn("**[00:00:00] Sala:** revisamos el proyecto en la sala", md)
        self.assertIn("**Proyecto:** Acme", md)
        self.assertTrue(os.path.exists(os.path.join(d, "room.m4a")))
        self.assertFalse(os.path.exists(os.path.join(d, "room.wav")))
        self.assertTrue(os.path.exists(webm))
        self.assertEqual(index.search("sala")[0]["project"], "Acme")
        self.assertIn("| In person | Acme |", self.read("INDEX.md", self.tmp))

    def test_import_without_processing_stays_pending(self):
        m4a = self._audio("note.m4a", ["-c:a", "aac"])
        d, m = recording_import.import_recording(recording_import.Recording(m4a, title="Charla", project="Acme"))
        self.assertEqual(m["state"], "recorded")
        self.assertTrue(os.path.exists(os.path.join(d, "room.wav")))
        os.utime(os.path.join(d, "room.wav"), (0, 0))
        self.assertIn(d, process.pending())
        d2, _ = recording_import.import_recording(recording_import.Recording(m4a, title="Charla", project="Acme"))
        self.assertNotEqual(d, d2)

    def test_import_that_fails_while_processing_counts_a_retry(self):
        m4a = self._audio("note.m4a", ["-c:a", "aac"])
        with mock.patch.object(transcribe, "transcribe", side_effect=RuntimeError("boom")):
            d, m = recording_import.import_recording(
                recording_import.Recording(m4a, title="Charla", project="Acme"), process_now=True
            )
        self.assertEqual((m["state"], m["retries"]), ("error", 1))

    def test_import_that_fails_after_transcribing_counts_no_retry(self):
        m4a = self._audio("note.m4a", ["-c:a", "aac"])
        err = io.StringIO()
        with (
            mock.patch.object(process, "_transcribe_recorded", side_effect=KeyError("text")),
            contextlib.redirect_stderr(err),
        ):
            _, m = recording_import.import_recording(
                recording_import.Recording(m4a, title="Charla", project="Acme"), process_now=True
            )
        self.assertNotIn("retries", m)
        self.assertIn("KeyError: 'text'", err.getvalue())

    def test_import_of_a_missing_file(self):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = cli.main(["import", "/no/existe.webm", "--title", "X", "--project", "P"])
        self.assertEqual(rc, 1)
        self.assertEqual(json.loads(out.getvalue().strip().splitlines()[-1])["state"], "error")

    def test_import_of_a_file_ffmpeg_cannot_read(self):
        bad = os.path.join(self.tmp, "bad.webm")
        with open(bad, "wb") as f:
            f.write(b"x" * 10)
        with self.assertRaisesRegex(RuntimeError, "ffmpeg could not read the audio"):
            recording_import.import_recording(recording_import.Recording(bad, title="X", project="P"))


if __name__ == "__main__":
    unittest.main()
