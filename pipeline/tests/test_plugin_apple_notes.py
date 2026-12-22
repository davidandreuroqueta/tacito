import importlib.util
import io
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest import mock

import support

from tacito.plugins import manifest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(os.path.dirname(os.path.dirname(HERE)), "plugins", "apple-notes")


def load_hook():
    spec = importlib.util.spec_from_file_location("apple_notes_hook", os.path.join(ROOT, "notes_hook.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


hook = load_hook()

MEETING = {"id": "2030-01-02_1000_Acme sync", "title": "Acme sync", "date": "2030-01-02", "app": "Zoom"}
DATA = {
    "summary": {"sections": [{"title": "Decisions", "points": ["Ship <beta> on Friday", "", 3]}]},
    "tasks": [
        {"id": 1, "text": "Send the deck", "owner": "Ana", "due": "2030-01-05", "done": False},
        {"id": 2, "text": "Book the room", "owner": None, "due": None, "done": True},
        {"id": 3, "text": "", "done": False},
    ],
    "notes": "First line\n\nAsk about & pricing",
}
FAKE_NOTES = """
function fakeNotes() {
  const saved = [];
  const folders = [];
  folders.whose = ({ name }) => () => folders.filter((folder) => folder.name === name);
  return {
    defaultAccount: () => ({ folders }),
    Folder: ({ name }) => ({ name, notes: saved }),
    Note: ({ body }) => ({ id: () => folders[0].name + "|" + body }),
  };
}
"""


class Recorder:
    def __init__(self, note_id="x-coredata://note/p1"):
        self.calls = []
        self.note_id = note_id

    def __call__(self, folder, body):
        self.calls.append((folder, body))
        return self.note_id


class AppleNotesPluginTests(support.IsolatedCase):
    @unittest.skipUnless(os.path.exists("/usr/bin/python3"), "needs the Python of macOS")
    def test_runs_with_the_python_of_macos(self):
        hook_file = os.path.join(ROOT, "notes_hook.py")
        done = subprocess.run(
            ["/usr/bin/python3", "-I", hook_file], input="{}", capture_output=True, text=True, timeout=60
        )
        self.assertEqual(json.loads(done.stdout), {"ok": False, "error": "envelope without meeting id or state_dir"})

    def setUp(self):
        super().setUp()
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.state_dir = os.path.join(tmp.name, "apple-notes")

    def envelope(self, data=DATA, config=None, meeting=MEETING):
        return {
            "v": 1,
            "event": "meeting.processed",
            "meeting": meeting,
            "data": data,
            "config": config or {},
            "state_dir": self.state_dir,
        }

    def test_manifest_loads_with_its_scopes_and_hook(self):
        plugin = manifest.load_plugin(ROOT)
        self.assertEqual(plugin.name, "apple-notes")
        self.assertEqual({str(s) for s in plugin.scopes}, {"meeting.meta", "summary", "tasks", "notes"})
        self.assertNotIn("transcript", {str(s) for s in plugin.scopes})

    def test_body_escapes_text_and_lists_summary_tasks_and_notes(self):
        body = hook.build_body(MEETING, DATA, {})
        self.assertTrue(body.startswith("<h1>Acme sync</h1><div>2030-01-02 &middot; Zoom</div>"))
        self.assertIn("<h2>Decisions</h2><ul><li>Ship &lt;beta&gt; on Friday</li></ul>", body)
        self.assertIn("<li>&#9744; Send the deck (Ana, 2030-01-05)</li><li>&#9745; Book the room</li></ul>", body)
        self.assertIn("<h2>Notes</h2><div>First line</div><div><br></div><div>Ask about &amp; pricing</div>", body)
        self.assertEqual(body.count("<li>"), 3)

    def test_headings_come_from_config(self):
        body = hook.build_body(MEETING, DATA, {"TASKS_HEADING": "To do", "NOTES_HEADING": "Mine"})
        self.assertIn("<h2>To do</h2>", body)
        self.assertIn("<h2>Mine</h2>", body)

    def test_title_falls_back_to_meeting_id(self):
        body = hook.build_body({"id": "m1"}, DATA, {})
        self.assertTrue(body.startswith("<h1>m1</h1><h2>"))

    def test_creates_one_note_in_the_configured_folder_and_remembers_it(self):
        create = Recorder()
        result = hook.handle(self.envelope(config={"FOLDER": "Meetings"}), create)
        self.assertEqual(result, {"ok": True})
        self.assertEqual(create.calls[0][0], "Meetings")
        self.assertEqual(hook.load_state(self.state_dir), {MEETING["id"]: "x-coredata://note/p1"})

    def test_default_folder(self):
        create = Recorder()
        hook.handle(self.envelope(), create)
        self.assertEqual(create.calls[0][0], "Tacito")

    def test_never_rewrites_a_note_it_already_created(self):
        create = Recorder()
        hook.handle(self.envelope(), create)
        result = hook.handle(self.envelope(data={**DATA, "notes": "changed"}), create)
        self.assertEqual(result, {"ok": True, "skipped": "note already exists"})
        self.assertEqual(len(create.calls), 1)

    def test_waits_while_the_meeting_has_nothing_to_write(self):
        create = Recorder()
        empty = {"summary": {"sections": []}, "tasks": [], "notes": "  "}
        result = hook.handle(self.envelope(data=empty), create)
        self.assertEqual(result, {"ok": True, "skipped": "nothing to write yet"})
        self.assertEqual(create.calls, [])
        self.assertEqual(hook.handle(self.envelope(), create), {"ok": True})

    def test_a_failed_creation_records_nothing(self):
        def failing(folder, body):
            raise RuntimeError("osascript failed (1): not allowed")

        with self.assertRaises(RuntimeError):
            hook.handle(self.envelope(), failing)
        self.assertEqual(hook.load_state(self.state_dir), {})

    def test_rejects_an_envelope_without_meeting_id_or_state_dir(self):
        result = hook.handle({"meeting": {}, "data": DATA, "state_dir": self.state_dir}, Recorder())
        self.assertFalse(result["ok"])
        self.assertFalse(hook.handle({"meeting": MEETING, "data": DATA}, Recorder())["ok"])

    def test_unreadable_state_counts_as_empty(self):
        os.makedirs(self.state_dir)
        with open(os.path.join(self.state_dir, hook.STATE_FILE), "w") as f:
            f.write("not json")
        self.assertEqual(hook.load_state(self.state_dir), {})
        with open(os.path.join(self.state_dir, hook.STATE_FILE), "w") as f:
            f.write("[1]")
        self.assertEqual(hook.load_state(self.state_dir), {})

    def test_create_note_keeps_the_note_out_of_the_arguments(self):
        done = mock.Mock(returncode=0, stdout="note-id\n", stderr="")
        with mock.patch.object(hook.subprocess, "run", return_value=done) as run:
            self.assertEqual(hook.create_note("Meetings", "<h1>x</h1>"), "note-id")
        argv = run.call_args.args[0]
        self.assertEqual(argv[:3], ["/usr/bin/osascript", "-l", "JavaScript"])
        self.assertTrue(argv[3].endswith("create-note.js"))
        self.assertEqual(argv[4:], ["Meetings"])
        self.assertEqual(run.call_args.kwargs["input"], "<h1>x</h1>")

    @unittest.skipUnless(os.path.exists(hook.OSASCRIPT), "osascript is only on macOS")
    def test_the_script_reads_the_whole_note(self):
        with open(hook.ROOT / "create-note.js", encoding="utf-8") as f:
            script = f.read().replace('Application("Notes")', "fakeNotes()")
        os.makedirs(self.state_dir)
        with open(os.path.join(self.state_dir, "create-note.js"), "w", encoding="utf-8") as f:
            f.write(script + FAKE_NOTES)
        body = "<h1>Revisión</h1>\n" + "<div>línea con “comillas” y 👍</div>" * 5000
        with mock.patch.object(hook, "ROOT", pathlib.Path(self.state_dir)):
            self.assertEqual(hook.create_note("Reuniones", body), "Reuniones|" + body)

    def test_create_note_reports_osascript_errors(self):
        done = mock.Mock(returncode=1, stdout="", stderr="Not authorized to send Apple events to Notes. (-1743)")
        with mock.patch.object(hook.subprocess, "run", return_value=done), self.assertRaises(RuntimeError) as e:
            hook.create_note("Meetings", "<h1>x</h1>")
        self.assertIn("-1743", str(e.exception))

    def test_main_prints_one_json_line_and_turns_errors_into_failures(self):
        out = io.StringIO()
        stdin = io.StringIO(json.dumps(self.envelope()))
        failing = mock.patch.object(hook, "create_note", side_effect=OSError("boom"))
        with mock.patch.object(sys, "stdin", stdin), failing, redirect_stdout(out):
            hook.main()
        self.assertEqual(json.loads(out.getvalue()), {"ok": False, "error": "OSError: boom"})


if __name__ == "__main__":
    unittest.main()
