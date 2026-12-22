import json
import os
import shutil
import sys
import tempfile

import support

from tacito import (
    cli,
    llm,
    secrets,
    storage,
)

AFTER_REPLY = """```json
{"sections": [
  {"title": "Estado", "points": [
    {"text": "La web nueva sigue en revisión — falta el dato de visitas", "note": 3, "minute": "00:00:12"},
    {"text": "Se habló del lanzamiento trimestral", "note": null, "minute": "05:00:00"},
    {"text": "", "note": null, "minute": null}]},
  {"title": "Temas abiertos", "points": []}],
 "tasks": [
  {"text": "Revisar la portada", "owner": "Dan", "due": "2026-12-05", "minute": "00:00:40"},
  {"text": "Mandar la presentación", "owner": null, "due": "el viernes", "minute": "nada"}],
 "touched_goals": [1]}
```"""

EMAIL_REPLY = "Subject: Seguimiento — lanzamiento\n\nBuenas Ana,\n\n— Dan revisa la portada (10–12 h).\nUn saludo"


class AfterCase(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="tacito-after-")
        self.style = os.path.join(self.tmp, "estilo")
        self._write_style(self.style, {"SKILL.md": "Modo REDACTAR", "notas/tono.md": "Frases cortas"})
        support.use_config(
            self,
            {
                "meetings_dir": self.tmp,
                "me": "Sam",
                "language": "es",
                "internal_domains": ["acme.example"],
                "email": {"style": self.style, "my_email": "yo@acme.example"},
                "voices": {"library": os.path.join(self.tmp, "voces.json")},
            },
        )
        self._claude_bin, self._secret = llm.claude_bin, secrets.secret
        self.claude = os.path.join(self.tmp, "claude")
        self.received = os.path.join(self.tmp, "claude-recibido.txt")
        self._fake_claude(0)
        llm.claude_bin = lambda: self.claude
        secrets.secret = lambda name: f"clave-falsa-{name}"
        self.d = os.path.join(self.tmp, "2026-12-02_1000_Seguimiento")
        os.makedirs(self.d)
        self.meta = {
            "title": "Seguimiento",
            "start": "2026-12-02T10:00:00+01:00",
            "duration_s": 600,
            "state": "transcribed",
            "app": "Teams",
            "participants": ["Sam Taylor", "Ana", "Dan"],
            "event": {
                "attendees": [
                    {"name": "Sam Taylor", "email": "sam.taylor@acme.example"},
                    {"name": "Ana", "email": "Ana@Client.Example"},
                    {"name": "Dan", "email": "dan@acme.example"},
                ]
            },
        }
        storage.save_meta(self.d, self.meta)
        ts = [
            {
                "start": 12.0,
                "end": 20.0,
                "speaker": "Sam",
                "text": "revisamos la web nueva y las visitas " * 3,
            },
            {
                "start": 40.0,
                "end": 50.0,
                "speaker": "Dan",
                "text": "yo me encargo de revisar la portada esta semana " * 3,
            },
        ]
        with open(os.path.join(self.d, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump(ts, f)
        with open(os.path.join(self.d, "notes.md"), "w", encoding="utf-8") as f:
            f.write("# Temas\n- preguntar por el dominio\n- web nueva\n![](capturas/001.png)\n")
        with open(os.path.join(self.d, "notes.json"), "w", encoding="utf-8") as f:
            json.dump({"paragraphs": [{"t": 30.4, "text": "- web nueva"}]}, f)
        with open(os.path.join(self.d, "brief.json"), "w", encoding="utf-8") as f:
            json.dump({"ok": True, "goals": ["Cerrar la fecha", {"text": "Fijar la próxima demo"}]}, f)

    @staticmethod
    def _write_style(base, files):
        for name, content in files.items():
            path = os.path.join(base, name)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w", encoding="utf-8") as f:
                f.write(content)

    def tearDown(self):
        llm.claude_bin, secrets.secret = self._claude_bin, self._secret
        shutil.rmtree(self.tmp, ignore_errors=True)

    def _fake_claude(self, code):
        with open(self.claude, "w", encoding="utf-8") as f:
            f.write(
                f"#!{sys.executable}\nimport sys\n"
                f"sistema = open(sys.argv[sys.argv.index('--system-prompt-file') + 1], encoding='utf-8').read()\n"
                f"open({self.received!r}, 'a').write(repr([*sys.argv, sistema]) + '\\n' + sys.stdin.read() + '\\n')\n"
                f"if 'JSON object' in sistema:\n    sys.stdout.write({AFTER_REPLY!r})\n"
                f"elif 'follow-up email' in sistema:\n    sys.stdout.write({EMAIL_REPLY!r})\n"
                f"else:\n    sys.stdout.write('Título: Seguimiento de la web\\n- Se revisó la web nueva')\n"
                f"sys.exit({code})\n"
            )
        os.chmod(self.claude, 0o755)

    def _run(self, *args):
        import io
        from contextlib import redirect_stdout

        out = io.StringIO()
        with redirect_stdout(out):
            rc = cli.main(list(args))
        lines = out.getvalue().strip().splitlines()
        self.assertEqual(len(lines), 1, out.getvalue())
        return rc, json.loads(lines[0])

    def _summary(self):
        with open(os.path.join(self.d, "summary.json"), encoding="utf-8") as f:
            return json.load(f)
