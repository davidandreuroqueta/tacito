import contextlib
import io
import json
import os
import sys
import unittest

from test_plugins_manifest import write_plugin
from test_plugins_processed import ProcessedCase

from tacito import cli, process, storage
from tacito.plugins import live as plugin_live
from tacito.plugins import manifest, meeting_send
from tacito.plugins import state as plugin_state

SEND_HOOK = """
import json, os, sys
env = json.load(sys.stdin)
with open(os.path.join(env["state_dir"], "ran.jsonl"), "a") as f:
    f.write(json.dumps(env) + "\\n")
print(json.dumps({"cards": [{"id": "s", "title": "Saved", "subtitle": "alice/2026-03/Weekly.md"}]}))
"""
FAILING_HOOK = """
import json
print(json.dumps({"ok": False, "error": "the folder is missing"}))
"""


def send_ext(scopes=("meeting.meta", "transcript"), label="Archive", also_processed=False):
    hook = {"type": "command", "label": label, "command": [sys.executable, "-I", "${PLUGIN_ROOT}/hook.py"]}
    hooks = {"meeting.send": [hook]}
    if also_processed:
        hooks["meeting.processed"] = [{k: v for k, v in hook.items() if k != "label"}]
    return {"api": 1, "scopes": list(scopes), "hooks": hooks}


class SendCase(ProcessedCase):
    def send_plugin(self, name="archive", code=SEND_HOOK, **kw):
        root = write_plugin(self.dir, name, send_ext(**kw))
        with open(os.path.join(root, "hook.py"), "w") as f:
            f.write(code)
        p = manifest.load_plugin(root)
        plugin_state.enable(p, p.manifest_hash)
        return p

    def mark_processed(self):
        storage.update_meta(self.d, lambda m: m.update(plugins_processed="2026-03-02T11:00:00+01:00"))

    def sends(self):
        return storage.read_meta(self.d).get("sends", {})


class Manifest(SendCase):
    def test_a_meeting_send_hook_needs_a_label(self):
        root = write_plugin(self.dir, "nolabel", send_ext(label=""))
        with self.assertRaises(manifest.PluginError) as cm:
            manifest.load_plugin(root)
        self.assertIn("meeting.send hooks need a label", str(cm.exception))


class Request(SendCase):
    def test_a_processed_meeting_is_sent_now(self):
        self.send_plugin()
        self.mark_processed()
        out = meeting_send.request(self.d, "archive")
        self.assertEqual((out["ok"], out["state"], out["detail"]), (True, "sent", "alice/2026-03/Weekly.md"))
        [run] = self.runs("archive")
        self.assertEqual(run["event"], "meeting.send")
        self.assertEqual(run["meeting"]["title"], "Weekly")
        self.assertEqual(set(run["data"]), {"transcript"})
        sent = self.sends()["archive"]
        self.assertEqual((sent["hook"], sent["state"], sent["detail"]), (0, "sent", "alice/2026-03/Weekly.md"))
        self.assertTrue(sent["at"])
        cards = plugin_live.read_cards(self.d)
        self.assertEqual([(c["event"], c["plugin"]) for c in cards], [("meeting.send", "archive")])

    def test_an_unprocessed_meeting_waits_and_is_sent_once_processed(self):
        self.send_plugin()
        out = meeting_send.request(self.d, "archive")
        self.assertEqual((out["ok"], out["state"]), (True, "pending"))
        self.assertEqual(self.runs("archive"), [])
        self.assertEqual(self.sends()["archive"]["state"], "pending")
        process.process(self.d)
        self.assertEqual(len(self.runs("archive")), 1)
        self.assertEqual(self.sends()["archive"]["state"], "sent")
        process.process(self.d)
        self.assertEqual(len(self.runs("archive")), 1)

    def test_processing_alone_never_sends(self):
        self.send_plugin()
        process.process(self.d)
        self.assertEqual(self.runs("archive"), [])
        self.assertNotIn("sends", storage.read_meta(self.d))

    def test_sending_again_runs_the_hook_again(self):
        self.send_plugin()
        self.mark_processed()
        meeting_send.request(self.d, "archive")
        meeting_send.request(self.d, "archive")
        self.assertEqual(len(self.runs("archive")), 2)

    def test_a_failure_is_kept_with_its_reason(self):
        self.send_plugin(code=FAILING_HOOK)
        self.mark_processed()
        out = meeting_send.request(self.d, "archive")
        self.assertEqual((out["ok"], out["state"]), (False, "error"))
        self.assertIn("the folder is missing", out["error"])
        self.assertEqual(self.sends()["archive"]["state"], "error")
        self.assertIn("the folder is missing", self.sends()["archive"]["error"])

    def test_a_plugin_that_is_not_enabled_changes_nothing(self):
        out = meeting_send.request(self.d, "absent")
        self.assertEqual(out, {"ok": False, "plugin": "absent", "error": "plugin absent is not enabled"})
        self.assertNotIn("sends", storage.read_meta(self.d))

    def test_a_plugin_without_the_hook_is_refused(self):
        self.hook_plugin("cards", "print('{}')")
        out = meeting_send.request(self.d, "cards")
        self.assertEqual(out["error"], "plugin cards has no meeting.send hook 0")

    def test_a_pending_send_whose_plugin_was_disabled_becomes_an_error(self):
        p = self.send_plugin()
        meeting_send.request(self.d, "archive")
        plugin_state.disable(p.name)
        process.process(self.d)
        self.assertEqual(self.sends()["archive"]["state"], "error")
        self.assertEqual(self.sends()["archive"]["error"], "plugin archive is not enabled")

    def test_a_folder_without_meta_is_refused(self):
        self.send_plugin()
        out = meeting_send.request(os.path.join(self.base, "nowhere"), "archive")
        self.assertEqual(out["error"], "not a meeting folder")


class Cli(SendCase):
    def run_cli(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = cli.main(["send", *args])
        return code, json.loads(out.getvalue().splitlines()[-1])

    def test_sends_and_reports_one_json_line(self):
        self.send_plugin()
        self.mark_processed()
        code, out = self.run_cli(self.d, "--plugin", "archive")
        self.assertEqual((code, out["state"], out["plugin"]), (0, "sent", "archive"))

    def test_failure_exits_with_one(self):
        code, out = self.run_cli(self.d, "--plugin", "absent")
        self.assertEqual((code, out["ok"]), (1, False))

    def test_usage(self):
        code, out = self.run_cli(self.d)
        self.assertEqual(code, 2)
        self.assertIn("send <folder> --plugin NAME", out["error"])


if __name__ == "__main__":
    unittest.main()
