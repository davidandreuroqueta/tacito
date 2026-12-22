import ast
import json
import os
import re
import sys
import unittest

from after_case import AfterCase

from tacito import after, after_template, config, process, storage, summary


class AfterTests(AfterCase):
    def test_choose_template(self):
        m = dict(self.meta)
        self.assertEqual(after_template.choose_template(m), "client")
        self.assertEqual(after_template.choose_template(dict(m, template="one-on-one")), "one-on-one")
        self.assertEqual(after_template.choose_template(dict(m, template="inventada")), "client")
        self.assertEqual(after_template.choose_template(dict(m, title="Comité de producto")), "committee")
        internal = {
            "participants": ["Sam Taylor", "Dan"],
            "event": {"attendees": [{"name": "Dan", "email": "dan@acme.example"}]},
        }
        self.assertEqual(after_template.choose_template(internal), "one-on-one")
        self.assertEqual(after_template.choose_template({"participants": ["a", "b", "c"]}), "internal")
        self.assertEqual(after_template.choose_template({"voices": ["Persona 1"]}), "one-on-one")
        self.assertEqual(
            after_template.choose_template({"participants": ["Sam", "x@outside.example", "y@outside.example"]}),
            "client",
        )
        config.current()["internal_domains"] = []
        self.assertEqual(after_template.choose_template(m), "internal")
        for name in after_template.TEMPLATES:
            self.assertTrue(after_template.read_template(name).startswith("# "))

    def test_after_authorship_minutes_tasks_and_goals(self):
        rc, r = self._run("after", self.d)
        self.assertEqual((rc, r["ok"], r["template"], r["tasks"]), (0, True, "client", 2))
        doc = self._summary()
        self.assertEqual(doc["template"], "client")
        section = doc["sections"][0]
        self.assertEqual(section["title"], "Estado")
        self.assertEqual(section["points"][0], {"text": "web nueva", "author": "notes", "at_s": 30})
        self.assertEqual(section["points"][1]["author"], "ai")
        self.assertEqual(section["points"][1]["at_s"], 12)
        self.assertNotIn("—", section["points"][1]["text"])
        self.assertIsNone(section["points"][2]["at_s"])
        self.assertEqual(len(section["points"]), 3)
        self.assertEqual([s["title"] for s in doc["sections"]], ["Estado", "Otras notas"])
        self.assertEqual(
            doc["sections"][1]["points"],
            [
                {"text": "Temas", "author": "notes", "at_s": None},
                {"text": "preguntar por el dominio", "author": "notes", "at_s": None},
            ],
        )
        self.assertEqual(
            doc["tasks"][0],
            {
                "id": 1,
                "text": "Revisar la portada",
                "owner": "Dan",
                "due": "2026-12-05",
                "at_s": 40,
                "done": False,
                "links": {},
            },
        )
        self.assertEqual((doc["tasks"][1]["due"], doc["tasks"][1]["at_s"]), (None, None))
        self.assertEqual(doc["untouched_goals"], ["Fijar la próxima demo"])
        with open(self.received, encoding="utf-8") as f:
            received = f.read()
        self.assertIn("'--model', 'haiku'", received)
        self.assertIn("3. web nueva", received)
        self.assertIn("1. Cerrar la fecha", received)
        self.assertIn("## Questions and objections", received)
        self.assertNotIn("capturas/001.png", received)
        self.assertTrue(os.path.exists(os.path.join(self.d, "summary.json")))

    def test_regenerate_keeps_done_and_links(self):
        self._run("after", self.d)
        doc = self._summary()
        doc["tasks"][0].update(done=True, links={"linear": {"ref": "ACME-7", "url": "https://linear.app/x/ACME-7"}})
        doc["tasks"].append(
            {"id": 3, "text": "Tarea que ya no sale", "done": False, "links": {"tracker": {"ref": "T-8", "url": None}}}
        )
        after.save_summary(self.d, doc)
        self._run("after", self.d)
        tasks = self._summary()["tasks"]
        self.assertEqual((tasks[0]["done"], tasks[0]["links"]["linear"]["ref"]), (True, "ACME-7"))
        self.assertEqual([t["id"] for t in tasks], [1, 2, 3])
        self.assertEqual(tasks[2]["links"], {"tracker": {"ref": "T-8", "url": None}})

    def test_regenerate_keeps_legacy_link(self):
        self._run("after", self.d)
        doc = self._summary()
        doc["tasks"][0].pop("links")
        doc["tasks"][0].update(linear="ACME-7", linear_url="https://linear.app/x/ACME-7")
        doc["tasks"].append({"id": 3, "text": "Tarea que ya no sale", "done": False, "linear": "ACME-8"})
        after.save_summary(self.d, doc)
        self._run("after", self.d)
        tasks = self._summary()["tasks"]
        self.assertEqual(tasks[0]["links"], {"linear": {"ref": "ACME-7", "url": "https://linear.app/x/ACME-7"}})
        self.assertEqual(tasks[2]["links"], {"linear": {"ref": "ACME-8"}})
        for t in tasks:
            self.assertNotIn("linear", t)
            self.assertNotIn("linear_url", t)

    def _legacy_summary(self):
        legacy_doc = {
            "plantilla": "cliente",
            "secciones": [{"titulo": "Estado", "puntos": []}],
            "tareas": [
                {
                    "id": 1,
                    "texto": "Revisar la portada",
                    "responsable": "Dan",
                    "fecha": None,
                    "minuto": 40,
                    "hecha": False,
                    "linear": "ACME-7",
                    "linear_url": "https://linear.app/x/ACME-7",
                },
                {"id": 2, "texto": "Mandar la presentación", "hecha": False},
            ],
            "objetivos_sin_tocar": [],
            "extra_key": 1,
        }
        with open(os.path.join(self.d, "resumen.json"), "w", encoding="utf-8") as f:
            json.dump(legacy_doc, f)

    def test_mark_task_on_legacy_summary(self):
        self._legacy_summary()
        after.mark_task(self.d, 1, True)
        self.assertFalse(os.path.exists(os.path.join(self.d, "summary.json")))
        with open(os.path.join(self.d, "resumen.json"), encoding="utf-8") as f:
            doc = json.load(f)
        self.assertTrue(doc["tasks"][0]["done"])
        self.assertEqual(doc["tasks"][0]["links"]["linear"]["ref"], "ACME-7")
        self.assertEqual(doc["extra_key"], 1)
        for old in ("tareas", "secciones", "plantilla"):
            self.assertNotIn(old, doc)
        for old in ("linear", "linear_url", "hecha", "texto"):
            self.assertNotIn(old, doc["tasks"][0])

    def test_regenerate_keeps_done_and_links_from_legacy_summary(self):
        self._legacy_summary()
        with open(os.path.join(self.d, "resumen.json"), encoding="utf-8") as f:
            doc = json.load(f)
        doc["tareas"][0]["hecha"] = True
        with open(os.path.join(self.d, "resumen.json"), "w", encoding="utf-8") as f:
            json.dump(doc, f)
        self._run("after", self.d)
        self.assertFalse(os.path.exists(os.path.join(self.d, "summary.json")))
        with open(os.path.join(self.d, "resumen.json"), encoding="utf-8") as f:
            tasks = json.load(f)["tasks"]
        self.assertEqual(tasks[0]["text"], "Revisar la portada")
        self.assertEqual((tasks[0]["done"], tasks[0]["links"]["linear"]["ref"]), (True, "ACME-7"))

    def test_prompts_are_english_and_name_the_language(self):
        process.process(self.d)
        self._run("email", self.d)
        with open(self.received, encoding="utf-8") as f:
            received = f.read()
        systems = [line for line in received.splitlines() if line.startswith("['")]
        self.assertEqual(len(systems), 3)
        for argv in systems:
            system = ast.literal_eval(argv)[ast.literal_eval(argv).index("--system-prompt") + 1]
            self.assertIn("Write every piece of prose in Spanish.", system)
            self.assertIsNone(re.search("[áéíóúñ¿¡]", system), system)

    def test_title_line_accepts_english_and_localized_label(self):
        for line in ("Title: Portada", "Título: Portada"):
            with open(self.claude, "w", encoding="utf-8") as f:
                f.write(
                    f"#!{sys.executable}\nimport sys\nsys.stdin.read()\n"
                    f"sys.stdout.write({line + chr(10) + '- Se revisó la web nueva'!r})\n"
                )
            m = storage.read_meta(self.d)
            m.pop("title_source", None)
            m["title"] = "Teams 10:30"
            m["state"] = "transcribed"
            storage.save_meta(self.d, m)
            summary.summarize(self.d, storage.read_meta(self.d))
            self.assertEqual(storage.read_meta(self.d)["title"], "Portada")

    def test_summary_headings_come_out_in_the_meeting_language(self):
        body = "Title: X\n### According to your notes\n- a\n### Also\n- b"
        with open(self.claude, "w", encoding="utf-8") as f:
            f.write(f"#!{sys.executable}\nimport sys\nsys.stdin.read()\nsys.stdout.write({body!r})\n")
        summary.summarize(self.d, storage.read_meta(self.d))
        with open(os.path.join(self.d, "summary.md"), encoding="utf-8") as f:
            self.assertEqual(f.read(), "### Según tus notas\n- a\n### Además\n- b\n")

    def test_mark_task(self):
        self._run("after", self.d)
        rc, r = self._run("task", self.d, "2", "--done", "true")
        self.assertEqual((rc, r["ok"], r["task"]["id"], r["task"]["done"]), (0, True, 2, True))
        self.assertTrue(self._summary()["tasks"][1]["done"])
        self._run("task", self.d, "2", "--done", "false")
        self.assertFalse(self._summary()["tasks"][1]["done"])
        rc, r = self._run("task", self.d, "9", "--done", "true")
        self.assertEqual((rc, r["ok"]), (1, False))
        rc, r = self._run("task", self.d, "1", "--done", "si")
        self.assertIn("usage", r["error"])
        self.assertEqual([f for f in os.listdir(self.d) if f.endswith(".tmp")], [])

    def test_mark_task_follows_the_text_when_the_tasks_were_renumbered(self):
        self._run("after", self.d)
        first, second = self._summary()["tasks"]
        after.save_summary(self.d, {"tasks": [dict(second, id=1), dict(first, id=2)]})
        rc, r = self._run("task", self.d, "1", "--done", "true", "--text", first["text"])
        self.assertEqual((rc, r["task"]["id"], r["task"]["text"]), (0, 2, first["text"]))
        self.assertEqual([t["done"] for t in self._summary()["tasks"]], [False, True])
        rc, r = self._run("task", self.d, "1", "--done", "true", "--text", "Another task")
        self.assertEqual((rc, r["ok"]), (1, False))
        self.assertEqual([t["done"] for t in self._summary()["tasks"]], [False, True])

    def test_mark_task_prefers_the_id_between_tasks_with_the_same_text(self):
        after.save_summary(self.d, {"tasks": [{"id": i, "text": "Revisar"} for i in (1, 2)]})
        self.assertEqual(after.mark_task(self.d, 2, True, text="Revisar")["id"], 2)

    def test_odd_model_json_does_not_break_process(self):
        odd = json.dumps({"sections": {"title": "x"}, "tasks": 5, "touched_goals": 1})
        with open(self.claude, "w", encoding="utf-8") as f:
            f.write(
                f"#!{sys.executable}\nimport sys\nsys.stdin.read()\n"
                f"sistema = sys.argv[sys.argv.index('--system-prompt') + 1]\n"
                f"sys.stdout.write({odd!r} if 'JSON object' in sistema else 'Título: X\\n- Se revisó la web nueva')\n"
            )
        m = process.process(self.d)
        self.assertEqual(m["state"], "summarized")
        self.assertTrue(os.path.exists(os.path.join(self.tmp, "INDEX.md")))
        doc = self._summary()
        self.assertEqual(doc["tasks"], [])
        self.assertEqual(doc["untouched_goals"], ["Cerrar la fecha", "Fijar la próxima demo"])
        self.assertEqual([s["title"] for s in doc["sections"]], ["Otras notas"])

    def test_internal_domains_default_to_none(self):
        self.assertEqual(config.DEFAULTS["internal_domains"], [])


if __name__ == "__main__":
    unittest.main()
