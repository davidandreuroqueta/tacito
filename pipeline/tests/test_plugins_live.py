import contextlib
import dataclasses
import importlib.util
import io
import json
import os
import sys
import time
import unittest
from unittest import mock

from test_plugins_host import HostCase
from test_plugins_manifest import write_plugin

from tacito import cli, exclusive_lock, heavy, live_transcribe, processes
from tacito.plugins import child_processes, host, launch, live, manifest, runner
from tacito.plugins import state as plugin_state

HERE = os.path.dirname(os.path.abspath(__file__))
FAKE_SERVER = os.path.join(HERE, "fake_mcp_server.py")
ISSUE_KEYS = os.path.join(os.path.dirname(os.path.dirname(HERE)), "plugins", "examples", "issue-keys")
SDK = unittest.skipUnless(importlib.util.find_spec("mcp"), "needs: uv sync --project pipeline")
RECORDER = """
import json, os, sys
env = json.load(sys.stdin)
with open(os.path.join(env["state_dir"], "calls.jsonl"), "a") as f:
    f.write(json.dumps(env["data"]) + "\\n")
if os.path.exists("fail"):
    sys.exit(2)
cards = json.load(open("cards.json")) if os.path.exists("cards.json") else []
print(json.dumps({"cards": cards}))
"""


def live_ext(scopes=("segments",)):
    hook = {"type": "command", "command": [sys.executable, "-I", "${PLUGIN_ROOT}/hook.py"]}
    return {"api": 1, "scopes": list(scopes), "hooks": {"live.segments": [hook]}}


class LiveCase(HostCase):
    def setUp(self):
        super().setUp()
        self.d = self.meeting("2026-03-02_1000_Weekly")

    def meeting(self, name):
        d = os.path.join(self.base, name)
        os.makedirs(os.path.join(d, "live"))
        return d

    def add_segment(self, t0, text, *, speaker="others", d=None):
        with open(os.path.join(d or self.d, "live", "segments.jsonl"), "a", encoding="utf-8") as f:
            f.write(json.dumps({"start": t0, "end": t0 + 4.0, "speaker": speaker, "text": text}) + "\n")

    def recorder(self, name, scopes=("segments",)):
        root = write_plugin(self.dir, name, live_ext(scopes))
        with open(os.path.join(root, "hook.py"), "w") as f:
            f.write(RECORDER)
        p = manifest.load_plugin(root)
        plugin_state.enable(p, p.manifest_hash)
        return p

    def set_cards(self, p, cards):
        with open(os.path.join(p.root, "cards.json"), "w") as f:
            json.dump(cards, f)

    def calls(self, name):
        path = os.path.join(self.data, name, "calls.jsonl")
        if not os.path.exists(path):
            return []
        with open(path) as f:
            return [json.loads(line) for line in f]

    def state(self, d=None):
        with open(os.path.join(d or self.d, "live", "plugins.json")) as f:
            return json.load(f)


class BatchTests(LiveCase):
    def test_batch_only_new_segments(self):
        p = self.recorder("rec")
        self.add_segment(3.0, "Alice Martin opens the meeting", speaker="me")
        self.add_segment(9.0, "Bob Chen joins")
        live.live_cards(self.d, plugins=[p])
        self.add_segment(20.0, "Sam Taylor asks about Globex")
        live.live_cards(self.d, plugins=[p])
        live.live_cards(self.d, plugins=[p])
        segments = [c["segments"] for c in self.calls("rec")]
        self.assertEqual([len(s) for s in segments], [2, 1])
        self.assertEqual(
            segments[0][0], {"speaker": "me", "start": 3.0, "end": 7.0, "text": "Alice Martin opens the meeting"}
        )
        self.assertEqual(self.state()["dispatched"], ["3.0|me", "9.0|others", "20.0|others"])

    def test_runs_outside_live_lock_and_heavy_semaphore(self):
        p = self.recorder("rec")
        self.add_segment(3.0, "Bob Chen joins")
        with (
            mock.patch.object(live_transcribe, "_live_lock", side_effect=AssertionError("live lock")),
            mock.patch.object(heavy, "heavy_slot", side_effect=AssertionError("heavy slot")),
            mock.patch.object(live_transcribe, "catch_up", side_effect=AssertionError("transcribe")),
        ):
            out = live.live_cards(self.d, plugins=[p])
        self.assertTrue(out["ok"])
        self.assertEqual(len(self.calls("rec")), 1)

    def test_plugin_without_segments_scope_gets_no_text(self):
        p = self.recorder("blind", scopes=())
        self.add_segment(3.0, "Alice Martin mentions Acme")
        live.live_cards(self.d, plugins=[p])
        self.assertEqual(self.calls("blind"), [{}])

    def test_no_new_segments_runs_nothing(self):
        p = self.recorder("rec")
        out = live.live_cards(self.d, plugins=[p])
        self.assertEqual((out, self.calls("rec")), ({"ok": True, "mode": "cards", "cards": []}, []))

    def test_busy_dispatch_returns_stored_cards_without_running(self):
        p = self.recorder("rec")
        self.add_segment(3.0, "Bob Chen joins")
        live.store_cards(self.d, [{"plugin": "rec", "id": "A", "at_s": 1.0}])
        with open(os.path.join(self.d, "live", ".plugins.lock"), "a+") as f:
            self.assertTrue(exclusive_lock.acquire(f, blocking=False))
            out = live.live_cards(self.d, plugins=[p])
        self.assertEqual([c["id"] for c in out["cards"]], ["A"])
        self.assertEqual(self.calls("rec"), [])


class CardTests(LiveCase):
    def test_cards_persisted_and_deduplicated(self):
        p = self.recorder("rec")
        self.set_cards(p, [{"id": "A", "title": "Acme renewal"}])
        self.add_segment(30.0, "Acme renewal")
        live.live_cards(self.d, plugins=[p])
        self.set_cards(p, [{"id": "A", "title": "Acme renewal signed", "url": "javascript:alert(1)"}])
        self.add_segment(60.0, "signed")
        out = live.live_cards(self.d, plugins=[p])
        self.assertEqual(len(out["cards"]), 1)
        card = out["cards"][0]
        self.assertEqual(
            (card["plugin"], card["event"], card["id"], card["title"], card["url"]),
            ("rec", "live.segments", "A", "Acme renewal signed", None),
        )
        self.assertEqual(live.read_cards(self.d), out["cards"])

    def test_the_card_of_another_event_does_not_replace_the_live_one(self):
        live_card = {"plugin": "a", "event": "live.segments", "id": "ACME-1", "at_s": 5.0}
        later = {"plugin": "a", "event": "meeting.processed", "id": "ACME-1", "at_s": 5.0}
        live.store_cards(self.d, [live_card])
        self.assertEqual(live.store_cards(self.d, [later]), [live_card, later])
        self.assertEqual(live.store_cards(self.d, [{**later, "title": "x"}]), [live_card, {**later, "title": "x"}])

    def test_store_cards_orders_by_at_s_and_caps(self):
        live.store_cards(
            self.d, [{"plugin": "a", "id": "late", "at_s": 90.0}, {"plugin": "a", "id": "none", "at_s": None}]
        )
        cards = live.store_cards(self.d, [{"plugin": "b", "id": "late", "at_s": 5.0}])
        self.assertEqual([(c["plugin"], c["id"]) for c in cards], [("b", "late"), ("a", "late"), ("a", "none")])
        many = [{"plugin": "c", "id": str(i), "at_s": float(i)} for i in range(live.MAX_STORED_CARDS + 5)]
        self.assertEqual(len(live.store_cards(self.d, many)), live.MAX_STORED_CARDS)

    def test_cards_stored_with_minute_are_read_and_rewritten_as_at_s(self):
        with open(os.path.join(self.d, "live", "cards.json"), "w", encoding="utf-8") as f:
            json.dump([{"plugin": "a", "id": "old", "minute": 30.0}], f)
        self.assertEqual(live.read_cards(self.d), [{"plugin": "a", "id": "old", "at_s": 30.0}])
        cards = live.store_cards(self.d, [{"plugin": "a", "id": "new", "at_s": 10.0}])
        self.assertEqual([(c["id"], c["at_s"]) for c in cards], [("new", 10.0), ("old", 30.0)])

    def test_read_cards_tolerates_missing_or_corrupt_file(self):
        self.assertEqual(live.read_cards(self.d), [])
        with open(os.path.join(self.d, "live", "cards.json"), "w") as f:
            f.write("{not json")
        self.assertEqual(live.read_cards(self.d), [])

    def test_legacy_live_folder_is_used_for_segments_and_cards(self):
        d = os.path.join(self.base, "2026-03-03_1000_Old")
        legacy_dir = os.path.join(d, "vivo")
        os.makedirs(legacy_dir)
        with open(os.path.join(legacy_dir, "tramos.jsonl"), "w", encoding="utf-8") as f:
            f.write(json.dumps({"t0": 3.0, "t1": 7.0, "quien": "Otros", "texto": "ACME-1"}) + "\n")
        live.store_cards(d, [{"plugin": "a", "id": "x", "at_s": 1.0}])
        self.assertFalse(os.path.exists(os.path.join(d, "live")))
        self.assertEqual([c["id"] for c in live.read_cards(d)], ["x"])
        self.assertEqual(live._Dispatch(d, time.monotonic).fresh, ["3.0|others"])

    def test_an_unknown_file_in_live_is_left_untouched(self):
        path = os.path.join(self.d, "live", "issue-keys.json")
        with open(path, "w") as f:
            f.write('[{"key": "ACME-31"}]')
        p = self.recorder("rec")
        self.add_segment(3.0, "Bob Chen joins")
        out = live.live_cards(self.d, plugins=[p])
        self.assertEqual(out["cards"], [])
        with open(path) as f:
            self.assertEqual(f.read(), '[{"key": "ACME-31"}]')


class FailureTests(LiveCase):
    def test_three_failures_silence_plugin_for_meeting(self):
        p = self.recorder("bad")
        open(os.path.join(p.root, "fail"), "w").close()
        for i in range(4):
            self.add_segment(float(i * 10), f"segment {i}")
            live.live_cards(self.d, plugins=[p])
        self.assertEqual(len(self.calls("bad")), 3)
        self.assertEqual(self.state()["failures"], {"bad": 3})
        self.assertEqual(plugin_state.last_error("bad")["error"], "exit 2")
        other = self.meeting("2026-03-03_1000_Retro")
        self.add_segment(1.0, "Alice Martin", d=other)
        live.live_cards(other, plugins=[p])
        self.assertEqual(len(self.calls("bad")), 4)

    def test_failed_batch_is_retried_on_the_next_call(self):
        p = self.recorder("flaky")
        self.set_cards(p, [{"id": "A", "title": "Acme"}])
        flag = os.path.join(p.root, "fail")
        open(flag, "w").close()
        self.add_segment(3.0, "Acme renewal")
        self.assertEqual(live.live_cards(self.d, plugins=[p])["cards"], [])
        self.assertEqual(self.state()["deferred"], {"flaky#0": ["3.0|others"]})
        os.remove(flag)
        self.add_segment(9.0, "more")
        out = live.live_cards(self.d, plugins=[p])
        self.assertEqual(
            [[s["text"] for s in c["segments"]] for c in self.calls("flaky")],
            [["Acme renewal"], ["Acme renewal", "more"]],
        )
        self.assertEqual(([c["id"] for c in out["cards"]], self.state()["deferred"]), (["A"], {}))
        live.live_cards(self.d, plugins=[p])
        self.assertEqual(len(self.calls("flaky")), 2)

    def test_failed_batch_is_retried_without_new_segments_until_silenced(self):
        p = self.recorder("bad")
        open(os.path.join(p.root, "fail"), "w").close()
        self.add_segment(3.0, "Acme renewal")
        for _ in range(live.MAX_FAILURES + 2):
            live.live_cards(self.d, plugins=[p])
        self.assertEqual(len(self.calls("bad")), live.MAX_FAILURES)
        self.assertEqual((self.state()["failures"], self.state()["deferred"]), ({"bad": live.MAX_FAILURES}, {}))

    def match_plugin(self):
        ext = {
            "api": 1,
            "scopes": ["segments"],
            "hooks": {
                "live.segments": [
                    {
                        "type": "mcp_tool",
                        "server": "s",
                        "tool": "lookup",
                        "match": "ACME-\\d+",
                        "input": {"key": "{{match}}"},
                    }
                ]
            },
        }
        root = write_plugin(self.dir, "m", ext, servers={"s": {"command": sys.executable, "args": ["-I", "server.py"]}})
        p = manifest.load_plugin(root)
        plugin_state.enable(p, p.manifest_hash)
        return p

    def test_a_reference_that_does_not_exist_keeps_the_other_cards(self):
        p = self.match_plugin()
        self.add_segment(3.0, "ACME-1 and ACME-404")
        answers = [{"cards": [{"id": "ACME-1"}]}, launch.AnswerError("tool error: not found")]
        with mock.patch.object(runner, "call_tools", return_value=answers) as call:
            out = live.live_cards(self.d, plugins=[p])
            live.live_cards(self.d, plugins=[p])
        call.assert_called_once()
        self.assertEqual([c["id"] for c in out["cards"]], ["ACME-1"])
        self.assertEqual((self.state()["seen"], self.state()["deferred"]), ({"m#0": ["ACME-1"]}, {}))
        self.assertEqual(plugin_state.last_error("m")["error"], "tool error: not found")

    def test_references_that_do_not_exist_never_silence_the_plugin(self):
        p = self.match_plugin()
        answers = [[launch.AnswerError("tool error: not found")]] * (live.MAX_FAILURES + 1)
        with mock.patch.object(runner, "call_tools", side_effect=answers) as call:
            for n in range(live.MAX_FAILURES + 1):
                self.add_segment(n * 10.0, f"ACME-{n}")
                live.live_cards(self.d, plugins=[p])
        self.assertEqual((call.call_count, self.state()["failures"]), (live.MAX_FAILURES + 1, {"m": 0}))

    def test_only_the_calls_without_an_answer_are_repeated(self):
        p = self.match_plugin()
        self.add_segment(3.0, "ACME-1")
        self.add_segment(9.0, "ACME-2")
        answers = [
            [{"cards": [{"id": "ACME-1"}]}, runner.HookError("timed out after 10 s")],
            [{"cards": [{"id": "ACME-2"}]}],
        ]
        with mock.patch.object(runner, "call_tools", side_effect=answers) as call:
            live.live_cards(self.d, plugins=[p])
            self.assertEqual((self.state()["failures"], self.state()["deferred"]), ({"m": 0}, {"m#0": ["9.0|others"]}))
            out = live.live_cards(self.d, plugins=[p])
        self.assertEqual([c[1] for c in call.call_args.args[2]], [{"key": "ACME-2"}])
        self.assertEqual([c["id"] for c in out["cards"]], ["ACME-1", "ACME-2"])

    def test_a_server_that_never_answers_is_silenced_even_with_wrong_references(self):
        p = self.match_plugin()
        self.add_segment(3.0, "ACME-404 and ACME-1")
        answers = [launch.AnswerError("tool error: not found"), runner.HookError("timed out after 10 s")]
        with mock.patch.object(runner, "call_tools", return_value=answers) as call:
            for _ in range(live.MAX_FAILURES + 2):
                live.live_cards(self.d, plugins=[p])
        self.assertEqual((call.call_count, self.state()["failures"]), (live.MAX_FAILURES, {"m": live.MAX_FAILURES}))

    def test_failed_match_hook_keeps_its_matches_unseen(self):
        p = self.match_plugin()
        self.add_segment(3.0, "ACME-1 and ACME-2")
        answers = [
            [runner.HookError("timed out after 10 s")] * 2,
            [{"cards": [{"id": "ACME-1"}]}, {"cards": [{"id": "ACME-2"}]}],
        ]
        with mock.patch.object(runner, "call_tools", side_effect=answers) as call:
            self.assertEqual(live.live_cards(self.d, plugins=[p])["cards"], [])
            self.assertEqual((self.state()["seen"], self.state()["deferred"]), ({}, {"m#0": ["3.0|others"]}))
            out = live.live_cards(self.d, plugins=[p])
        self.assertEqual([c[1] for c in call.call_args.args[2]], [{"key": "ACME-1"}, {"key": "ACME-2"}])
        self.assertEqual([c["id"] for c in out["cards"]], ["ACME-1", "ACME-2"])
        self.assertEqual((self.state()["seen"], self.state()["deferred"]), ({"m#0": ["ACME-1", "ACME-2"]}, {}))

    def test_success_resets_failure_count(self):
        p = self.recorder("flaky")
        flag = os.path.join(p.root, "fail")
        for i, fails in enumerate((True, True, False, True, True)):
            if fails:
                open(flag, "w").close()
            elif os.path.exists(flag):
                os.remove(flag)
            self.add_segment(float(i * 10), f"segment {i}")
            live.live_cards(self.d, plugins=[p])
        self.assertEqual(self.state()["failures"], {"flaky": 2})

    def test_failure_does_not_break_cards_command(self):
        p = self.recorder("rec")
        self.set_cards(p, [{"id": "A", "title": "Acme"}])
        self.add_segment(3.0, "Acme")
        live.live_cards(self.d, plugins=[p])
        open(os.path.join(p.root, "fail"), "w").close()
        self.add_segment(9.0, "more")
        out = live.live_cards(self.d, plugins=[p])
        self.assertEqual((out["ok"], [c["id"] for c in out["cards"]]), (True, ["A"]))
        self.assertEqual(self.state()["dispatched"], ["3.0|others", "9.0|others"])


class BudgetTests(LiveCase):
    def test_hook_over_budget_keeps_its_batch_for_next_call(self):
        first, second = self.recorder("first"), self.recorder("second")
        self.add_segment(3.0, "Bob Chen joins")
        ticks = iter([0.0, 0.0, live.BUDGET_S - 5])
        live.live_cards(self.d, plugins=[first, second], clock=lambda: next(ticks))
        self.assertEqual((len(self.calls("first")), len(self.calls("second"))), (1, 0))
        self.assertEqual(self.state()["deferred"], {"second#0": ["3.0|others"]})
        live.live_cards(self.d, plugins=[first, second], clock=lambda: 0.0)
        self.assertEqual((len(self.calls("first")), len(self.calls("second"))), (1, 1))
        self.assertEqual(self.calls("second")[0]["segments"][0]["text"], "Bob Chen joins")
        self.assertEqual(self.state()["deferred"], {})

    def test_mcp_hook_gets_the_remaining_budget(self):
        ext = {
            "api": 1,
            "scopes": ["segments"],
            "hooks": {"live.segments": [{"type": "mcp_tool", "server": "s", "tool": "echo", "input": {}}]},
        }
        root = write_plugin(self.dir, "m", ext, servers={"s": {"command": sys.executable, "args": ["-I", "server.py"]}})
        p = manifest.load_plugin(root)
        plugin_state.enable(p, p.manifest_hash)
        self.add_segment(3.0, "Bob Chen joins")
        ticks = iter([0.0, 12.5])
        with mock.patch.object(runner, "call_tools", return_value=[{}]) as call:
            live.live_cards(self.d, plugins=[p], clock=lambda: next(ticks))
        self.assertEqual(call.call_args.kwargs["total"], live.BUDGET_S - 12.5)

    @SDK
    def test_hung_mcp_server_cannot_outlive_the_budget(self):
        ext = {
            "api": 1,
            "scopes": ["segments"],
            "hooks": {"live.segments": [{"type": "mcp_tool", "server": "s", "tool": "slow", "input": {"seconds": 30}}]},
        }
        root = write_plugin(
            self.dir, "hung", ext, servers={"s": {"command": sys.executable, "args": ["-I", FAKE_SERVER]}}
        )
        p = manifest.load_plugin(root)
        plugin_state.enable(p, p.manifest_hash)
        self.add_segment(3.0, "Bob Chen joins")
        server_pids, real = [], child_processes.tracked

        def recording(transport, pids):
            server_pids.append(pids)
            return real(transport, pids)

        start = time.monotonic()
        with (
            mock.patch.object(live, "BUDGET_S", 2.5),
            mock.patch.object(runner, "timeout_for", return_value=1.0),
            mock.patch.object(child_processes, "tracked", recording),
        ):
            out = live.live_cards(self.d, plugins=[p])
        self.assertLess(time.monotonic() - start, 2.5 + 2)
        self.assertEqual((out["ok"], self.state()["failures"]), (True, {"hung": 1}))
        [pids] = server_pids
        self.assertEqual(len(pids), 1)
        for pid in pids:
            self.assertTrue(processes.is_gone(pid))


@SDK
class MatchTests(LiveCase):
    def issue_keys(self):
        p = manifest.load_plugin(ISSUE_KEYS)
        plugin_state.enable(p, p.manifest_hash)
        server = dataclasses.replace(
            p.servers["keys"], command=sys.executable, args=("-I", os.path.join(p.root, "server.py"))
        )
        return dataclasses.replace(p, servers={"keys": server})

    def test_match_one_call_per_new_match(self):
        p = self.issue_keys()
        self.add_segment(12.0, "mira ACME-12 y ACME-12", speaker="me")
        made = []
        real = runner.call_tools

        def counting(*args, **kwargs):
            made.extend(args[2])
            return real(*args, **kwargs)

        with mock.patch.object(runner, "call_tools", counting):
            live.live_cards(self.d, plugins=[p])
            self.add_segment(40.0, "ACME-12 otra vez, y OPS-7")
            out = live.live_cards(self.d, plugins=[p])
        self.assertEqual([c[1]["key"] for c in made], ["ACME-12", "OPS-7"])
        self.assertEqual([(c["id"], c["at_s"]) for c in out["cards"]], [("ACME-12", 12.0), ("OPS-7", 40.0)])
        self.assertEqual(self.state()["seen"], {"issue-keys#0": ["ACME-12", "OPS-7"]})

    def test_matches_over_cap_wait_for_next_batch(self):
        p = self.issue_keys()
        cap = host.MAX_CALLS_PER_HOOK
        self.add_segment(5.0, " ".join(f"ACME-{i}" for i in range(cap + 3)))
        with mock.patch.object(runner, "call_tools", side_effect=lambda *a, **kw: [{}] * len(a[2])) as call:
            live.live_cards(self.d, plugins=[p])
            self.assertEqual(len(call.call_args.args[2]), cap)
            self.add_segment(9.0, "nothing new")
            live.live_cards(self.d, plugins=[p])
        self.assertEqual([c[1]["key"] for c in call.call_args.args[2]], [f"ACME-{i}" for i in range(cap, cap + 3)])
        self.assertEqual(len(self.state()["seen"]["issue-keys#0"]), cap + 3)

    def test_seen_matches_are_capped_dropping_the_oldest(self):
        p = self.issue_keys()
        with (
            mock.patch.object(live, "MAX_SEEN_MATCHES", 3),
            mock.patch.object(runner, "call_tools", side_effect=lambda *a, **kw: [{}] * len(a[2])),
        ):
            self.add_segment(5.0, "ACME-1 ACME-2")
            live.live_cards(self.d, plugins=[p])
            self.add_segment(9.0, "ACME-3 ACME-4")
            live.live_cards(self.d, plugins=[p])
        self.assertEqual(self.state()["seen"]["issue-keys#0"], ["ACME-2", "ACME-3", "ACME-4"])


class CliTests(LiveCase):
    def cli(self, *args):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            rc = cli.main(["live", self.d, *args])
        return rc, json.loads(out.getvalue().strip().splitlines()[-1])

    def test_cli_cards(self):
        self.recorder("rec")
        self.add_segment(3.0, "Bob Chen joins")
        rc, r = self.cli("--cards")
        self.assertEqual((rc, r["ok"], r["mode"], r["cards"]), (0, True, "cards", []))
        self.assertEqual(len(self.calls("rec")), 1)
        rc, r = self.cli("--issues")
        self.assertEqual((rc, r["ok"], r["error"]), (1, False, "extra argument: --issues"))


if __name__ == "__main__":
    unittest.main()
