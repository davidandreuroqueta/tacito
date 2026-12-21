import json
import os
import tempfile
import unittest
from unittest import mock

import support
from test_plugins_manifest import write_plugin

from tacito import config
from tacito.plugins import events, manifest, templates

MEETING = "2026-12-02_1000_Comite"


class PluginCase(support.IsolatedCase):
    def make(self, scopes):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = write_plugin(tmp.name, "demo", {"api": 1, "scopes": list(scopes)})
        return manifest.load_plugin(root)


class RenderTest(support.IsolatedCase):
    def test_render_spec_example(self):
        tpl = {"title": "{{task.text}}", "team": "{{config.team}}", "dueDate": "{{task.due}}"}
        ctx = {"task": {"text": "Send list"}, "config": {"team": "ENG"}}
        self.assertEqual(templates.render(tpl, ctx), {"title": "Send list", "team": "ENG"})

    def test_render_keeps_json_type(self):
        segs = [{"t": "hi"}]
        self.assertEqual(
            templates.render({"segments": "{{data.segments}}"}, {"data": {"segments": segs}}), {"segments": segs}
        )

    def test_render_does_not_reexpand_values(self):
        ctx = {"task": {"text": "{{config.secret}}"}, "config": {"secret": "s3"}}
        self.assertEqual(templates.render({"title": "{{task.text}}"}, ctx), {"title": "{{config.secret}}"})
        self.assertEqual(templates.render({"title": "a {{task.text}}"}, ctx), {"title": "a {{config.secret}}"})

    def test_render_interpolates_and_omits(self):
        ctx = {"a": {"n": 3, "l": [1, 2], "z": None}, "items": ["x", "y"]}
        self.assertEqual(templates.render("n={{a.n}} l={{a.l}} i={{items.1}}", ctx), "n=3 l=[1, 2] i=y")
        self.assertEqual(templates.render(["{{a.z}}", "{{a.q}}", "ok", "x {{a.z}}"], ctx), ["ok"])

    def test_render_depth_limit(self):
        deep = cur = {}
        for _ in range(12):
            cur["k"] = {}
            cur = cur["k"]
        cur["k"] = "{{a}}"
        self.assertNotIn("{{a}}", json.dumps(templates.render(deep, {"a": "v"})))

    def test_map_result(self):
        self.assertEqual(templates.map_result(None, {"x": 1}), {"x": 1})
        self.assertEqual(templates.map_result({"id": "{{issue.id}}"}, {"issue": {"id": "A-1"}}), {"id": "A-1"})


class EnvelopeTest(PluginCase):
    def setUp(self):
        patch = mock.patch.dict(config.current()["plugins"], {"data": "/tmp/tacito-data"})
        patch.start()
        self.addCleanup(patch.stop)

    def test_envelope_filters_by_scope(self):
        p = self.make(["tasks"])
        env = events.envelope(
            p,
            "task.send",
            meeting={"id": MEETING},
            data={"tasks": [1], "transcript": "t", "summary": "s", "bogus": 1},
            config={"k": "v"},
        )
        self.assertEqual(env["data"], {"tasks": [1]})
        self.assertEqual(env["meeting"], {"id": MEETING})
        self.assertEqual((env["v"], env["event"], env["config"]), (1, "task.send", {"k": "v"}))
        self.assertEqual(env["state_dir"], os.path.join("/tmp/tacito-data", "demo", ""))

    def test_envelope_aliases(self):
        p = self.make(["segments", "summary"])
        env = events.envelope(
            p,
            "live.segments",
            meeting=None,
            data={"segment": 1, "match": 2, "text": "s", "task": 3, "meetings": []},
            config={},
        )
        self.assertEqual(env["data"], {"segment": 1, "match": 2, "text": "s"})
        self.assertIsNone(env["meeting"])

    def test_meeting_meta_scope_adds_fields_and_the_real_folder_name(self):
        meta = {"title": "Comite", "start": "2026-12-02T10:00:00", "app": "Teams", "participants": ["Alice Martin"]}
        self.assertEqual(
            events.meeting_block(MEETING, meta, scopes=("meeting.meta",), plugin="demo"),
            {
                "id": MEETING,
                "title": "Comite",
                "start": "2026-12-02T10:00:00",
                "date": "2026-12-02",
                "app": "Teams",
                "participants": ["Alice Martin"],
                "project": None,
            },
        )

    def test_the_project_of_the_contract_sample_reaches_plugins(self):
        block = events.meeting_block(MEETING, support.sample("meta.project"), scopes=("meeting.meta",), plugin="demo")
        self.assertEqual(block["project"], "Acme")

    def test_the_project_is_cleaned_and_only_a_name_counts(self):
        def project(value: object) -> object:
            block = events.meeting_block(MEETING, {"project": value}, scopes=("meeting.meta",), plugin="demo")
            return block["project"]

        self.assertEqual(project("  Acme   Labs "), "Acme Labs")
        self.assertIsNone(project("   "))
        self.assertIsNone(project(None))
        self.assertIsNone(project(["Acme"]))

    def test_without_meeting_meta_the_id_does_not_reveal_the_title_or_the_date(self):
        block = events.meeting_block(f"/meetings/{MEETING}/", {"title": "Comite"}, scopes=("tasks",), plugin="demo")
        self.assertEqual(list(block), ["id"])
        self.assertNotIn("Comite", block["id"])
        self.assertNotIn("2026", block["id"])
        self.assertRegex(block["id"], r"^[0-9a-f]{32}$")

    def test_the_opaque_id_is_stable_per_meeting_and_differs_between_plugins(self):
        first = events.meeting_block(MEETING, {}, scopes=(), plugin="demo")["id"]
        self.assertEqual(events.meeting_block(f"/x/{MEETING}", {}, scopes=(), plugin="demo")["id"], first)
        self.assertNotEqual(events.meeting_block("2026-12-03_1000_Other", {}, scopes=(), plugin="demo")["id"], first)
        self.assertNotEqual(events.meeting_block(MEETING, {}, scopes=(), plugin="other")["id"], first)

    def test_open_tasks_lose_the_meeting_title_without_meeting_meta(self):
        data = {"open_tasks": [{"text": "Send it", "owner": None, "date": "2026-12-01", "meeting_title": "Comite"}]}
        env = events.envelope(self.make(["tasks"]), "brief.daily", meeting=None, data=data, config={})
        self.assertEqual(env["data"]["open_tasks"], [{"text": "Send it", "owner": None, "date": "2026-12-01"}])
        env = events.envelope(self.make(["tasks", "meeting.meta"]), "brief.daily", meeting=None, data=data, config={})
        self.assertEqual(env["data"]["open_tasks"][0]["meeting_title"], "Comite")

    def test_meetings_needs_meta_scope(self):
        env = events.envelope(self.make(["tasks"]), "brief.daily", meeting=None, data={"meetings": [1]}, config={})
        self.assertEqual(env["data"], {})
        env = events.envelope(
            self.make(["meeting.meta"]), "brief.daily", meeting=None, data={"meetings": [1]}, config={}
        )
        self.assertEqual(env["data"], {"meetings": [1]})


class CardsTest(support.IsolatedCase):
    def clean(self, raw, **kw):
        return events.clean_cards(raw, plugin="demo", event="meeting.processed", **kw)

    def test_clean_cards_sanitizes(self):
        raw = [{"id": f"c{i}", "title": "t"} for i in range(500)]
        self.assertEqual(len(self.clean(raw)), 20)
        card = self.clean(
            [
                {
                    "id": "a",
                    "title": "x" * 1_000_000,
                    "subtitle": "y" * 1000,
                    "url": "javascript:alert(1)",
                    "fields": [{"label": "n", "value": 5}],
                }
            ]
        )[0]
        self.assertEqual(len(card["title"]), 300)
        self.assertEqual(len(card["subtitle"]), 300)
        self.assertIsNone(card["url"])
        self.assertEqual(card["fields"], [{"label": "n", "value": "5"}])
        self.assertEqual((card["plugin"], card["event"], card["state"]), ("demo", "meeting.processed", "ok"))
        self.assertEqual(self.clean([{"title": "no id"}, {"id": "", "title": "e"}, {"id": "x" * 201}]), [])
        self.assertEqual(self.clean("x"), [])
        self.assertEqual(self.clean({"id": "a"}), [])

    def test_urls(self):
        for url in ("data:text/html,x", "file:///etc/passwd", "ftp://a/b", "//a.b", 5, "https:"):
            self.assertIsNone(self.clean([{"id": "a", "url": url}])[0]["url"], url)
        self.assertEqual(self.clean([{"id": "a", "url": "https://a.b/c"}])[0]["url"], "https://a.b/c")
        self.assertEqual(self.clean([{"id": "a", "url": "http://a.b/c"}])[0]["url"], "http://a.b/c")

    def test_url_length_and_control_chars(self):
        long_url = "https://a.b/" + "x" * 2036
        self.assertEqual(len(long_url), 2048)
        self.assertEqual(self.clean([{"id": "a", "url": long_url}])[0]["url"], long_url)
        self.assertIsNone(self.clean([{"id": "a", "url": long_url + "x"}])[0]["url"])
        for url in (
            "https://a.b/c d",
            "https://a.b/\nx",
            "https://a.b/\tx",
            "https://a.b/\x00",
            "https://a.b/\x7f",
            " https://a.b/c",
            "https://a.b/c\r",
        ):
            self.assertIsNone(self.clean([{"id": "a", "url": url}])[0]["url"], repr(url))

    def test_at_s_must_be_finite(self):
        for bad in (float("nan"), float("inf"), float("-inf")):
            self.assertEqual(self.clean([{"id": "a", "at_s": bad}], default_at_s=2.0)[0]["at_s"], 2.0)

    def test_cards_of_plugins_that_still_say_minute_are_read_as_at_s(self):
        self.assertEqual(self.clean([{"id": "a", "minute": 60.0}])[0]["at_s"], 60.0)
        self.assertEqual(self.clean([{"id": "a", "minute": 60.0, "at_s": 12.0}])[0]["at_s"], 12.0)
        self.assertNotIn("minute", self.clean([{"id": "a", "minute": 60.0}])[0])

    def test_state_at_s_fields(self):
        c = self.clean([{"id": "a", "state": "weird"}], default_at_s=3.5)[0]
        self.assertEqual((c["state"], c["at_s"]), ("ok", 3.5))
        c = self.clean(
            [{"id": "a", "state": "error", "at_s": 7, "fields": [{"label": "l", "value": "v"}] * 20, "title": 5}]
        )[0]
        self.assertEqual((c["state"], c["at_s"], len(c["fields"])), ("error", 7, 12))
        self.assertEqual(c["title"], "")
        self.assertEqual(self.clean([{"id": "a", "at_s": True}])[0]["at_s"], None)
        self.assertEqual(self.clean([{"id": "a", "fields": [{"label": "l"}, "bad", {"value": "v"}]}])[0]["fields"], [])
        self.assertEqual(self.clean(["str", None, {"id": "ok"}])[0]["id"], "ok")


if __name__ == "__main__":
    unittest.main()
