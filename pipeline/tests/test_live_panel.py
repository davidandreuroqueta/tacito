import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout

import support
from live_case import read_file, wav_recording

from tacito import audio, cli, config, engines, live_panel, llm, storage

PANEL_REPLY = {
    "decisions": [{"text": "Se prioriza la nueva portada — de la web", "minute": "00:00:12"}],
    "tasks": [{"text": "Pedir presupuesto", "owner": "Dan", "minute": 5}, {"text": "", "owner": "nadie", "minute": 1}],
    "questions": [{"text": "¿Quién paga la descarga?", "minute": "99:00:00"}],
}


class Base(support.IsolatedCase):
    def setUp(self):
        if not os.path.exists(audio.ffmpeg()):
            self.skipTest("no ffmpeg")
        self.tmp = tempfile.mkdtemp(prefix="tacito-live-panel-")
        support.use_config(
            self,
            {
                "heavy": {"locks": os.path.join(self.tmp, ".locks"), "max": 3, "min_free_memory_pct": 0},
                "voices": {"library": os.path.join(self.tmp, "voces.json")},
                "live": {"chunk_s": 20, "overlap_s": 2, "wait_s": 1, "names": ["Sam", "Taylor"]},
            },
        )
        self.d = os.path.join(self.tmp, "2026-12-02_1000_Roadmap")
        os.makedirs(self.d)
        storage.save_meta(self.d, {"title": "Roadmap", "state": "recording"})
        self.texts = {"me": "vale lo miro", "others": "seguimos con el punto"}
        self._claude_bin = llm.claude_bin

        def fake_engine(wav16, tmp):
            pista = "me" if "me16" in wav16 else "others"
            return [{"start": 3.0, "end": 5.0, "text": self.texts[pista]}], "falso"

        engines.ENGINES["fake"] = fake_engine
        config.current()["engine"] = "fake"
        self.received = os.path.join(self.tmp, "claude-recibido.txt")
        self.claude = os.path.join(self.tmp, "claude")
        self._fake_claude(json.dumps(PANEL_REPLY, ensure_ascii=False), 0)
        llm.claude_bin = lambda: self.claude

    def tearDown(self):
        llm.claude_bin = self._claude_bin
        engines.ENGINES.pop("fake", None)
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _fake_claude(self, output, code):
        with open(self.claude, "w", encoding="utf-8") as f:
            f.write(
                f"#!{sys.executable}\nimport sys\n"
                f"open({self.received!r}, 'a').write(sys.stdin.read() + '\\n=====\\n')\n"
                f"sys.stdout.write({output!r})\nsys.exit({code})\n"
            )
        os.chmod(self.claude, 0o755)

    def _audio(self, seconds):
        for p, freq in (("me", 440), ("others", 660)):
            wav_recording(os.path.join(self.d, f"{p}.wav"), seconds, freq=freq)

    def _segments(self, segments, cursor):
        os.makedirs(os.path.join(self.d, "live"), exist_ok=True)
        with open(os.path.join(self.d, "live", "segments.jsonl"), "w", encoding="utf-8") as f:
            f.writelines(json.dumps(t, ensure_ascii=False) + "\n" for t in segments)
        with open(os.path.join(self.d, "live", "state.json"), "w", encoding="utf-8") as f:
            json.dump({"covered": [[0.0, cursor]]}, f)

    def _cli(self, *args):
        out = io.StringIO()
        with redirect_stdout(out):
            rc = cli.main(["live", self.d, *args])
        lines = out.getvalue().strip().splitlines()
        self.assertEqual(len(lines), 1, out.getvalue())
        return rc, json.loads(lines[0])


class Segments(Base):
    def test_returns_the_transcribed_segments_since_a_second_without_transcribing(self):
        self._segments(
            [
                {"start": 30.0, "end": 32.0, "speaker": "others", "text": "b"},
                {"start": 3.0, "end": 5.0, "speaker": "me", "text": "a"},
            ],
            40.0,
        )
        rc, r = self._cli("--segments")
        self.assertEqual((rc, r["ok"], r["covered_until"]), (0, True, 40.0))
        self.assertEqual(
            r["segments"],
            [
                {"speaker": "me", "start": 3.0, "end": 5.0, "text": "a"},
                {"speaker": "others", "start": 30.0, "end": 32.0, "text": "b"},
            ],
        )
        rc, r = self._cli("--segments", "--since", "10")
        self.assertEqual([t["text"] for t in r["segments"]], ["b"])

    def test_module_entry_finds_live_panel(self):
        self._segments([{"start": 3.0, "end": 5.0, "speaker": "me", "text": "a"}], 10.0)
        r = subprocess.run(
            [sys.executable, "-I", "-m", "tacito", "live", self.d, "--segments"],
            capture_output=True,
            text=True,
            timeout=60,
            cwd=self.tmp,
        )
        self.assertEqual((r.returncode, json.loads(r.stdout)["segments"][0]["text"]), (0, "a"), r.stdout + r.stderr)

    def test_invalid_since_or_without_segments_is_a_usage_error(self):
        rc, r = self._cli("--segments", "--since", "ayer")
        self.assertEqual((rc, r["ok"]), (1, False))
        rc, r = self._cli("--cards", "--since", "3")
        self.assertIn("usage", r["error"])
        rc, r = self._cli("--segments", "--mode", "panel")
        self.assertIn("usage", r["error"])


class Mentions(Base):
    def test_name_and_question_to_me_only_from_others(self):
        self.assertEqual(live_panel.mention_reason("Bienvenido, SAM. Hasta luego.", ["Sam"]), "name")
        self.assertIsNone(live_panel.mention_reason("lo de Samson", ["Sam"]))
        self.assertEqual(live_panel.mention_reason("¿Tú qué opinas del lanzamiento?", ["Sam"]), "question")
        self.assertIsNone(live_panel.mention_reason("tu web va bien", ["Sam"]))
        self._segments(
            [
                {"start": 1.0, "end": 2.0, "speaker": "me", "text": "soy Sam"},
                {"start": 5.0, "end": 7.0, "speaker": "others", "text": "que me corrija Taylor"},
            ],
            10.0,
        )
        self.assertEqual(
            live_panel.record_mentions(self.d), [{"at_s": 5.0, "text": "que me corrija Taylor", "reason": "name"}]
        )
        self.assertEqual(live_panel.record_mentions(self.d), [])
        self.assertEqual(len(read_file(os.path.join(self.d, "live", "mentions.jsonl")).splitlines()), 1)

    def test_legacy_mentions_file_is_not_repeated(self):
        legacy_dir = os.path.join(self.d, "vivo")
        os.makedirs(legacy_dir)
        with open(os.path.join(legacy_dir, "menciones.jsonl"), "w", encoding="utf-8") as f:
            f.write(json.dumps({"minuto": 5.0, "texto": "que me corrija Taylor", "motivo": "nombre"}) + "\n")
        with open(os.path.join(legacy_dir, "tramos.jsonl"), "w", encoding="utf-8") as f:
            f.write(json.dumps({"quien": "Otros", "t0": 5.0, "t1": 7.0, "texto": "que me corrija Taylor"}) + "\n")
        self.assertEqual(live_panel.record_mentions(self.d), [])
        self.assertFalse(os.path.exists(os.path.join(self.d, "live")))

    def test_transcribe_returns_new_mentions_once(self):
        self._audio(30)
        self.texts["others"] = "¿Sam, te parece bien?"
        rc, r = self._cli("--transcribe")
        self.assertEqual((rc, r["covered_until"]), (0, 30.0))
        self.assertEqual([m["at_s"] for m in r["new_mentions"]], [3.0, 21.0])
        rc, r = self._cli("--transcribe")
        self.assertEqual(r["new_mentions"], [])


class Panel(Base):
    def test_incremental_sends_only_the_delta_and_without_delta_does_not_call(self):
        self._audio(30)
        rc, r = self._cli("--mode", "panel")
        self.assertEqual((rc, r["ok"], r["new"], r["covered_until"]), (0, True, True, 30.0), r)
        self.assertEqual(r["decisions"], [{"text": "Se prioriza la nueva portada, de la web", "at_s": 12}])
        self.assertEqual(r["tasks"], [{"text": "Pedir presupuesto", "at_s": 5, "owner": "Dan"}])
        self.assertEqual(r["questions"], [{"text": "¿Quién paga la descarga?", "at_s": None}])
        self.assertEqual(read_file(os.path.join(self.d, "live", "panel.json"), as_json=True)["covered_until"], 30.0)
        primera = read_file(self.received)
        self.assertIn("NEW TRANSCRIPT (since 00:00:00)", primera)
        rc, r = self._cli("--mode", "panel")
        self.assertEqual((r["new"], r["tasks"][0]["text"]), (False, "Pedir presupuesto"))
        self.assertEqual(read_file(self.received), primera)
        for p in ("me", "others"):
            wav_recording(os.path.join(self.d, f"{p}.wav"), 50)
        self.texts["others"] = "cerramos el contrato"
        rc, r = self._cli("--mode", "panel")
        segunda = read_file(self.received)[len(primera) :]
        self.assertIn('"Pedir presupuesto"', segunda)
        self.assertIn('"minute": "00:00:05"', segunda)
        self.assertNotIn('"at_s"', segunda)
        self.assertIn("cerramos el contrato", segunda)
        self.assertNotIn("seguimos con el punto", segunda)
        self.assertEqual(r["covered_until"], 50.0)

    def test_panel_prompt_is_english_and_names_the_language(self):
        self._audio(30)
        self._cli("--mode", "panel")
        sent = read_file(self.received)
        self.assertIn("PREVIOUS PANEL:", sent)
        self.assertNotIn("PANEL ANTERIOR", sent)
        self.assertIn(
            "Write every piece of prose in {language}".format(language="English"),
            live_panel.PANEL_PROMPT.format(me="x", others="y", language="English"),
        )
        for key in ("decisions", "tasks", "questions", "text", "owner", "minute"):
            self.assertIn(f'"{key}"', live_panel.PANEL_PROMPT)

    def test_legacy_panel_file_is_read(self):
        legacy_dir = os.path.join(self.d, "vivo")
        os.makedirs(legacy_dir)
        with open(os.path.join(legacy_dir, "panel.json"), "w", encoding="utf-8") as f:
            json.dump(
                {
                    "decisiones": [{"texto": "a", "minuto": 3}],
                    "tareas": [{"texto": "b", "responsable": "Dan", "minuto": 4}],
                    "preguntas": [],
                    "cubre_hasta": 12.0,
                },
                f,
            )
        panel = live_panel.read_panel(self.d)
        self.assertEqual(panel["decisions"], [{"text": "a", "at_s": 3}])
        self.assertEqual(panel["tasks"], [{"text": "b", "owner": "Dan", "at_s": 4}])
        self.assertEqual(panel["covered_until"], 12.0)

    def test_if_the_model_fails_the_panel_does_not_change(self):
        self._audio(30)
        self._fake_claude("sin saldo", 1)
        rc, r = self._cli("--mode", "panel")
        self.assertEqual((rc, r["ok"]), (1, False))
        self.assertFalse(os.path.exists(os.path.join(self.d, "live", "panel.json")))
        self.assertEqual(live_panel.read_panel(self.d)["covered_until"], 0.0)


if __name__ == "__main__":
    unittest.main()
