import contextlib
import io
import json
import os
import shutil
import tempfile
import unittest
from unittest import mock

import support

from tacito import cli, cli_after, cli_meetings, cli_renames, config, live, process, storage


def run(*argv):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        code = cli.main(list(argv))
    return code, out.getvalue(), err.getvalue()


class DispatchTests(support.IsolatedCase):
    def test_no_arguments_print_the_usage(self):
        code, out, _ = run()
        self.assertEqual(code, 0)
        self.assertIn("python -m tacito process", out)

    def test_unknown_command_prints_the_usage_and_fails(self):
        code, out, _ = run("nonexistent")
        self.assertEqual(code, 2)
        self.assertIn("Tácito pipeline", out)

    def test_old_command_names_explain_the_rename(self):
        for old, new in cli_renames.RENAMED.items():
            with self.subTest(command=old):
                code, out, err = run(old, "/tmp/some-folder")
                self.assertEqual((code, out), (2, ""))
                self.assertIn(f"unknown command '{old}' (renamed to '{new}')", err)
                self.assertIn(new, cli.COMMANDS)

    def test_old_subcommands_and_options_explain_the_rename(self):
        cases = [
            (("brief", "dia", "--enviar"), "unknown command 'brief dia' (renamed to 'brief day')"),
            (("brief", "evento", "--titulo", "x"), "unknown command 'brief evento' (renamed to 'brief event')"),
            (("brief", "day", "--enviar"), "unknown option '--enviar' (renamed to '--send')"),
            (
                ("brief", "event", "--title", "x", "--inicio", "2026-12-02T10:00"),
                "unknown option '--inicio' (renamed to '--start')",
            ),
            (("process", "/tmp/some-folder", "--forzar"), "unknown option '--forzar' (renamed to '--force')"),
            (("import", "a.m4a", "--titulo", "T"), "unknown option '--titulo' (renamed to '--title')"),
            (
                ("live", "/tmp/some-folder", "--transcribir"),
                "unknown option '--transcribir' (renamed to '--transcribe')",
            ),
            (("live", "/tmp/some-folder", "--modo", "panel"), "unknown option '--modo' (renamed to '--mode')"),
            (("task", "/tmp/some-folder", "1", "--hecha", "true"), "unknown option '--hecha' (renamed to '--done')"),
        ]
        for argv, message in cases:
            with self.subTest(argv=argv):
                code, out, err = run(*argv)
                self.assertEqual((code, out, err.strip()), (2, "", message))

    def test_free_text_that_looks_like_an_old_option_is_not_a_rename(self):
        self.assertIsNone(
            cli_renames.renamed_hint(["live", "/tmp/some-folder", "--mode", "free", "--question", "--modo"])
        )
        self.assertIsNone(cli_renames.renamed_hint(["import", "a.m4a", "--title", "--titulo", "--project", "P"]))
        self.assertIsNone(cli_renames.renamed_hint(["search", "--forzar"]))

    def test_every_renamed_option_points_at_one_the_cli_documents(self):
        for command, options in cli_renames.RENAMED_OPTIONS.items():
            self.assertIn(command, cli.COMMANDS)
            for new in options.values():
                self.assertIn(new, cli.USAGE, new)

    def test_commands_that_need_arguments_fail_with_the_usage(self):
        for command in ("process", "import", "notes", "name-voices"):
            with self.subTest(command=command):
                code, out, _ = run(command)
                self.assertEqual((code, "python -m tacito" in out), (2, True))

    def test_a_dangling_or_invalid_limit_flag_is_a_usage_error(self):
        for argv in (("list", "-n"), ("search", "text", "-n"), ("list", "-n", "many")):
            with self.subTest(argv=argv):
                code, out, _ = run(*argv)
                self.assertEqual((code, "python -m tacito" in out), (2, True))

    def test_every_documented_command_is_registered(self):
        documented = {
            "process",
            "pending",
            "index",
            "search",
            "list",
            "import",
            "notes",
            "name-voices",
            "doctor",
            "live",
            "after",
            "task",
            "email",
            "send",
            "tasks",
            "plugins",
            "brief",
            "ask",
            "glossary",
            "settings",
            "mcp",
            "migrate",
            "usage",
            "models",
            "connections",
        }
        self.assertEqual(set(cli.COMMANDS), documented)
        for name in documented:
            self.assertIn(f"python -m tacito {name}", cli.USAGE)

    def test_live_gets_its_arguments_untouched(self):
        self.assertIs(cli.COMMANDS["live"], live.main_live)

    def test_commands_without_meetings_answer_with_json(self):
        support.use_config(self, {"meetings_dir": tempfile.mkdtemp(prefix="tacito-cli-")})
        self.addCleanup(shutil.rmtree, config.meetings_dir(), ignore_errors=True)
        rows = {"pending": ["--json"], "list": ["--json"], "search": ["renewal", "--json"]}
        for command, args in rows.items():
            with self.subTest(command=command):
                code, out, _ = run(command, *args)
                self.assertEqual((code, json.loads(out)), (0, []))

    def test_after_commands_answer_with_ok_and_error_keys(self):
        for command, args in {"after": [], "task": ["1", "--done", "true"], "email": []}.items():
            with self.subTest(command=command):
                code, out, _ = run(command, "/no/such/folder", *args)
                result = json.loads(out.splitlines()[-1])
                self.assertEqual((code, result["ok"], set(result)), (1, False, {"ok", "error"}))

    def test_old_import_options_are_not_accepted(self):
        code, _, err = run("import", "/tmp/a.wav", "--titulo", "T", "--proyecto", "P")
        self.assertEqual(code, 2)
        self.assertEqual(err.strip(), "unknown option '--titulo' (renamed to '--title')")

    def test_process_prints_the_summary_line(self):
        with mock.patch.object(process, "process", return_value={"state": "transcribed", "title": "T"}):
            code, out, _ = run("process", "/tmp/some-folder", "--json")
        self.assertEqual(code, 0)
        folder = os.path.abspath("/tmp/some-folder")
        self.assertEqual(json.loads(out), {"folder": folder, "state": "transcribed", "title": "T"})

    def test_a_failed_transcription_counts_a_retry_and_reports_it(self):
        with tempfile.TemporaryDirectory() as d:
            storage.save_meta(d, {"state": "error", "title": "Weekly"})
            with mock.patch.object(process, "process", side_effect=process.TranscriptionFailed("engine exploded")):
                code, out, err = run("process", d)
            self.assertEqual(code, 1)
            self.assertEqual(storage.read_meta(d)["retries"], 1)
            self.assertEqual(
                json.loads(out),
                {"folder": d, "state": "error", "title": "Weekly", "error": "TranscriptionFailed: engine exploded"},
            )
            self.assertIn("TranscriptionFailed: engine exploded", err)

    def test_a_failure_after_the_transcription_is_reported_without_a_retry(self):
        with tempfile.TemporaryDirectory() as d:
            storage.save_meta(d, {"state": "transcribed"})
            with mock.patch.object(process, "process", side_effect=KeyError("text")):
                code, out, err = run("process", d)
            self.assertEqual(code, 1)
            self.assertNotIn("retries", storage.read_meta(d))
            self.assertEqual(json.loads(out)["error"], "KeyError: 'text'")
            self.assertIn("KeyError: 'text'", err)

    def test_processing_a_missing_folder_says_why(self):
        with tempfile.TemporaryDirectory() as parent:
            missing = os.path.join(parent, "gone")
            code, out, err = run("process", missing)
        self.assertEqual(code, 1)
        self.assertEqual(json.loads(out)["folder"], missing)
        self.assertIn("FileNotFoundError", json.loads(out)["error"])
        self.assertIn("FileNotFoundError", err)
        self.assertFalse(os.path.exists(missing))

    def test_a_retry_that_cannot_be_counted_is_logged(self):
        with (
            tempfile.TemporaryDirectory() as d,
            mock.patch.object(process, "process", side_effect=process.TranscriptionFailed("x")),
        ):
            code, out, err = run("process", d)
        self.assertEqual((code, json.loads(out)["title"]), (1, None))
        self.assertIn("could not count the retry", err)

    def test_import_takes_option_values_as_they_are(self):
        with mock.patch.object(
            cli_meetings.recording_import, "import_recording", return_value=("/m", {"state": "recorded", "title": "-x"})
        ) as importer:
            code, out, _ = run("import", "a.m4a", "--title", "-x", "--project", "--y", "--json")
        self.assertEqual((code, json.loads(out)["title"]), (0, "-x"))
        self.assertEqual(importer.call_args.args[0].project, "--y")

    def test_import_without_title_or_project_prints_its_own_usage(self):
        for argv in (("import", "a.m4a", "--project", "P"), ("import", "a.m4a", "--title", "T"), ("import", "a", "b")):
            with self.subTest(argv=argv):
                code, out, err = run(*argv)
                self.assertEqual((code, out), (2, ""))
                self.assertIn("python -m tacito import <audio_file>", err)

    def test_task_with_a_malformed_line_answers_the_usage_as_json(self):
        for args in (["x"], ["1", "--done", "maybe"], ["-1", "--done", "true"], ["1", "--done"]):
            with self.subTest(args=args):
                code, out, _ = run("task", "/no/such/folder", *args)
                self.assertEqual((code, json.loads(out)), (1, {"ok": False, "error": f"usage: {cli_after.TASK_USAGE}"}))

    def test_after_commands_report_errors_as_json(self):
        code, out, _ = run("task", "/no/such/folder", "1", "--done", "true")
        self.assertEqual((code, json.loads(out)["ok"]), (1, False))


if __name__ == "__main__":
    unittest.main()
