import importlib.util
import io
import json
import os
import subprocess
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from unittest import mock

import support

from tacito.plugins import manifest

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(os.path.dirname(os.path.dirname(HERE)), "plugins", "sharepoint")


def load_hook():
    spec = importlib.util.spec_from_file_location("sharepoint_hook", os.path.join(ROOT, "sharepoint_hook.py"))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


hook = load_hook()

MEETING = {
    "id": "2030-01-02_1030_Weekly sync",
    "title": "Weekly sync",
    "start": "2030-01-02T10:30:00+01:00",
    "date": "2030-01-02",
    "app": "Teams",
    "participants": ["Alice Martin", "alice.martin@globex.example", "Bob Chen"],
}
TURNS = [
    {"speaker": "Alice Martin", "start": 4.2, "end": 8.0, "text": "Good morning, shall we start?"},
    {"speaker": "Bob Chen", "start": 3725.0, "end": 3730.0, "text": "Yes, first\nthe budget."},
]


class SafeName(unittest.TestCase):
    def test_replaces_characters_sharepoint_rejects(self):
        self.assertEqual(hook.safe_name("Q1: plan / review?"), "Q1- plan - review-")
        self.assertEqual(hook.safe_name('a"b*c<d>e|f\\g\x07h'), "a-b-c-d-e-f-g-h")

    def test_collapses_whitespace_and_trims_spaces_and_dots(self):
        self.assertEqual(hook.safe_name("  Budget \t\n review.. "), "Budget review")

    def test_caps_the_length(self):
        name = hook.safe_name("x" * 300)
        self.assertEqual(len(name), hook.MAX_NAME)
        self.assertEqual(hook.safe_name(("ab " * 100).strip()), ("ab " * 100)[: hook.MAX_NAME].strip())

    def test_empty(self):
        self.assertEqual(hook.safe_name(" . "), "")


class PhoneSample(unittest.TestCase):
    def test_renders_the_same_file_as_the_phone_app(self):
        folder = support.SAMPLES_DIR / "phone-meeting"
        meta = support.sample("phone-meeting/meta")
        meeting = {**meta, "id": "2026-12-03_0905_Visit-to-the-Acme-plant"}
        turns = support.sample("phone-meeting/transcript")
        self.assertEqual(
            hook.render(meeting, turns, "Sam Taylor"), (folder / "sharepoint.md").read_text(encoding="utf-8")
        )
        self.assertEqual(f"Acme/{hook.relative_path(meeting, 'Sam Taylor')}", meta["sends"]["sharepoint"]["detail"])


class RelativePath(unittest.TestCase):
    def test_person_month_and_dated_title(self):
        self.assertEqual(hook.relative_path(MEETING, "alice"), "alice/2030-01/2030-01-02 1030 Weekly sync.md")

    def test_without_start_goes_to_undated(self):
        meeting = {"id": "m1", "title": "Chat"}
        self.assertEqual(hook.relative_path(meeting, "alice"), "alice/undated/Chat.md")

    def test_without_title_uses_the_meeting_id(self):
        meeting = {**MEETING, "title": "  "}
        self.assertEqual(
            hook.relative_path(meeting, "alice"), "alice/2030-01/2030-01-02 1030 2030-01-02_1030_Weekly sync.md"
        )

    def test_person_is_made_safe(self):
        self.assertTrue(hook.relative_path(MEETING, "a/b").startswith("a-b/2030-01/"))


class Render(unittest.TestCase):
    def test_front_matter_and_one_line_per_turn(self):
        text = hook.render(MEETING, TURNS, "alice")
        self.assertTrue(text.startswith("---\n"))
        head, body = text.split("\n---\n\n", 1)
        self.assertIn('title: "Weekly sync"', head)
        self.assertIn('start: "2030-01-02T10:30:00+01:00"', head)
        self.assertIn('app: "Teams"', head)
        self.assertIn('participants: ["Alice Martin", "alice.martin@globex.example", "Bob Chen"]', head)
        self.assertIn("project: null", head)
        self.assertIn('recorded_by: "alice"', head)
        self.assertIn('meeting_id: "2030-01-02_1030_Weekly sync"', head)
        self.assertEqual(
            body,
            "[00:00:04] Alice Martin: Good morning, shall we start?\n[01:02:05] Bob Chen: Yes, first the budget.\n",
        )

    def test_writes_the_project_when_there_is_one(self):
        text = hook.render({**MEETING, "project": "Acme"}, TURNS, "alice")
        self.assertIn('project: "Acme"', text)

    def test_quotes_values_yaml_would_misread(self):
        text = hook.render({**MEETING, "title": 'Re: "yes" # no'}, TURNS, "alice")
        self.assertIn('title: "Re: \\"yes\\" # no"', text)

    def test_skips_turns_without_text_and_tolerates_missing_fields(self):
        text = hook.render({"id": "m"}, [{"text": "  "}, {"text": "Hello"}, "junk"], "alice")
        self.assertIn('title: "m"', text)
        self.assertIn("participants: []", text)
        self.assertTrue(text.endswith("[00:00:00] ?: Hello\n"))


class Handle(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.library = os.path.join(tmp.name, "OneDrive", "Meetings")
        os.makedirs(self.library)
        self.state_dir = os.path.join(tmp.name, "state", "sharepoint")

    def envelope(self, meeting=MEETING, turns=TURNS, **config):
        settings = {"FOLDER": self.library, "PERSON": "alice", **config}
        return {
            "v": 1,
            "event": "meeting.send",
            "meeting": meeting,
            "data": {"transcript": turns},
            "config": {k: v for k, v in settings.items() if v is not None},
            "state_dir": self.state_dir,
        }

    def files(self):
        found = []
        for base, _, names in os.walk(self.library):
            paths = (os.path.relpath(os.path.join(base, n), self.library) for n in names)
            found.extend(path.replace(os.sep, "/") for path in paths)
        return sorted(found)

    def test_writes_the_transcript_and_reports_a_card(self):
        result = hook.handle(self.envelope())
        path = "alice/2030-01/2030-01-02 1030 Weekly sync.md"
        self.assertEqual(self.files(), [path])
        with open(os.path.join(self.library, path), encoding="utf-8") as f:
            self.assertEqual(f.read(), hook.render(MEETING, TURNS, "alice"))
        self.assertEqual(
            result,
            {
                "ok": True,
                "cards": [{"id": "sharepoint", "title": "Saved for SharePoint", "subtitle": path, "state": "ok"}],
            },
        )

    def test_delivered_twice_keeps_one_file(self):
        hook.handle(self.envelope())
        hook.handle(self.envelope(turns=[*TURNS, {"speaker": "Bob Chen", "start": 9.0, "text": "More"}]))
        self.assertEqual(self.files(), ["alice/2030-01/2030-01-02 1030 Weekly sync.md"])
        with open(os.path.join(self.library, self.files()[0]), encoding="utf-8") as f:
            self.assertIn("More", f.read())

    def test_another_meeting_with_the_same_name_is_kept_apart(self):
        first, second = MEETING, {**MEETING, "id": "another"}
        hook.handle(self.envelope(meeting=first))
        hook.handle(self.envelope(meeting=second))
        weekly = "alice/2030-01/2030-01-02 1030 Weekly sync"
        self.assertEqual(self.files(), [f"{weekly} (2).md", f"{weekly}.md"])
        hook.handle(self.envelope(meeting=second))
        self.assertEqual(self.files(), [f"{weekly} (2).md", f"{weekly}.md"])
        hook.handle(self.envelope(meeting={**first, "title": "Budget review"}))
        self.assertEqual(self.files(), ["alice/2030-01/2030-01-02 1030 Budget review.md", f"{weekly} (2).md"])

    def test_a_file_that_is_not_of_the_meeting_is_never_removed(self):
        hook.handle(self.envelope())
        path = os.path.join(self.library, self.files()[0])
        with open(path, "w", encoding="utf-8") as f:
            f.write("written by a person")
        hook.handle(self.envelope(meeting={**MEETING, "title": "Budget review"}))
        self.assertEqual(len(self.files()), 2)

    def test_a_new_title_moves_the_file(self):
        hook.handle(self.envelope())
        hook.handle(self.envelope(meeting={**MEETING, "title": "Budget review"}))
        self.assertEqual(self.files(), ["alice/2030-01/2030-01-02 1030 Budget review.md"])

    def test_a_new_person_moves_the_file(self):
        hook.handle(self.envelope())
        hook.handle(self.envelope(PERSON="alice.martin"))
        self.assertEqual(self.files(), ["alice.martin/2030-01/2030-01-02 1030 Weekly sync.md"])

    def test_missing_library_folder_fails_and_creates_nothing(self):
        missing = os.path.join(self.library, "absent")
        result = hook.handle(self.envelope(FOLDER=missing))
        self.assertFalse(result["ok"])
        self.assertIn("OneDrive", result["error"])
        self.assertFalse(os.path.exists(missing))

    def test_folder_with_tilde_expands_against_home(self):
        os.makedirs(os.path.join(os.environ["HOME"], "Lib"))
        hook.handle(self.envelope(FOLDER="~/Lib"))
        self.assertTrue(os.path.isdir(os.path.join(os.environ["HOME"], "Lib", "alice", "2030-01")))

    def test_requires_folder_and_person(self):
        for missing in ("FOLDER", "PERSON"):
            with self.subTest(setting=missing):
                result = hook.handle(self.envelope(**{missing: None}))
                self.assertEqual(result, {"ok": False, "error": f"the {missing} setting is empty"})

    def test_empty_transcript_fails(self):
        result = hook.handle(self.envelope(turns=[{"speaker": "Alice Martin", "start": 0, "text": " "}]))
        self.assertEqual(result, {"ok": False, "error": "the meeting has no transcript yet"})
        self.assertEqual(self.files(), [])

    def test_leaves_no_temporary_file(self):
        hook.handle(self.envelope())
        self.assertFalse([f for f in self.files() if f.endswith(".tmp")])

    def test_rejects_an_envelope_without_meeting_id_or_state_dir(self):
        self.assertFalse(hook.handle({**self.envelope(), "meeting": {}})["ok"])
        self.assertFalse(hook.handle({**self.envelope(), "state_dir": ""})["ok"])

    def test_unreadable_state_counts_as_empty(self):
        os.makedirs(self.state_dir)
        for content in ("not json", "[1]"):
            with open(os.path.join(self.state_dir, hook.STATE_FILE), "w") as f:
                f.write(content)
            self.assertEqual(hook.load_state(self.state_dir), {})

    def test_manifest_asks_for_meeting_meta_and_transcript_on_meeting_send(self):
        plugin = manifest.load_plugin(ROOT)
        self.assertEqual(plugin.name, "sharepoint")
        self.assertEqual({str(s) for s in plugin.scopes}, {"meeting.meta", "transcript"})
        self.assertEqual([(h.event, h.label) for h in plugin.hooks], [("meeting.send", "SharePoint")])

    def test_main_prints_one_json_line_and_turns_errors_into_failures(self):
        out = io.StringIO()
        stdin = io.StringIO(json.dumps(self.envelope()))
        failing = mock.patch.object(hook, "write_atomic", side_effect=OSError("disk full"))
        with mock.patch.object(sys, "stdin", stdin), failing, redirect_stdout(out):
            hook.main()
        self.assertEqual(json.loads(out.getvalue()), {"ok": False, "error": "OSError: disk full"})

    @unittest.skipUnless(os.path.exists("/usr/bin/python3"), "needs the Python of macOS")
    def test_runs_with_the_python_of_macos(self):
        done = subprocess.run(
            ["/usr/bin/python3", "-I", os.path.join(ROOT, "sharepoint_hook.py")],
            input=json.dumps(self.envelope()),
            capture_output=True,
            text=True,
            timeout=60,
        )
        self.assertTrue(json.loads(done.stdout.splitlines()[-1])["ok"], done.stderr)
        self.assertEqual(len(self.files()), 1)


if __name__ == "__main__":
    unittest.main()
