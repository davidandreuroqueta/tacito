import contextlib
import io
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from dataclasses import dataclass
from datetime import date
from unittest import mock

import support
from test_plugins_manifest import write_plugin

from tacito import (
    brief,
    brief_agenda,
    brief_meetings,
    brief_tasks,
    config,
    index,
    platforms,
)
from tacito.plugins import manifest, state

PYTHON = sys.executable


@dataclass(frozen=True)
class Past:
    name: str
    title: str
    people: list
    summary: str
    tasks: list | None = None


class TemporaryIndex(support.IsolatedCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = os.path.join(self.tmp.name, "meetings")
        os.makedirs(self.root)
        support.use_config(self, {"meetings_dir": self.root, "language": "es"})
        self.index_path = config.index_path()
        self.add_meeting(
            Past(
                "2026-11-20_1000_QA",
                "Validación QA Globex",
                ["Ana Pérez", "Luis Gómez", "Sam Taylor"],
                "- Se corrigieron las URI.\n- Quedó pendiente que Ana confirme los roles.\n- [x] Hecho ya\n",
            )
        )
        self.add_meeting(
            Past(
                "2026-11-25_1000_QA",
                "Seguimiento QA",
                ["ana.perez@client.example", "Luis Gómez"],
                "- Luis enviará el informe el lunes.\n- Todo bien.\n",
                tasks=[
                    {
                        "id": "t1",
                        "text": "Revisar logs",
                        "owner": "Alice Martin",
                        "due": None,
                        "at_s": 3,
                        "done": False,
                        "links": {},
                    },
                    {"id": "t2", "text": "Cerrar", "owner": None, "done": True, "links": {"linear": {"ref": "ABC-1"}}},
                ],
            )
        )
        self.add_meeting(
            Past(
                "2026-11-26_1000_Otra",
                "Comité de diseño",
                ["Alice Martin"],
                "- [ ] Mandar acta\n",
            )
        )
        self.add_meeting(
            Past(
                "2026-12-05_1000_Futura",
                "Validación QA Globex",
                ["Ana Pérez", "Luis Gómez"],
                "- habrá que volver a mirarlo\n",
            )
        )

    def tearDown(self):
        self.tmp.cleanup()

    def add_meeting(self, past):
        name, title, people, summary, tasks = past.name, past.title, past.people, past.summary, past.tasks
        start = f"{name[:10]}T{name[11:13]}:{name[13:15]}:00+01:00"
        d = os.path.join(self.root, name)
        os.makedirs(d)
        with open(os.path.join(d, "meta.json"), "w", encoding="utf-8") as f:
            json.dump({"version": 3, "start": start, "title": title, "participants": people, "state": "summarized"}, f)
        with open(os.path.join(d, "summary.md"), "w", encoding="utf-8") as f:
            f.write(summary)
        with open(os.path.join(d, "transcript.md"), "w", encoding="utf-8") as f:
            f.write(f"# {title}\n\nhablamos de roles y de Entra ID\n")
        with open(os.path.join(d, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump([{"start": 0, "end": 2, "speaker": "Otros", "text": "hablamos de roles y de Entra ID"}], f)
        if tasks is not None:
            with open(os.path.join(d, "summary.json"), "w", encoding="utf-8") as f:
                json.dump({"template": "internal", "sections": [], "tasks": tasks, "untouched_goals": []}, f)
        index.index_one(d)
        return d

    def event(self, title="Revisión QA", people=("ana.perez@client.example", "Luis Gómez", "Sam Taylor")):
        return brief_meetings.Event(title, "2026-12-02T10:00:00+01:00", "2026-12-02T10:30:00+01:00", tuple(people))


class People(support.IsolatedCase):
    def test_email_and_name_match_the_participant(self):
        self.assertTrue(brief_meetings.same_person("ana.perez@client.example", "Ana Pérez"))
        self.assertTrue(brief_meetings.same_person("Juan Pablo Unda", "Unda Orozco Juan Pablo (DIRECCIÓN DE DATOS)"))
        self.assertTrue(brief_meetings.same_person("x@example.com", "X@EXAMPLE.COM"))
        self.assertFalse(brief_meetings.same_person("Ana Pérez", "Ana Gómez"))
        self.assertFalse(brief_meetings.same_person("123@example.com", "Ana"))

    def test_similar_titles_ignore_forwards(self):
        self.assertTrue(brief_meetings.similar_titles("RV: Check in - Globex", "Check in Globex"))
        self.assertFalse(brief_meetings.similar_titles("Comité de diseño", "Seguimiento QA"))


class Tasks(support.IsolatedCase):
    def test_summary_yields_pending_items_and_unchecked_boxes(self):
        summary = (
            "- Se habló del plan.\n- Quedó pendiente el contrato.\n- [ ] Llamar a Juan\n- [x] Pagar\n"
            "- Sam probará en QA.\nTexto suelto pendiente\n"
        )
        self.assertEqual(
            brief_tasks.tasks_in_summary(summary),
            ["Quedó pendiente el contrato.", "Llamar a Juan", "Sam probará en QA."],
        )


class BriefEvent(TemporaryIndex):
    def test_previous_with_the_same_people_and_without_future_ones(self):
        previous = brief_meetings.previous_meetings(brief_meetings.indexed_meetings(self.index_path), self.event())
        self.assertEqual([os.path.basename(r.folder) for r in previous], ["2026-11-25_1000_QA", "2026-11-20_1000_QA"])

    def test_tasks_json_is_the_fallback_without_summary_json(self):
        d = self.add_meeting(Past("2026-11-28_1000_Alt", "Alternativa", ["Eva"], "- habrá que A\n"))
        with open(os.path.join(d, "tareas.json"), "w", encoding="utf-8") as f:
            json.dump({"tareas": [{"texto": "B", "hecha": False}, {"texto": "C", "hecha": True}]}, f)
        r = [x for x in brief_meetings.indexed_meetings(self.index_path) if x.title == "Alternativa"][0]
        self.assertEqual([t["text"] for t in brief_tasks.tasks_of(r)], ["B"])

    def test_open_tasks_from_legacy_and_new_summaries(self):
        d = self.add_meeting(Past("2026-11-29_1000_Old", "Antigua", ["Eva"], "- nada\n"))
        with open(os.path.join(d, "resumen.json"), "w", encoding="utf-8") as f:
            json.dump(
                {
                    "tareas": [
                        {"texto": "Vieja", "responsable": "Eva", "hecha": False, "linear": "A-1"},
                        {"texto": "Hecha", "hecha": True},
                    ]
                },
                f,
            )
        meetings = brief_meetings.indexed_meetings(self.index_path)
        old = [x for x in meetings if x.title == "Antigua"][0]
        self.assertEqual(
            [(t["text"], t["owner"], t["folder"]) for t in brief_tasks.tasks_of(old)], [("Vieja", "Eva", d)]
        )
        new = [x for x in meetings if x.title == "Seguimiento QA"][0]
        self.assertEqual([t["text"] for t in brief_tasks.tasks_of(new)], ["Revisar logs"])

    def test_summary_json_wins_over_summary_md(self):
        r = [x for x in brief_meetings.indexed_meetings(self.index_path) if x.title == "Seguimiento QA"][0]
        self.assertEqual([(t["text"], t["owner"]) for t in brief_tasks.tasks_of(r)], [("Revisar logs", "Alice Martin")])

    def test_brief_with_the_model_cleans_dashes_and_returns_goals(self):
        calls = []

        def fake_model(system, body):
            calls.append(body)
            return 'Aquí va: {"brief_md": "**Con quién:** Ana — Luis", "goals": ["Cerrar roles — hoy"]}'

        r = brief.brief_event(self.event(), brief_meetings.indexed_meetings(self.index_path), fake_model)
        self.assertTrue(r["ai"])
        self.assertEqual(r["brief_md"], "**Con quién:** Ana, Luis")
        self.assertEqual(r["goals"], ["Cerrar roles, hoy"])
        self.assertEqual(
            [t["text"] for t in r["open_tasks"]], ["Revisar logs", "Quedó pendiente que Ana confirme los roles."]
        )
        self.assertIn("Quedó pendiente que Ana confirme", calls[0])

    def answered(self, reply):
        meetings = brief_meetings.indexed_meetings(self.index_path)
        return brief.brief_event(self.event(), meetings, lambda system, body: reply)

    def test_text_after_the_json_is_not_part_of_the_brief(self):
        r = self.answered('{"brief_md": "**Con quién:** Ana", "goals": ["Cerrar"]}\n\nNote: {nothing} else.')
        self.assertEqual((r["ai"], r["brief_md"], r["goals"]), (True, "**Con quién:** Ana", ["Cerrar"]))

    def test_an_answer_that_is_not_the_json_gives_the_brief_without_ai(self):
        for reply in ('{"brief_md": "**Con quién:** An', "Sorry, no.", '{"goals": []}', '{"brief_md": " "}'):
            with self.subTest(reply=reply):
                r = self.answered(reply)
                self.assertEqual((r["ai"], r["goals"]), (False, []))
                self.assertIn("**La última vez:** 25 nov, Seguimiento QA", r["brief_md"])
                self.assertIn("warning", r)

    def test_without_matches_the_model_is_not_called(self):
        def fake_model(system, body):
            raise AssertionError("no debía llamarse")

        r = brief.brief_event(
            self.event("Algo nuevo", ("nadie@example.com",)),
            brief_meetings.indexed_meetings(self.index_path),
            fake_model,
        )
        self.assertEqual((r["previous"], r["ai"]), ([], False))
        self.assertIn("No hay reuniones anteriores", r["brief_md"])

    def test_if_the_model_fails_the_brief_has_no_ai(self):
        def fake_model(system, body):
            raise RuntimeError("Claude falló")

        r = brief.brief_event(self.event(), brief_meetings.indexed_meetings(self.index_path), fake_model)
        self.assertFalse(r["ai"])
        self.assertIn("warning", r)
        self.assertIn("**La última vez:** 25 nov, Seguimiento QA", r["brief_md"])

    def test_validated_event_rejects_bad_input(self):
        with self.assertRaises(ValueError):
            brief_agenda.validated_event("x" * 400, "2026-12-02T10:00", end="", participants=[])
        with self.assertRaises(ValueError):
            brief_agenda.validated_event("t", "mañana", end="", participants=[])
        with self.assertRaises(ValueError):
            brief_agenda.validated_event("t", "2026-12-02T10:00", end="", participants=["a"] * 101)


class CommandLine(TemporaryIndex):
    def fake_binary(self, name, body):
        ruta = os.path.join(self.tmp.name, "bin", name)
        os.makedirs(os.path.dirname(ruta), exist_ok=True)
        with open(ruta, "w", encoding="utf-8") as f:
            f.write(f"#!{PYTHON}\nimport sys, json\n{body}\n")
        os.chmod(ruta, 0o755)
        return ruta

    def run_line(self, *args):
        programs = os.pathsep.join([os.path.join(self.tmp.name, "bin"), "/usr/bin", "/bin"])
        env = {"PATH": programs, "HOME": self.tmp.name, "USERPROFILE": self.tmp.name}
        env |= {name: os.environ[name] for name in ("SYSTEMROOT", "TEMP") if name in os.environ}
        r = subprocess.run(
            [sys.executable, "-I", "-m", "tacito", "brief", *args, "--index", self.index_path],
            capture_output=True,
            text=True,
            env=env,
            timeout=60,
        )
        return r.returncode, json.loads(r.stdout)

    @unittest.skipIf(support.WINDOWS, "a script without extension is not a program on Windows")
    def test_event_by_command_line_saves_brief_json_with_a_fake_claude(self):
        argv = os.path.join(self.tmp.name, "argv.json")
        self.fake_binary(
            "claude",
            f"json.dump(sys.argv, open({argv!r}, 'w')); sys.stdin.read()\n"
            "print(json.dumps({'brief_md': 'hola', 'goals': ['uno']}))",
        )
        folder = os.path.join(self.root, "2026-11-26_1000_Otra")
        code, out = self.run_line(
            "event",
            "--title",
            "Revisión QA",
            "--start",
            "2026-12-02T10:00:00+01:00",
            "--participants",
            "ana.perez@client.example,Luis Gómez",
            "--folder",
            folder,
        )
        self.assertEqual((code, out["ok"], out["brief_md"], out["goals"]), (0, True, "hola", ["uno"]))
        with open(argv, encoding="utf-8") as f:
            self.assertEqual(json.load(f)[1:4], ["-p", "--model", "haiku"])
        with open(os.path.join(folder, "brief.json"), encoding="utf-8") as f:
            self.assertEqual(json.load(f)["brief_md"], "hola")

    def test_event_saves_brief_json_under_the_meeting_lock(self):
        folder = os.path.join(self.root, "2026-11-26_1000_Locked")
        os.makedirs(folder, exist_ok=True)
        seen = []

        @contextlib.contextmanager
        def lock(d):
            seen.append((d, os.path.exists(os.path.join(d, "brief.json"))))
            yield
            seen.append((d, os.path.exists(os.path.join(d, "brief.json"))))

        argv = ["event", "--title", "Lock check", "--start", "2026-12-02T10:00:00+01:00", "--folder", folder]
        with mock.patch.object(brief.storage, "meeting_lock", lock), contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(brief.main(argv), 0)
        self.assertEqual(seen, [(folder, False), (folder, True)])

    def test_event_with_a_bad_date_exits_with_an_error(self):
        code, out = self.run_line("event", "--title", "x", "--start", "ayer")
        self.assertEqual((code, out["ok"]), (1, False))

    def write_agenda(self, events):
        agenda = os.path.join(self.tmp.name, "today-agenda.json")
        with open(agenda, "w", encoding="utf-8") as f:
            json.dump({"date": "2026-11-27", "events": events}, f)
        return agenda

    def plugin(self, code, scopes=("summary", "tasks", "meeting.meta")):
        base = os.path.realpath(self.tmp.name)
        patch = mock.patch.dict(
            config.current()["plugins"],
            {
                "dir": os.path.join(base, "plugins"),
                "secrets": {},
                "inline": None,
                "state": os.path.join(base, "state.json"),
                "data": os.path.join(base, "data"),
            },
        )
        patch.start()
        self.addCleanup(patch.stop)
        config_path = mock.patch.dict(os.environ, {"TACITO_CONFIG": os.path.join(base, "config.json")})
        config_path.start()
        self.addCleanup(config_path.stop)
        root = write_plugin(
            os.path.join(base, "plugins"),
            "brief-sink",
            {
                "api": 1,
                "scopes": list(scopes),
                "hooks": {"brief.daily": [{"type": "command", "command": [PYTHON, "-I", "${PLUGIN_ROOT}/hook.py"]}]},
            },
        )
        with open(os.path.join(root, "hook.py"), "w", encoding="utf-8") as f:
            f.write(code)
        p = manifest.load_plugin(root)
        state.enable(p, p.manifest_hash)
        return os.path.join(base, "data", "brief-sink", "envelope.json")

    def day_brief(self, send=True, day=date(2026, 11, 27)):
        agenda = self.write_agenda(
            [
                {
                    "title": "Revisión QA",
                    "start": "2026-11-27T10:00:00+01:00",
                    "end": "2026-11-27T10:30:00+01:00",
                    "participants": ["Ana Pérez", "Luis Gómez"],
                },
                {"title": 3},
            ]
        )
        return brief.daily_brief(day, agenda=agenda, icalbuddy="/no/existe", index=self.index_path, send=send)

    WRITE = (
        "import json, os, sys\nenv = json.load(sys.stdin)\n"
        "json.dump(env, open(os.path.join(env['state_dir'], 'envelope.json'), 'w'))\n"
        "print(json.dumps({'ok': True}))\n"
    )

    def test_brief_daily_hook_receives_text(self):
        seen = self.plugin(self.WRITE)
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            out = self.day_brief()
        self.assertEqual(err.getvalue(), "")
        self.assertEqual((out["sent"], out["agenda_source"]), (True, "today-agenda.json"))
        self.assertEqual(out["plugins"], [{"plugin": "brief-sink", "ok": True, "error": None}])
        with open(seen, encoding="utf-8") as f:
            env = json.load(f)
        self.assertEqual((env["event"], env["meeting"]), ("brief.daily", None))
        self.assertEqual(env["data"]["text"], out["text"])
        self.assertIn("Hoy, 27 nov: 1 reunión", env["data"]["text"])
        self.assertEqual(
            env["data"]["meetings"],
            [{"title": "Revisión QA", "start": "2026-11-27T10:00:00+01:00", "end": "2026-11-27T10:30:00+01:00"}],
        )
        self.assertIn(
            {"text": "Revisar logs", "owner": "Alice Martin", "date": "2026-11-25", "meeting_title": "Seguimiento QA"},
            env["data"]["open_tasks"],
        )
        self.assertNotIn(self.tmp.name, json.dumps(env["data"]))

    def test_brief_day_output_keys(self):
        out = self.day_brief(send=False)
        self.assertEqual(set(out), {"ok", "text", "agenda_source", "sent", "plugins", "meetings", "open_tasks"})
        self.assertEqual(set(out["meetings"][0]), {"title", "start", "end"})

    def test_without_plugins_not_sent(self):
        base = os.path.realpath(self.tmp.name)
        with (
            mock.patch.dict(
                config.current()["plugins"],
                {"dir": os.path.join(base, "none"), "inline": None, "state": os.path.join(base, "s.json")},
            ),
            mock.patch.dict(os.environ, {"TACITO_CONFIG": os.path.join(base, "config.json")}),
        ):
            err = io.StringIO()
            with contextlib.redirect_stderr(err):
                out = self.day_brief()
        self.assertEqual((out["ok"], out["sent"], out["plugins"]), (True, False, []))
        self.assertEqual(err.getvalue(), "brief.daily: no active plugin handles it\n")

    def test_without_send_does_not_dispatch(self):
        seen = self.plugin(self.WRITE)
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            self.assertFalse(self.day_brief(send=False)["sent"])
        self.assertEqual(err.getvalue(), "")
        self.assertFalse(os.path.exists(seen))

    def test_empty_day_does_not_dispatch(self):
        seen = self.plugin(self.WRITE)
        out = brief.daily_brief(
            date(2027, 6, 1), agenda="/no/existe", icalbuddy="/no/existe", index=self.index_path, send=True
        )
        self.assertEqual((out["sent"], out["agenda_source"], out["plugins"]), (False, "none", []))
        self.assertFalse(os.path.exists(seen))

    def test_failing_plugin_reported_not_raised(self):
        self.plugin("import sys\nsys.stdin.read()\nsys.exit(9)\n")
        out = self.day_brief()
        self.assertEqual((out["ok"], out["sent"]), (True, False))
        self.assertEqual(out["plugins"][0]["error"], "exit 9")
        self.assertNotIn("Revisión QA", json.dumps(out["plugins"]))

    def test_scope_filters_brief_data(self):
        seen = self.plugin(self.WRITE, scopes=("summary",))
        self.day_brief()
        with open(seen, encoding="utf-8") as f:
            self.assertEqual(list(json.load(f)["data"]), ["text"])


class Agenda(support.IsolatedCase):
    def test_parses_icalbuddy(self):
        output = (
            "@@ Comité | Diseño\n    2026-12-02 at 9:00 - 10:30\n    attendees: Ana Pérez, Luis Gómez\n"
            "@@ Sin hora\n    attendees: Nadie\n"
        )
        events = brief_agenda.parse_icalbuddy(output, date(2026, 12, 2))
        self.assertEqual(
            events,
            [
                brief_meetings.Event(
                    "Comité | Diseño", "2026-12-02T09:00", "2026-12-02T10:30", ("Ana Pérez", "Luis Gómez")
                )
            ],
        )

    def test_agenda_json_of_another_day_is_not_valid(self):
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
            json.dump({"date": "2026-12-01", "events": []}, f)
        self.addCleanup(os.unlink, f.name)
        self.assertIsNone(brief_agenda.agenda_from_json(f.name, date(2026, 12, 2)))
        self.assertEqual(brief_agenda.agenda_from_json(f.name, date(2026, 12, 1)), [])

    def test_legacy_agenda_keys_are_understood(self):
        events = brief_agenda.agenda_from_json(
            str(support.SAMPLES_DIR / "legacy-v2" / "today-agenda.json"), date(2026, 12, 2)
        )
        self.assertEqual(
            [(e.title, e.start[11:16], e.participants) for e in events],
            [
                ("Acme quarterly follow-up", "10:00", ("Alice Martin", "Bob Chen")),
                ("Globex kickoff", "15:00", ("Sam Taylor",)),
            ],
        )

    def agenda_files(self) -> tuple[str, str]:
        home = tempfile.mkdtemp(prefix="tacito-agenda-")
        self.addCleanup(shutil.rmtree, home, ignore_errors=True)
        current, legacy_file = (
            os.path.join(home, "new", "today-agenda.json"),
            os.path.join(home, "old", "agenda-hoy.json"),
        )
        for path in (current, legacy_file):
            os.makedirs(os.path.dirname(path))
        patch = mock.patch.object(brief_agenda, "agenda_files", lambda: [current, legacy_file])
        patch.start()
        self.addCleanup(patch.stop)
        return current, legacy_file

    def test_default_agenda_lives_in_the_config_folder(self):
        expected = [f"{platforms.config_dir()}/today-agenda.json", "~/.config/reuniones/agenda-hoy.json"]
        self.assertEqual(
            [os.path.normpath(path) for path in brief_agenda.agenda_files()],
            [os.path.normpath(os.path.expanduser(path)) for path in expected],
        )
        self.assertIsNone(brief.parse_args(["day"]).agenda)

    def test_without_an_explicit_file_the_legacy_agenda_is_the_fallback(self):
        current, legacy_file = self.agenda_files()
        shutil.copy(support.SAMPLES_DIR / "legacy-v2" / "today-agenda.json", legacy_file)
        events, source = brief_agenda.day_agenda(date(2026, 12, 2), None, "/no/existe")
        self.assertEqual(
            ([e.title for e in events], source), (["Acme quarterly follow-up", "Globex kickoff"], "today-agenda.json")
        )
        with open(current, "w", encoding="utf-8") as f:
            json.dump({"date": "2026-12-02", "events": []}, f)
        self.assertEqual(brief_agenda.day_agenda(date(2026, 12, 2), None, "/no/existe"), ([], "today-agenda.json"))

    def test_an_explicit_agenda_file_never_falls_back(self):
        _, legacy_file = self.agenda_files()
        shutil.copy(support.SAMPLES_DIR / "legacy-v2" / "today-agenda.json", legacy_file)
        self.assertEqual(brief_agenda.day_agenda(date(2026, 12, 2), "/no/existe", "/no/existe"), ([], "none"))


if __name__ == "__main__":
    unittest.main()
