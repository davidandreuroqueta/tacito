import os
import unittest
from datetime import datetime
from unittest import mock

import support
from after_case import AfterCase

from tacito import config, email_draft, storage


class EmailDraftTests(AfterCase):
    def test_email_uses_the_guide_and_no_dashes(self):
        self._run("after", self.d)
        rc, r = self._run("email", self.d)
        self.assertEqual((rc, r["ok"]), (0, True))
        self.assertEqual(r["subject"], "Seguimiento, lanzamiento")
        self.assertEqual(r["body"], "Buenas Ana,\n\n- Dan revisa la portada (10-12 h).\nUn saludo")
        self.assertEqual(r["to"], ["ana@client.example", "dan@acme.example"])
        with open(os.path.join(self.d, "email.md"), encoding="utf-8") as f:
            self.assertTrue(f.read().startswith("Subject: Seguimiento, lanzamiento\n\nBuenas Ana,"))
        with open(self.received, encoding="utf-8") as f:
            received = f.read()
        for piece in (
            "STYLE GUIDE",
            "Modo REDACTAR",
            "Frases cortas",
            "Revisar la portada · Dan · 2026-12-05",
            "Write every piece of prose in Spanish.",
        ):
            self.assertIn(piece, received)

    def test_no_style_gives_neutral_email(self):
        config.current()["email"]["style"] = None
        self.assertEqual(email_draft.style_guide(), "")
        self._run("after", self.d)
        rc, r = self._run("email", self.d)
        self.assertEqual((rc, r["ok"]), (0, True))
        with open(self.received, encoding="utf-8") as f:
            received = f.read()
        self.assertNotIn("STYLE GUIDE", received)
        self.assertIn("neutral style: clear, brief and friendly", received)

    def test_style_single_file(self):
        path = os.path.join(self.tmp, "mi-estilo.md")
        self._write_style(self.tmp, {"mi-estilo.md": "Tutea siempre\n"})
        config.current()["email"]["style"] = path
        self.assertEqual(email_draft.style_guide(), "### mi-estilo.md\n\nTutea siempre")
        self._run("after", self.d)
        self._run("email", self.d)
        with open(self.received, encoding="utf-8") as f:
            received = f.read()
        self.assertIn("STYLE GUIDE", received)
        self.assertIn("Tutea siempre", received)

    def test_style_folder_skill_first_and_cap(self):
        base = os.path.join(self.tmp, "skill")
        self._write_style(
            base,
            {
                "a.md": "AAA",
                "SKILL.md": "RAIZ",
                "notas/SKILL.md": "ANIDADA",
                "notas/z.md": "ZZZ",
                "notas/dato.txt": "NO",
                "imagen.png": "NO",
            },
        )
        config.current()["email"]["style"] = base
        self.assertEqual(
            email_draft.style_guide(),
            "### SKILL.md\n\nRAIZ\n\n### a.md\n\nAAA\n\n### notas/SKILL.md\n\nANIDADA\n\n### notas/z.md\n\nZZZ",
        )
        self._write_style(base, {"SKILL.md": "x" * 30000, "b.md": "y" * 30000})
        guide = email_draft.style_guide()
        self.assertEqual(len(guide), 40000)
        self.assertTrue(guide.startswith("### SKILL.md\n\n" + "x" * 30000 + "\n\n### a.md\n\nAAA"))

    def test_style_folder_stops_at_the_cap(self):
        base = os.path.join(self.tmp, "skill")
        self._write_style(base, {"SKILL.md": "x" * 100000, "b.md": "BBB", "notas/c.md": "CCC"})
        opened = []
        real = open

        def record_open(path, *args, **kw):
            opened.append(os.path.basename(str(path)))
            return real(path, *args, **kw)

        config.current()["email"]["style"] = base
        with mock.patch("builtins.open", record_open):
            guide = email_draft.style_guide()
        self.assertEqual(guide, "### SKILL.md\n\n" + "x" * (40000 - len("### SKILL.md\n\n")))
        self.assertEqual(opened, ["SKILL.md"])

    @unittest.skipIf(support.IGNORES_PERMISSIONS, "this user reads files without permission")
    def test_style_folder_skips_unreadable_files(self):
        base = os.path.join(self.tmp, "skill")
        self._write_style(base, {"SKILL.md": "RAIZ", "roto.md": "NO", "ok.md": "BIEN"})
        os.chmod(os.path.join(base, "roto.md"), 0)
        config.current()["email"]["style"] = base
        self.assertEqual(email_draft.style_guide(), "### SKILL.md\n\nRAIZ\n\n### ok.md\n\nBIEN")
        os.chmod(os.path.join(base, "SKILL.md"), 0)
        os.chmod(os.path.join(base, "ok.md"), 0)
        with self.assertRaises(RuntimeError) as e:
            email_draft.style_guide()
        self.assertIn("style guide", str(e.exception))

    def test_style_folder_does_not_follow_outside_links(self):
        base = os.path.join(self.tmp, "skill")
        outside = os.path.join(self.tmp, "fuera")
        self._write_style(base, {"SKILL.md": "DENTRO"})
        self._write_style(outside, {"secreto.md": "FUERA"})
        os.symlink(outside, os.path.join(base, "enlace"))
        config.current()["email"]["style"] = base
        self.assertEqual(email_draft.style_guide(), "### SKILL.md\n\nDENTRO")

    def test_style_list_in_order_with_one_cap(self):
        base = os.path.join(self.tmp, "skill")
        self._write_style(
            base,
            {
                "SKILL.md": "RAIZ",
                "perfiles/voz.md": "VOZ",
                "perfiles/correo.md": "CORREO",
                "perfiles/ejemplos/b.md": "EJB",
                "perfiles/ejemplos/a.md": "EJA",
                "otro.md": "NO",
            },
        )
        config.current()["email"]["style"] = [
            os.path.join(base, "SKILL.md"),
            os.path.join(base, "perfiles", "voz.md"),
            os.path.join(base, "perfiles", "correo.md"),
            os.path.join(base, "perfiles", "ejemplos"),
        ]
        self.assertEqual(
            email_draft.style_guide(),
            "### SKILL.md\n\nRAIZ\n\n### voz.md\n\nVOZ\n\n### correo.md\n\nCORREO"
            "\n\n### a.md\n\nEJA\n\n### b.md\n\nEJB",
        )
        self._write_style(base, {"SKILL.md": "x" * 39950})
        guide = email_draft.style_guide()
        self.assertEqual(len(guide), 40000)
        self.assertTrue(guide.endswith("x\n\n### voz.md\n\nVOZ\n\n### correo.md\n\nCO"))

    def test_style_list_with_missing_path(self):
        base = os.path.join(self.tmp, "skill")
        self._write_style(base, {"SKILL.md": "RAIZ"})
        config.current()["email"]["style"] = [os.path.join(base, "SKILL.md"), os.path.join(base, "no-existe.md")]
        with self.assertRaises(RuntimeError) as e:
            email_draft.style_guide()
        self.assertIn("style guide", str(e.exception))

    def test_email_carries_meeting_date_and_today(self):
        self._run("after", self.d)
        email_draft.draft_email(self.d, today=datetime(2026, 12, 9, 8, 0))
        with open(self.received, encoding="utf-8") as f:
            received = f.read()
        self.assertIn("MEETING DATE: 2026-12-02 · TODAY: 2026-12-09", received)
        self.assertIn("count from the MEETING DATE", received)
        m = storage.read_meta(self.d)
        m.pop("start")
        self.assertEqual(email_draft.meeting_date(self.d, m), "2026-12-02")

    def test_email_without_summary_or_guide_fails_in_json(self):
        rc, r = self._run("email", self.d)
        self.assertEqual((rc, r["ok"]), (1, False))
        self._run("after", self.d)
        config.current()["email"]["style"] = os.path.join(self.tmp, "no-existe")
        rc, r = self._run("email", self.d)
        self.assertIn("style guide", r["error"])


if __name__ == "__main__":
    unittest.main()
