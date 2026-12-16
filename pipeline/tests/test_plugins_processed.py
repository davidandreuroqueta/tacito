import contextlib
import io
import json
import os
import unittest
from unittest import mock

from test_plugins_host import HostCase, command_ext
from test_plugins_manifest import write_plugin

from tacito import (
    after,
    cli,
    config,
    email_draft,
    live,
    live_panel,
    llm,
    process,
    storage,
    transcribe,
)
from tacito.plugins import host
from tacito.plugins import live as plugin_live

CARDS_HOOK = """
import json, os, sys
env = json.load(sys.stdin)
with open(os.path.join(env["state_dir"], "ran.jsonl"), "a") as f:
    f.write(json.dumps(env) + "\\n")
print(json.dumps({"cards": [{"id": "c1", "title": "CANARY-CARD-TITLE", "body": "CANARY-BODY"}]}))
"""


class ProcessedCase(HostCase):
    def setUp(self):
        super().setUp()
        self.d = os.path.join(self.base, "2026-03-02_1000_Weekly")
        os.makedirs(self.d)
        storage.save_meta(
            self.d,
            {
                "title": "Weekly",
                "start": "2026-03-02T10:00:00+01:00",
                "duration_s": 60,
                "state": "summarized",
                "participants": ["Alice Martin"],
            },
        )
        with open(os.path.join(self.d, "transcript.json"), "w") as f:
            json.dump([{"speaker": "Alice Martin", "start": 1.0, "end": 3.0, "text": "Acme and Globex " * 20}], f)
        with open(os.path.join(self.d, "resumen.json"), "w") as f:
            json.dump(
                {
                    "sections": [{"title": "Plan", "points": ["ship it"]}],
                    "tasks": [{"id": 1, "text": "Call Bob Chen", "owner": "Sam Taylor"}],
                },
                f,
            )
        with open(os.path.join(self.d, "notes.md"), "w") as f:
            f.write("private note")
        p = mock.patch.dict(config.current(), {"meetings_dir": self.base})
        p.start()
        self.addCleanup(p.stop)
        p = mock.patch.dict(config.current()["summary"], {"enabled": False})
        p.start()
        self.addCleanup(p.stop)

    def hook_plugin(self, name, code, scopes=("summary", "tasks", "transcript", "notes")):
        root = write_plugin(self.dir, name, command_ext("meeting.processed", scopes))
        with open(os.path.join(root, "hook.py"), "w") as f:
            f.write(code)
        from tacito.plugins import manifest
        from tacito.plugins import state as plugin_state

        p = manifest.load_plugin(root)
        plugin_state.enable(p, p.manifest_hash)
        return p

    def runs(self, name):
        path = os.path.join(self.data, name, "ran.jsonl")
        if not os.path.exists(path):
            return []
        with open(path) as f:
            return [json.loads(line) for line in f]


class ProcessedTests(ProcessedCase):
    def test_dispatched_once_after_index(self):
        self.hook_plugin("cards", CARDS_HOOK)
        process.process(self.d)
        process.process(self.d)
        self.assertEqual(len(self.runs("cards")), 1)
        self.assertIn("plugins_processed", storage.read_meta(self.d))

    def test_envelope_data(self):
        self.hook_plugin("cards", CARDS_HOOK)
        process.process(self.d)
        data = self.runs("cards")[0]["data"]
        self.assertEqual(data["summary"], {"sections": [{"title": "Plan", "points": ["ship it"]}]})
        self.assertEqual(data["tasks"][0]["text"], "Call Bob Chen")
        self.assertEqual(
            data["transcript"][0],
            {"speaker": "Alice Martin", "start": 1.0, "end": 3.0, "text": "Acme and Globex " * 20},
        )
        self.assertEqual(data["notes"], "private note")

    def test_scopes_gate_transcript(self):
        self.hook_plugin("narrow", CARDS_HOOK, scopes=("summary", "tasks"))
        process.process(self.d)
        data = self.runs("narrow")[0]["data"]
        self.assertEqual(sorted(data), ["summary", "tasks"])

    def test_segments_scope_alone_gets_no_transcript(self):
        self.hook_plugin("live-only", CARDS_HOOK, scopes=("segments",))
        process.process(self.d)
        [run] = self.runs("live-only")
        self.assertEqual(run["data"], {})
        self.assertNotIn("Acme", json.dumps(run))

    def test_plugin_failure_keeps_meeting_ok(self):
        self.hook_plugin("boom", "import sys\nsys.exit(1)\n")
        m = process.process(self.d)
        self.assertEqual(m["state"], "summarized")
        meta = storage.read_meta(self.d)
        self.assertNotIn("error", meta)
        self.assertEqual(meta["state"], "summarized")

    def test_dispatch_crash_never_breaks_process(self):
        with mock.patch.object(host, "meeting_processed", side_effect=RuntimeError("x")):
            m = process.process(self.d)
        self.assertEqual(m["state"], "summarized")

    def test_cards_stored_with_event(self):
        self.hook_plugin("cards", CARDS_HOOK)
        process.process(self.d)
        [card] = plugin_live.read_cards(self.d)
        self.assertEqual((card["plugin"], card["id"], card["event"]), ("cards", "c1", "meeting.processed"))

    def test_forzar_rerun_does_not_duplicate_cards(self):
        self.hook_plugin("cards", CARDS_HOOK)
        process.process(self.d)
        meta = storage.read_meta(self.d)
        meta.pop("plugins_processed")
        storage.save_meta(self.d, meta)
        process.process(self.d)
        self.assertEqual(len(self.runs("cards")), 2)
        self.assertEqual(len(plugin_live.read_cards(self.d)), 1)

    def test_skipped_when_not_transcribed(self):
        self.hook_plugin("cards", CARDS_HOOK)
        meta = storage.read_meta(self.d)
        meta["state"] = "error"
        storage.save_meta(self.d, meta)
        with (
            mock.patch.object(transcribe, "transcribe", side_effect=RuntimeError("no")),
            self.assertRaises(RuntimeError),
        ):
            process.process(self.d)
        self.assertEqual(self.runs("cards"), [])

    def test_forzar_clears_marker(self):
        meta = storage.read_meta(self.d)
        meta["plugins_processed"] = "2026-03-02T11:00:00"
        storage.save_meta(self.d, meta)
        with (
            mock.patch.object(transcribe, "transcribe", side_effect=lambda d, m: dict(m, state="transcribed")),
            mock.patch.object(process, "_dispatch_plugin_events", side_effect=lambda d, m: m),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            cli.main(["process", self.d, "--force"])
        self.assertNotIn("plugins_processed", storage.read_meta(self.d))

    def test_plugin_output_never_reaches_a_prompt(self):
        os.makedirs(os.path.join(self.d, "live"), exist_ok=True)
        plugin_live.store_cards(
            self.d,
            [
                {
                    "plugin": "cards",
                    "id": "c1",
                    "title": "CANARY-CARD-TITLE",
                    "body": "CANARY-BODY",
                    "event": "meeting.processed",
                }
            ],
        )
        with open(os.path.join(self.d, "live", "segments.jsonl"), "w") as f:
            f.write(json.dumps({"start": 1.0, "end": 5.0, "speaker": "others", "text": "Bob Chen joins"}) + "\n")
        seen = []

        def record(role, system, user, *, timeout):
            seen.append((system, user))
            return "{}"

        with (
            mock.patch.object(llm, "complete", side_effect=record),
            mock.patch.object(live, "catch_up", return_value={"fin": 10.0}),
            mock.patch.object(live_panel, "live_cursor", return_value=10.0),
        ):
            for call in (
                lambda: after.generate_after(self.d, storage.read_meta(self.d)),
                lambda: email_draft.draft_email(self.d),
                lambda: live_panel.update_panel(self.d),
            ):
                with contextlib.suppress(Exception):
                    call()
        self.assertEqual(len(seen), 3)
        for system, user in seen:
            self.assertNotIn("CANARY", system + user)


if __name__ == "__main__":
    unittest.main()


SKIPPING_HOOK = """
import json
print(json.dumps({"ok": True, "skipped": "nothing to write yet\\nsecond line"}))
"""


class SkippedPluginLogTests(ProcessedCase):
    def processed_log(self):
        err = io.StringIO()
        with contextlib.redirect_stderr(err):
            host.meeting_processed(self.d, storage.read_meta(self.d))
        return err.getvalue()

    def test_plugin_awaiting_approval_is_logged_and_not_run(self):
        p = self.hook_plugin("notes", CARDS_HOOK)
        with open(os.path.join(p.root, "hook.py"), "a") as f:
            f.write("\n")
        log = self.processed_log()
        self.assertIn("plugins: notes skipped (needs approval again: its files changed)", log)
        self.assertEqual(self.runs("notes"), [])

    def test_disabled_plugin_is_not_logged(self):
        from tacito.plugins import state as plugin_state

        self.hook_plugin("notes", CARDS_HOOK)
        plugin_state.disable("notes")
        self.assertNotIn("notes", self.processed_log())

    def test_plugin_awaiting_approval_without_this_event_is_not_logged(self):
        root = write_plugin(self.dir, "brief", command_ext("brief.daily", ("tasks",)))
        from tacito.plugins import manifest
        from tacito.plugins import state as plugin_state

        p = manifest.load_plugin(root)
        plugin_state.enable(p, p.manifest_hash)
        with open(os.path.join(root, "extra.txt"), "w") as f:
            f.write("changed")
        self.assertNotIn("brief", self.processed_log())

    def test_hook_skip_reason_is_logged_on_one_line(self):
        self.hook_plugin("notes", SKIPPING_HOOK)
        log = self.processed_log()
        self.assertIn("plugins: notes skipped (nothing to write yet second line)", log)

    def test_hook_without_skip_logs_nothing(self):
        self.hook_plugin("cards", CARDS_HOOK)
        self.assertNotIn("skipped", self.processed_log())

    def test_failure_listing_awaiting_plugins_still_runs_the_others(self):
        from tacito.plugins import state as plugin_state

        self.hook_plugin("cards", CARDS_HOOK)
        with mock.patch.object(plugin_state, "awaiting_approval", side_effect=OSError("x")):
            log = self.processed_log()
        self.assertIn("plugins: could not list plugins awaiting approval (OSError)", log)
        self.assertEqual(len(self.runs("cards")), 1)
