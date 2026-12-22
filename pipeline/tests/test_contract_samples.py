import contextlib
import io
import json
import os
import re
import shutil
import subprocess
import tempfile
import unittest
from unittest import mock

import support
from live_case import wav_recording
from test_connections import FakeHomeCase

from tacito import (
    ask_session,
    audio,
    brief,
    cli,
    config,
    engines,
    live,
    llm,
    llm_usage,
    mcp_activity,
    mcp_server,
    storage,
    voices,
)

UPDATE = os.environ.get("TACITO_UPDATE_SAMPLES") == "1"

SINGER = [1.0, 0.2, 0.0, 0.1]
LISTENER = [0.0, 0.1, 1.0, 0.3]

AFTER_REPLY = """```json
{"sections": [
  {"title": "Estado", "points": [
    {"text": "The Acme renewal is on track, pricing is the open point", "note": 2, "minute": "00:00:12"},
    {"text": "Globex wants the new volume tiers", "note": null, "minute": "00:00:30"}]}],
 "tasks": [
  {"text": "Send Bob the Globex pricing sheet", "owner": "Sam Taylor", "due": "2026-12-05", "minute": "00:00:40"},
  {"text": "Confirm the Acme renewal date", "owner": "Alice Martin", "due": null, "minute": "00:00:15"}],
 "touched_goals": [1]}
```"""
EMAIL_REPLY = "Subject: Acme quarterly review follow-up\n\nHi Alice,\n\nBob will send the Globex pricing sheet.\nBest"
BRIEF_REPLY = json.dumps({"brief_md": "Follow up on the Acme renewal.", "goals": ["Close the Acme renewal date"]})
PANEL_REPLY = json.dumps(
    {
        "decisions": [{"text": "Acme renewal moves to January", "minute": "00:00:12"}],
        "tasks": [{"text": "Send the Globex sheet", "owner": "Bob Chen", "minute": 5}],
        "questions": [{"text": "Who confirms the Acme volumes?", "minute": 10}],
    }
)
LIVE_REPLY = "- You are reviewing the Acme renewal\n- Bob sends the Globex sheet"


def model_reply(role: str, system: str, user: str, *, timeout: float) -> str:
    if role == "after":
        return AFTER_REPLY
    if role == "email":
        return EMAIL_REPLY
    if role == "brief":
        return BRIEF_REPLY
    if role == "live" and "decisions" in system:
        return PANEL_REPLY
    return LIVE_REPLY


def check(test: unittest.TestCase, name: str, doc) -> None:
    if UPDATE:
        text = json.dumps(doc, ensure_ascii=False, indent=2).replace(test.meetings, "/path/to/meetings")
        with open(support.SAMPLES_DIR / f"{name}.json", "w", encoding="utf-8") as f:
            f.write(text + "\n")
        return
    test.assertEqual(support.key_paths(doc), support.key_paths(support.sample(name)), name)


def read_json(path: str):
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def read_jsonl(path: str) -> list:
    with open(path, encoding="utf-8") as f:
        return [json.loads(line) for line in f if line.strip()]


class ContractCase(support.IsolatedCase):
    def setUp(self):
        if not os.path.exists(audio.ffmpeg()):
            self.skipTest("no ffmpeg")
        self.tmp = os.path.realpath(tempfile.mkdtemp(prefix="tacito-samples-"))
        self.addCleanup(shutil.rmtree, self.tmp, ignore_errors=True)
        self.meetings = os.path.join(self.tmp, "meetings")
        os.makedirs(self.meetings)
        self.library = os.path.join(self.tmp, "voices.json")
        self.style = os.path.join(self.tmp, "style")
        os.makedirs(self.style)
        with open(os.path.join(self.style, "SKILL.md"), "w", encoding="utf-8") as f:
            f.write("Short sentences")
        support.use_config(
            self,
            {
                "meetings_dir": self.meetings,
                "me": "Sam Taylor",
                "corrections": {},
                "summary": {"enabled": False},
                "internal_domains": ["acme.example"],
                "email": {"style": self.style, "my_email": "sam.taylor@acme.example"},
                "heavy": {"locks": os.path.join(self.tmp, ".locks"), "max": 3, "min_free_memory_pct": 0},
                "voices": {"library": self.library, "min_seconds_learn": 0, "min_seconds_recognize": 0},
                "live": {"chunk_s": 20, "overlap_s": 2, "wait_s": 1, "names": ["Sam"]},
                "engine": "fake",
                "language": "en",
            },
        )
        self.restore(
            voices,
            "diarize",
            lambda wav16, tmp: {
                "turns": [[0.4, 0.95, "SPEAKER_00"], [0.95, 1.6, "SPEAKER_01"]],
                "embeddings": {"SPEAKER_00": SINGER, "SPEAKER_01": LISTENER},
            },
        )
        self.restore(llm, "ask", mock.Mock(side_effect=model_reply))
        self.restore(llm, "converse", mock.Mock(return_value=llm.Reply(LIVE_REPLY)))
        self.restore(live, "LIVE_WINDOWS", dict(live.LIVE_WINDOWS))
        live.LIVE_WINDOWS.update(minute=10.0, five=30.0)
        engines.ENGINES["fake"] = self.engine
        self.addCleanup(engines.ENGINES.pop, "fake", None)

    def restore(self, obj, attr: str, value) -> None:
        self.addCleanup(setattr, obj, attr, getattr(obj, attr))
        setattr(obj, attr, value)

    @staticmethod
    def engine(wav16: str, tmp: str):
        if "room16" in wav16:
            return [{"start": 0.2, "end": 1.5, "text": "we reviewed the Globex proposal in the room"}], "falso"
        if "me16" in wav16:
            return [
                {"start": 0.1, "end": 1.0, "text": "I propose we close the Acme renewal this week with the new volumes"}
            ], "falso"
        return [
            {"start": 0.4, "end": 0.9, "text": "agreed, Globex also needs the pricing sheet before the committee"},
            {"start": 1.0, "end": 1.5, "text": "then Bob sends it and Alice confirms the renewal date with Acme"},
        ], "falso"

    def run_cli(self, *args: str):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            rc = cli.main(list(args))
        return rc, out.getvalue()

    def cli_json(self, *args: str):
        rc, out = self.run_cli(*args)
        self.assertEqual(rc, 0, out)
        return json.loads(out.strip().splitlines()[-1])

    def make_meeting(self, name: str = "2026-12-02_1000_Acme-quarterly-review") -> str:
        d = os.path.join(self.meetings, name)
        os.makedirs(d)
        for track, freq in (("me", 440), ("others", 660)):
            subprocess.run(
                [
                    audio.ffmpeg(),
                    "-v",
                    "error",
                    "-f",
                    "lavfi",
                    "-i",
                    f"sine=frequency={freq}:duration=2",
                    "-ar",
                    "48000",
                    "-ac",
                    "1",
                    "-c:a",
                    "pcm_s16le",
                    os.path.join(d, f"{track}.wav"),
                ],
                check=True,
            )
        storage.save_meta(d, support.sample("meta.created"))
        with open(os.path.join(d, "notes.md"), "w", encoding="utf-8") as f:
            f.write("# Acme renewal\nSend Bob the Globex pricing sheet\n")
        with open(os.path.join(d, "notes.json"), "w", encoding="utf-8") as f:
            json.dump(support.sample("notes"), f)
        return d

    def processed_meeting(self) -> str:
        d = self.make_meeting()
        self.assertEqual(self.cli_json("process", d)["state"], "transcribed")
        return d

    def after_meeting(self) -> str:
        d = self.processed_meeting()
        self.cli_json("after", d)
        return d

    def live_meeting(self) -> str:
        d = os.path.join(self.meetings, "2026-12-03_1700_Globex-kickoff")
        os.makedirs(d)
        for track, freq in (("me", 440), ("others", 660)):
            wav_recording(os.path.join(d, f"{track}.wav"), 80, freq=freq)
        storage.save_meta(
            d,
            {
                "title": "Globex kickoff",
                "state": "recording",
                "app": "Teams",
                "participants": ["Sam Taylor", "Bob Chen"],
            },
        )
        with open(os.path.join(d, "notes.md"), "w", encoding="utf-8") as f:
            f.write("- ask Bob about the Globex sheet\n")
        phrases = {"me": "I will check the Acme numbers", "others": "Sam can you confirm the Globex volumes"}

        def live_engine(wav16, tmp):
            track = "me" if "me16" in wav16 else "others"
            start = int(re.search(r"16-(\d+)\.wav$", wav16).group(1)) / 1000
            duration = audio.wav_duration(wav16)
            segments, k = [], int(start // 5)
            while k * 5 + 1 <= start + duration:
                a = k * 5
                if a >= start:
                    segments.append(
                        {
                            "start": a - start,
                            "end": min(a + 2, start + duration) - start,
                            "text": f"{phrases[track]} {a}",
                        }
                    )
                k += 1
            return segments, "falso"

        engines.ENGINES["fake"] = live_engine
        return d


class MeetingFileSamples(ContractCase):
    def test_meta_created_is_read_and_kept(self):
        created = support.sample("meta.created")
        d = self.processed_meeting()
        processed = storage.read_meta(d)
        self.assertTrue(set(support.key_paths(created)) <= set(support.key_paths(processed)))

    def test_meta_processed(self):
        check(self, "meta.processed", storage.read_meta(self.processed_meeting()))

    def test_meta_of_a_meeting_whose_summary_failed(self):
        d = self.make_meeting()
        with (
            mock.patch.dict(config.current()["summary"], enabled=True),
            mock.patch.object(llm, "ask", side_effect=llm.LLMError("The model failed: 500")),
        ):
            self.cli_json("process", d)
        check(self, "meta.summary-failed", storage.read_meta(d))

    def test_transcript(self):
        check(self, "transcript", read_json(os.path.join(self.processed_meeting(), "transcript.json")))

    def test_voices(self):
        d = self.processed_meeting()
        check(self, "voices", read_json(os.path.join(d, "voices.json")))

    def test_voice_library(self):
        d = self.processed_meeting()
        self.cli_json("name-voices", d, json.dumps({"Speaker 1": "Bob Chen", "Speaker 2": "Alice Martin"}))
        check(self, "voice-library", read_json(self.library))

    def test_notes_are_read_into_the_transcript(self):
        d = self.processed_meeting()
        with open(os.path.join(d, "transcript.md"), encoding="utf-8") as f:
            text = f.read()
        for paragraph in support.sample("notes")["paragraphs"]:
            self.assertIn(paragraph["text"].lstrip("# "), text)

    def test_summary(self):
        check(self, "summary", read_json(os.path.join(self.after_meeting(), "summary.json")))

    def test_brief(self):
        d = self.after_meeting()
        folder = os.path.join(self.meetings, "2026-12-09_1000_Acme-quarterly-review")
        os.makedirs(folder)
        with contextlib.redirect_stdout(io.StringIO()):
            rc = brief.main(
                [
                    "event",
                    "--title",
                    "Acme quarterly review",
                    "--start",
                    "2026-12-09T10:00:00+01:00",
                    "--participants",
                    "alice.martin@acme.example,Bob Chen",
                    "--folder",
                    folder,
                    "--index",
                    config.index_path(),
                ]
            )
        self.assertEqual(rc, 0)
        self.assertTrue(os.path.exists(os.path.join(d, "summary.json")))
        check(self, "brief", read_json(os.path.join(folder, "brief.json")))


class LiveSamples(ContractCase):
    def run_live(self, d: str, *args: str):
        return self.cli_json("live", d, *args)

    def test_live_files(self):
        d = self.live_meeting()
        self.run_live(d, "--transcribe")
        self.run_live(d, "--mode", "summary")
        self.run_live(d, "--mode", "panel")
        live = os.path.join(d, "live")
        check(self, "live-state", read_json(os.path.join(live, "state.json")))
        check(self, "live-segment", read_jsonl(os.path.join(live, "segments.jsonl"))[0])
        check(self, "live-answer", read_jsonl(os.path.join(live, "answers.jsonl"))[0])
        check(self, "live-panel", read_json(os.path.join(live, "panel.json")))
        check(self, "live-mention", read_jsonl(os.path.join(live, "mentions.jsonl"))[0])


class StdoutSamples(ContractCase):
    def test_process(self):
        check(self, "stdout-process", self.cli_json("process", self.make_meeting()))

    def test_list_and_search(self):
        self.processed_meeting()
        check(self, "stdout-list", self.cli_json("list", "--json"))
        check(self, "stdout-search", self.cli_json("search", "renewal", "--json"))

    def test_import(self):
        room_wav = os.path.join(self.tmp, "room.wav")
        subprocess.run(
            [
                audio.ffmpeg(),
                "-v",
                "error",
                "-f",
                "lavfi",
                "-i",
                "sine=frequency=440:duration=2",
                "-ar",
                "48000",
                "-ac",
                "1",
                room_wav,
            ],
            check=True,
        )
        check(
            self,
            "stdout-import",
            self.cli_json(
                "import",
                room_wav,
                "--title",
                "Globex kickoff",
                "--project",
                "Globex",
                "--start",
                "2026-12-03T09:00:00+01:00",
                "--participants",
                "Alice Martin,Bob Chen",
            ),
        )

    def test_name_voices(self):
        d = self.processed_meeting()
        check(self, "stdout-name-voices", self.cli_json("name-voices", d, json.dumps({"Speaker 1": "Bob Chen"})))

    def test_after_task_and_email(self):
        d = self.processed_meeting()
        check(self, "stdout-after", self.cli_json("after", d))
        check(self, "stdout-task", self.cli_json("task", d, "1", "--done", "true"))
        check(self, "stdout-email", self.cli_json("email", d))

    def test_ask_and_glossary(self):
        d = self.processed_meeting()
        asked = self.cli_json("ask", "What did we agree with Acme?", "--folder", d, "--session", "sample-chat-1")
        self.addCleanup(ask_session.end, "sample-chat-1")
        check(self, "stdout-ask", asked)
        check(self, "stdout-glossary", self.cli_json("glossary", "add", "Globex"))

    def test_usage_and_models(self):
        call = llm_usage.Call("ask", "claude-code", "haiku", 2.5, 900, 120, True, llm.Usage(310, 42, 0, 0.0012))
        with mock.patch.object(llm_usage, "LOG", os.path.join(self.tmp, "usage.jsonl")):
            llm_usage.record(call)
            check(self, "stdout-usage", self.cli_json("usage", "--days", "30"))
        check(self, "stdout-models", self.cli_json("models", "--provider", "claude-code"))

    def test_live_commands(self):
        d = self.live_meeting()
        check(self, "stdout-live-transcribe", self.cli_json("live", d, "--transcribe"))
        check(self, "stdout-live-mode", self.cli_json("live", d, "--mode", "summary"))
        check(self, "stdout-live-panel", self.cli_json("live", d, "--mode", "panel"))
        check(self, "stdout-live-segments", self.cli_json("live", d, "--segments"))

    def test_brief_event_and_day(self):
        self.after_meeting()
        argv = [
            "event",
            "--title",
            "Acme quarterly review",
            "--start",
            "2026-12-09T10:00:00+01:00",
            "--participants",
            "alice.martin@acme.example",
            "--index",
            config.index_path(),
        ]
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(brief.main(argv), 0)
        check(self, "stdout-brief-event", json.loads(out.getvalue()))
        agenda = str(support.SAMPLES_DIR / "today-agenda.json")
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(
                brief.main(["day", "--date", "2026-12-02", "--agenda", agenda, "--index", config.index_path()]), 0
            )
        check(self, "stdout-brief-day", json.loads(out.getvalue()))

    def test_mcp_person(self):
        self.after_meeting()
        check(
            self,
            "stdout-mcp-person",
            mcp_server.person(mcp_server.Sources(config.index_path(), config.meetings_dir()), {"name": "Alice Martin"}),
        )


class SettingsAndPluginSamples(support.IsolatedCase):
    def setUp(self):
        super().setUp()
        import fake_keyring

        tmp = os.path.realpath(tempfile.mkdtemp(prefix="tacito-gallery-"))
        self.addCleanup(shutil.rmtree, tmp, ignore_errors=True)
        self.plugins = os.path.join(tmp, "plugins")
        plugins = {"dir": self.plugins, "state": os.path.join(tmp, "state.json"), "data": os.path.join(tmp, "data")}
        support.use_config(self, {"me": "Sam Taylor", "plugins": plugins})
        fake_keyring.install(self)
        env = mock.patch.dict(os.environ)
        env.start()
        self.addCleanup(env.stop)
        os.environ.pop("ANTHROPIC_API_KEY", None)
        claude = mock.patch.object(llm, "claude_bin", return_value="/usr/local/bin/claude")
        claude.start()
        self.addCleanup(claude.stop)

    def cli_json(self, *args: str):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(cli.main(list(args)), 0, out.getvalue())
        return json.loads(out.getvalue().strip().splitlines()[-1])

    def check(self, name: str, doc) -> None:
        from tacito.plugins import gallery

        if UPDATE:
            text = json.dumps(doc, ensure_ascii=False, indent=2)
            text = text.replace(self.plugins, "/path/to/plugins").replace(
                gallery.bundled_dir(), "/path/to/tacito/plugins"
            )
            with open(support.SAMPLES_DIR / f"{name}.json", "w", encoding="utf-8") as f:
                f.write(text + "\n")
            return
        self.assertEqual(support.key_paths(doc), support.key_paths(support.sample(name)), name)

    def test_settings(self):
        self.check("stdout-settings", self.cli_json("settings", "get"))

    def test_plugins_catalog_and_list(self):
        self.check("stdout-plugins-catalog", self.cli_json("plugins", "catalog", "--json"))
        self.cli_json("plugins", "install", "linear")
        self.check("stdout-plugins-list", self.cli_json("plugins", "list", "--json"))

    def test_send(self):
        library = os.path.join(os.path.dirname(self.plugins), "Contoso", "Reunión semanal")
        meeting = os.path.join(os.path.dirname(self.plugins), "2026-12-02_1000_Acme quarterly review")
        os.makedirs(library)
        os.makedirs(meeting)
        with open(os.path.join(meeting, "meta.json"), "w", encoding="utf-8") as f:
            json.dump({**support.sample("meta.processed"), "plugins_processed": "2026-12-02T11:00:00+01:00"}, f)
        with open(os.path.join(meeting, "transcript.json"), "w", encoding="utf-8") as f:
            json.dump(support.sample("transcript"), f)
        self.cli_json("plugins", "install", "sharepoint")
        for key, value in (("FOLDER", library), ("PERSON", "alice")):
            with mock.patch("sys.stdin", io.StringIO(value)):
                self.cli_json("plugins", "config", "sharepoint", key)
        listed = self.cli_json("plugins", "list", "--json")["plugins"]
        digest = next(p["hash"] for p in listed if p["name"] == "sharepoint")
        self.cli_json("plugins", "enable", "sharepoint", "--hash", digest)
        self.check("stdout-send", self.cli_json("send", meeting, "--plugin", "sharepoint"))
        written = os.path.join(library, *support.sample("stdout-send")["detail"].split("/"))
        with open(written, encoding="utf-8") as f:
            self.assertIn('title: "Acme quarterly review"', f.read())


class ConnectionsSample(FakeHomeCase):
    def test_connections(self):
        self.put(".claude.json", {"mcpServers": {"tacito": {}}})
        with mock.patch.object(mcp_activity, "_now", return_value="2026-12-02T09:00:00+01:00"):
            mcp_activity.record("claude-code", "2.1.0")
            mcp_activity.record("claude-code", "2.1.0", "search_meetings")
            mcp_activity.record("my-agent", None)
        doc = self.result()
        if UPDATE:
            text = json.dumps(doc, ensure_ascii=False, indent=2).replace(self.home, "/Users/me")
            with open(support.SAMPLES_DIR / "stdout-connections.json", "w", encoding="utf-8") as f:
                f.write(text + "\n")
            return
        self.assertEqual(support.key_paths(doc), support.key_paths(support.sample("stdout-connections")))
        self.assertEqual(
            [c["id"] for c in doc["clients"]], [c["id"] for c in support.sample("stdout-connections")["clients"]]
        )


class CardSamples(support.IsolatedCase):
    def test_cards_file_written_from_a_plugin_card_matches_the_sample(self):
        from tacito.plugins import events, live

        tmp = tempfile.mkdtemp(prefix="tacito-cards-")
        self.addCleanup(shutil.rmtree, tmp, ignore_errors=True)
        os.makedirs(os.path.join(tmp, "live"))
        plugin_card = {
            k: v for k, v in support.sample("legacy-minute/live-cards")[0].items() if k not in ("plugin", "event")
        }
        cards = events.clean_cards([plugin_card], plugin="issue-keys", event="live.segments")
        live.store_cards(tmp, cards)
        written = read_json(os.path.join(tmp, "live", "cards.json"))
        self.assertEqual(written, support.sample("live-cards"))


class AppWrittenSamples(support.IsolatedCase):
    def test_agenda_is_read_by_the_daily_brief(self):
        events = brief.agenda_from_json(str(support.SAMPLES_DIR / "today-agenda.json"), brief.date(2026, 12, 2))
        self.assertEqual([e.title for e in events], ["Acme quarterly follow-up", "Globex kickoff"])

    def test_config_sample_matches_the_example_and_is_known_to_the_pipeline(self):
        sample = support.sample("config")
        example = read_json(str(support.SAMPLES_DIR.parents[1] / "config.example.json"))
        self.assertEqual(support.key_paths(sample), support.key_paths(example))
        app_only = {
            "python",
            "prompt",
            "system_audio",
            "use_meeting_microphone",
            "detect_after_s",
            "end_after_s",
            "min_seconds",
            "max_hours",
            "use_calendar",
            "calendar_margin_min",
            "ignored_calendars",
            "apps",
        }
        unknown = support.key_paths(sample) - support.key_paths(config.DEFAULTS) - app_only
        self.assertEqual(unknown, set())


if __name__ == "__main__":
    unittest.main()
