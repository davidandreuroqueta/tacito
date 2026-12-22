import contextlib
import io
import json
import os
import re
import shutil
import sys
import tempfile
import time
import unittest
from unittest import mock

import support
from live_case import append_audio, read_file, wav_recording

from tacito import (
    audio,
    cli,
    config,
    engines,
    exclusive_lock,
    live,
    live_store,
    live_transcribe,
    llm,
    storage,
    wav_header,
)

PHRASE = {"me": "propongo revisar la portada", "others": "de acuerdo lo vemos mañana"}


class LiveTests(support.IsolatedCase):
    def setUp(self):
        if not os.path.exists(audio.ffmpeg()):
            self.skipTest("no ffmpeg")
        self.tmp = tempfile.mkdtemp(prefix="tacito-live-")
        support.use_config(
            self,
            {
                "me": "Sam",
                "heavy": {"locks": os.path.join(self.tmp, ".locks"), "max": 3, "min_free_memory_pct": 0},
                "voices": {"library": os.path.join(self.tmp, "voces.json")},
                "live": {"chunk_s": 20, "overlap_s": 2, "wait_s": 1},
            },
        )
        self._windows, self._claude_bin = dict(live.LIVE_WINDOWS), llm.claude_bin
        live.LIVE_WINDOWS.update(minute=10.0, five=30.0)
        self.d = os.path.join(self.tmp, "2026-12-01_1700_Seguimiento")
        self._write_meeting()
        self.calls = []
        engines.ENGINES["fake"] = self._fake_engine
        config.current()["engine"] = "fake"
        self.received = os.path.join(self.tmp, "claude-received.txt")
        self.claude = os.path.join(self.tmp, "claude")
        self._fake_claude("- Habláis de la nueva web — y de acme data\n— Dan revisa el lanzamiento (10–12 h)\n", 0)
        llm.claude_bin = lambda: self.claude

    def _write_meeting(self):
        os.makedirs(self.d)
        wav_recording(os.path.join(self.d, "me.wav"), 80, freq=440)
        wav_recording(os.path.join(self.d, "others.wav"), 80, freq=660)
        storage.save_meta(
            self.d,
            {"title": "Seguimiento", "state": "recording", "app": "Teams", "participants": ["Sam Taylor", "Dan Novak"]},
        )
        with open(os.path.join(self.d, "notes.md"), "w", encoding="utf-8") as f:
            f.write("- preguntar por el lanzamiento de la web\n![](capturas/001.png)\n")

    def _fake_engine(self, wav16, tmp):
        pista = "me" if "me16" in wav16 else "others"
        s = int(re.search(r"16-(\d+)\.wav$", wav16).group(1)) / 1000
        dur = audio.wav_duration(wav16)
        self.calls.append((pista, round(s, 2), round(s + dur, 2)))
        segs, k = [], int(s // 5)
        while k * 5 + 1 <= s + dur:
            a = k * 5
            if a >= s:
                segs.append({"start": a - s, "end": min(a + 2, s + dur) - s, "text": f"{PHRASE[pista]} {a}"})
            k += 1
        return segs, "falso"

    def _fake_claude(self, output, code):
        with open(self.claude, "w", encoding="utf-8") as f:
            f.write(
                f"#!{sys.executable}\nimport sys\n"
                f"open({self.received!r}, 'w').write(repr(sys.argv) + '\\n' + sys.stdin.read())\n"
                f"sys.stdout.write({output!r})\nsys.exit({code})\n"
            )
        os.chmod(self.claude, 0o755)

    def tearDown(self):
        live.LIVE_WINDOWS.clear()
        live.LIVE_WINDOWS.update(self._windows)
        llm.claude_bin = self._claude_bin
        engines.ENGINES.pop("falso", None)
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _cli(self, *args):
        import io
        from contextlib import redirect_stdout

        out = io.StringIO()
        with redirect_stdout(out):
            rc = cli.main(["live", self.d, *args])
        lines = out.getvalue().strip().splitlines()
        self.assertEqual(len(lines), 1, out.getvalue())
        return rc, json.loads(lines[0])

    def test_wav_with_unclosed_header(self):
        yo = os.path.join(self.d, "me.wav")
        before = read_file(yo, binary=True)
        info = wav_header.wav_in_progress(yo)
        self.assertEqual((info.sample_rate, info.pcm, info.start), (48000, "s16le", 12 + 8 + 28 + 8 + 16 + 8 + 100 + 8))
        self.assertAlmostEqual(info.duration, 80.0, places=2)
        self.assertEqual(audio.wav_duration(yo), 0.0)
        dst = os.path.join(self.tmp, "trozo16.wav")
        self.assertAlmostEqual(audio.cut_16k(yo, (70.0, 95.0), dst=dst), 10.0, places=2)
        self.assertAlmostEqual(audio.wav_duration(dst), 10.0, places=1)
        self.assertGreater(audio.mean_volume(dst), -30)
        self.assertEqual(read_file(yo, binary=True), before)
        closed_wav = os.path.join(self.tmp, "closed_wav.wav")
        wav_recording(closed_wav, 3, closed=True)
        with open(closed_wav, "ab") as f:
            f.write(b"LIST" + (4).to_bytes(4, "little") + b"INFO")
        self.assertAlmostEqual(wav_header.wav_in_progress(closed_wav).duration, 3.0, places=3)
        with open(os.path.join(self.tmp, "no.wav"), "wb") as f:
            f.write(b"esto no es un wav")
        self.assertIsNone(wav_header.wav_in_progress(os.path.join(self.tmp, "no.wav")))

    def test_incremental_does_not_retranscribe_and_follows_growth(self):
        rc, r = self._cli("--transcribe")
        self.assertEqual((rc, r["ok"], r["busy"]), (0, True, False))
        self.assertEqual((r["at_s"], r["covered_until"]), (80.0, 80.0))
        self.assertEqual(sorted({s for _, s, _ in self.calls}), [0.0, 18.0, 38.0, 58.0])
        state = read_file(os.path.join(self.d, "live", "state.json"), as_json=True)
        self.assertEqual((state["me"], state["others"], state["covered"]), (80.0, 80.0, [[0.0, 80.0]]))
        n = len(self.calls)
        rc, r = self._cli("--transcribe")
        self.assertEqual((len(self.calls), r["transcribed"]), (n, 0.0))
        for p in ("me", "others"):
            append_audio(os.path.join(self.d, f"{p}.wav"), 15)
        rc, r = self._cli("--transcribe")
        self.assertEqual(self.calls[n:], [("me", 78.0, 95.0), ("others", 78.0, 95.0)])
        segments = live_store.read_segments(self.d)
        for p in ("me", "others"):
            t0s = [t["start"] for t in segments if t["speaker"] == p]
            self.assertEqual(t0s, [float(x) for x in range(0, 95, 5)])

    def test_minute_window_is_loose_then_filled(self):
        rc, r = self._cli("--mode", "minute")
        self.assertEqual(rc, 0, r)
        self.assertEqual(self.calls, [("me", 68.0, 80.0), ("others", 68.0, 80.0)])
        state = read_file(os.path.join(self.d, "live", "state.json"), as_json=True)
        self.assertEqual((state["me"], state["covered"]), (0.0, [[70.0, 80.0]]))
        received_text = read_file(self.received)
        self.assertIn("TRANSCRIPT (last 10 s)", received_text)
        self.assertNotIn("portada 60", received_text)
        self.assertIn("portada 70", received_text)
        self.calls.clear()
        self._cli("--transcribe")
        self.assertEqual(
            sorted({(s, b) for _, s, b in self.calls}), [(0.0, 20.0), (18.0, 40.0), (38.0, 60.0), (58.0, 70.0)]
        )
        state = read_file(os.path.join(self.d, "live", "state.json"), as_json=True)
        self.assertEqual((state["me"], state["covered"]), (80.0, [[0.0, 80.0]]))
        t0s = [t["start"] for t in live_store.read_segments(self.d) if t["speaker"] == "me"]
        self.assertEqual(t0s, [float(x) for x in range(0, 80, 5)])
        self.calls.clear()
        rc, r = self._cli("--mode", "five")
        self.assertEqual((rc, self.calls), (0, []))

    def test_window_next_to_the_cursor_transcribes_contiguously(self):
        live_transcribe.catch_up(self.d, 0, 45)
        self._cli("--mode", "five")
        self.assertEqual(read_file(os.path.join(self.d, "live", "state.json"), as_json=True)["covered"], [[0.0, 80.0]])

    def test_query_json_answers_and_context(self):
        rc, r = self._cli("--mode", "summary")
        self.assertEqual(rc, 0, r)
        self.assertEqual(set(r), {"ok", "mode", "question", "answer", "at_s", "time", "covered_until", "seconds"})
        self.assertEqual(
            (r["ok"], r["mode"], r["question"], r["at_s"], r["covered_until"]), (True, "summary", None, 80.0, 80.0)
        )
        self.assertRegex(r["time"], r"^\d\d:\d\d$")
        self.assertNotIn("—", r["answer"])
        self.assertNotIn("–", r["answer"])
        self.assertEqual(
            r["answer"], "- Habláis de la nueva web, y de acme data\n- Dan revisa el lanzamiento (10-12 h)"
        )
        received_text = read_file(self.received)
        self.assertIn("'--model', 'haiku'", received_text)
        self.assertIn("Dan Novak: de acuerdo lo vemos mañana 0", received_text)
        self.assertIn("Sam: propongo revisar la portada 0", received_text)
        self.assertIn("preguntar por el lanzamiento de la web", received_text)
        self.assertIn("[screenshot]", received_text)
        rc, r2 = self._cli("--mode", "free", "--question", "¿Quién -n revisa --json el lanzamiento?")
        self.assertEqual((rc, r2["question"]), (0, "¿Quién -n revisa --json el lanzamiento?"))
        self.assertIn("QUESTION FROM SAM: ¿Quién -n revisa --json el lanzamiento?", read_file(self.received))
        with mock.patch.object(sys, "stdin", io.StringIO("¿Y el alojamiento?")):
            rc, r3 = self._cli("--mode", "free", "--question", "-")
        self.assertEqual((rc, r3["question"]), (0, "¿Y el alojamiento?"))
        lines = read_file(os.path.join(self.d, "live", "answers.jsonl")).splitlines()
        self.assertEqual([json.loads(x)["mode"] for x in lines], ["summary", "free", "free"])
        self.assertEqual(json.loads(lines[0]), r)

    def _write_legacy_folder(self):
        legacy_dir = os.path.join(self.d, "vivo")
        os.makedirs(legacy_dir)
        with open(os.path.join(legacy_dir, "tramos.jsonl"), "w", encoding="utf-8") as f:
            f.write(json.dumps({"quien": "Otros", "t0": 1, "t1": 2, "texto": "x"}) + "\n")
        return legacy_dir

    def test_live_dir_reuses_legacy_folder(self):
        legacy_dir = self._write_legacy_folder()
        self.assertEqual(live_store.live_dir(self.d), legacy_dir)
        live_transcribe.catch_up(self.d, 0, 20)
        self.assertFalse(os.path.exists(os.path.join(self.d, "live")))
        self.assertTrue(os.path.exists(os.path.join(legacy_dir, "state.json")))
        self.assertEqual(read_file(os.path.join(legacy_dir, "state.json"), as_json=True)["covered"], [[0.0, 20.0]])

    def test_live_dir_is_new_without_legacy_folder(self):
        self.assertEqual(live_store.live_dir(self.d), os.path.join(self.d, "live"))
        self.assertFalse(os.path.exists(os.path.join(self.d, "vivo")))

    def test_read_segments_from_legacy_lines(self):
        self._write_legacy_folder()
        self.assertEqual(live_store.read_segments(self.d), [{"speaker": "others", "start": 1, "end": 2, "text": "x"}])

    def test_read_state_from_legacy_file(self):
        legacy_dir = self._write_legacy_folder()
        with open(os.path.join(legacy_dir, "estado.json"), "w", encoding="utf-8") as f:
            json.dump({"yo": 30.0, "otros": 30.0, "cubiertos": [[0.0, 30.0]], "actualizado": "2026-12-01T10:00:00"}, f)
        self.assertEqual(live_store.read_covered(self.d), [[0.0, 30.0]])

    def test_mixed_legacy_and_new_lines_in_one_file(self):
        legacy_dir = self._write_legacy_folder()
        with open(os.path.join(legacy_dir, "tramos.jsonl"), "a", encoding="utf-8") as f:
            f.write(json.dumps({"start": 0.5, "end": 1.0, "speaker": "me", "text": "y"}) + "\n")
            f.write('{"quien": "Yo", "t0": 3, "t1"')
        self.assertEqual(
            [(s["start"], s["speaker"]) for s in live_store.read_segments(self.d)], [(0.5, "me"), (1, "others")]
        )

    def test_live_prompts_are_english(self):
        segments = [{"start": 0.0, "end": 2.0, "speaker": "others", "text": "hello"}]
        config.current()["language"] = "en"
        for mode in live.Mode:
            ask = live.Ask(mode, "q?")
            system, body = live.live_context(self.d, ask, meta={"title": "Seguimiento"}, segments=segments, end=10.0)
            self.assertIn("Answer ONLY in English", system)
            self.assertIn("MEETING: Seguimiento", body)
            self.assertNotRegex(system + body, "Responde|REUNIÓN|TRANSCRIPCIÓN")
        config.current()["language"] = "es"
        system, _ = live.live_context(self.d, live.Ask(live.Mode.SUMMARY), meta={}, segments=segments, end=10.0)
        self.assertIn("Answer ONLY in Spanish", system)

    def test_echo_of_my_track_is_removed(self):
        def echo(wav16, tmp):
            return [
                {"start": 1.0, "end": 4.0, "text": "la versión nueva de la portada sale en cuatro semanas"}
            ], "falso"

        engines.ENGINES["fake"] = echo
        live_transcribe.catch_up(self.d, 0, 20)
        self.assertEqual([t["speaker"] for t in live_store.read_segments(self.d)], ["others"])

    def test_live_rejects_old_mode_names(self):
        for old in ("resumen", "minuto", "cinco", "preguntas", "libre"):
            with self.subTest(mode=old):
                rc, r = self._cli("--mode", old)
                self.assertEqual((rc, r["ok"]), (1, False))
                self.assertIn("unknown mode", r["error"])

    def test_live_rejects_old_option_names(self):
        for old in ("--transcribir", "--tramos", "--modo"):
            with self.subTest(option=old):
                out, err = io.StringIO(), io.StringIO()
                with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                    rc = cli.main(["live", self.d, old])
                self.assertEqual((rc, out.getvalue()), (2, ""))
                self.assertIn(f"unknown option '{old}' (renamed to ", err.getvalue())

    def test_errors_as_json(self):
        rc, r = self._cli("--mode", "free")
        self.assertEqual((rc, r["ok"]), (1, False))
        self.assertIn("--question", r["error"])
        rc, r = self._cli("--mode", "chiste")
        self.assertEqual((rc, r["ok"]), (1, False))
        self._fake_claude("se acabó el saldo", 1)
        rc, r = self._cli("--mode", "summary")
        self.assertEqual((rc, r["ok"]), (1, False))
        self.assertIn("The model failed", r["error"])
        self.assertFalse(os.path.exists(os.path.join(self.d, "live", "answers.jsonl")))
        import io
        from contextlib import redirect_stdout

        out = io.StringIO()
        with redirect_stdout(out):
            rc = cli.main(["live", os.path.join(self.tmp, "missing"), "--transcribe"])
        self.assertEqual((rc, json.loads(out.getvalue())["ok"]), (1, False))

    def test_with_another_process_transcribing_answers_with_what_exists(self):
        live_transcribe.catch_up(self.d, 0, 40)
        self.calls.clear()
        dv = os.path.join(self.d, "live")
        with open(os.path.join(dv, ".lock"), "a+") as other:
            self.assertTrue(exclusive_lock.acquire(other, blocking=False))
            rc, r = self._cli("--transcribe")
            self.assertEqual((rc, r["busy"]), (0, True))
            rc, r = self._cli("--mode", "summary")
            self.assertEqual((rc, r["covered_until"], r["at_s"]), (0, 40.0, 80.0))
            self.assertEqual(self.calls, [])
            self.assertFalse(os.path.exists(os.path.join(dv, ".query")))
        self.assertIn("portada 35", read_file(self.received))

    def test_background_yields_to_a_waiting_query(self):
        dv = os.path.join(self.d, "live")
        os.makedirs(dv)
        open(os.path.join(dv, ".query"), "w").close()
        info = live_transcribe.catch_up(self.d)
        self.assertEqual(info.covered_until, 20.0)
        os.utime(os.path.join(dv, ".query"), (0, 0))
        self.assertEqual(live_transcribe.catch_up(self.d).covered_until, 80.0)

    def test_does_not_resurrect_a_deleted_folder(self):
        shutil.rmtree(self.d)
        with self.assertRaises(RuntimeError):
            live_store.live_dir(self.d)
        self.assertFalse(os.path.exists(self.d))

    def test_sigterm_releases_the_semaphore_slot(self):
        import signal as _signal

        locks = os.path.join(self.tmp, ".locks")
        seen = []

        def muere(wav16, tmp):
            seen.append(sorted(x for x in os.listdir(locks) if not x.startswith(".")))
            _signal.raise_signal(_signal.SIGTERM)
            return [], "falso"

        engines.ENGINES["fake"] = muere
        previous = _signal.getsignal(_signal.SIGTERM)
        import io
        from contextlib import redirect_stdout

        out = io.StringIO()
        with redirect_stdout(out):
            rc = cli.main(["live", self.d, "--transcribe"])
        self.assertEqual(rc, 143)
        self.assertEqual(json.loads(out.getvalue()), {"ok": False, "error": "cancelled"})
        self.assertEqual(seen, [[f"slot-live-{os.getpid()}"]])
        self.assertEqual([x for x in os.listdir(locks) if not x.startswith(".")], [])
        self.assertIs(_signal.getsignal(_signal.SIGTERM), previous)

    def test_deadline_starts_no_new_chunks(self):
        info = live_transcribe.catch_up(self.d, budget=live_transcribe.Budget(deadline=time.time() - 1))
        self.assertEqual((info.transcribed, self.calls), (0.0, []))
        rc, r = self._cli("--transcribe")
        self.assertEqual((rc, r["covered_until"]), (0, 80.0))

    def test_engine_failure_raises_in_background_but_a_query_answers_with_what_exists(self):
        def broken(wav16, tmp):
            raise RuntimeError("engine crashed")

        engines.ENGINES["fake"] = broken
        with self.assertRaisesRegex(RuntimeError, "engine crashed"):
            live_transcribe.catch_up(self.d)
        query = live_transcribe.Budget(deadline=time.time() + 60, query=True)
        info = live_transcribe.catch_up(self.d, budget=query)
        self.assertEqual((info.busy, info.transcribed, info.covered_until), (False, 0.0, 0.0))

    def test_gaps_and_union(self):
        self.assertEqual(live_store.merge_intervals([[50, 60], [0, 20], [20, 30]]), [[0.0, 30.0], [50.0, 60.0]])
        self.assertEqual(live_store.gaps(0, 100, [[0, 30], [50, 60]]), [(30.0, 50.0), (60.0, 100)])
        self.assertEqual(live_store.contiguous_end([[50, 60]]), 0.0)


if __name__ == "__main__":
    unittest.main()
