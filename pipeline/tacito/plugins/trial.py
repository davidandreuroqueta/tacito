from __future__ import annotations

import os
import sys

from tacito.json_types import JsonObject
from tacito.plugins import events, host, manifest, sample


class TrialError(ValueError):
    pass


def _test_input(p: manifest.Plugin, meeting_dir: str | None) -> tuple[JsonObject | None, JsonObject]:
    if meeting_dir is None:
        meeting = events.meeting_block(sample.EXAMPLE_DIR, sample.EXAMPLE_META, scopes=p.scopes, plugin=p.name)
        return meeting, sample.EXAMPLE_DATA
    if not os.path.isfile(os.path.join(meeting_dir, "meta.json")):
        raise TrialError("--meeting must be a meeting folder with meta.json")
    data = host.meeting_data(meeting_dir)
    tasks = data["tasks"]
    task = next((t for t in tasks if not t["done"]), next(iter(tasks), None))
    return host.meeting_for(p, meeting_dir), {**data, "segments": data["transcript"], "task": task}


def _contexts(hook: manifest.Hook, data: JsonObject) -> list[JsonObject] | None:
    if hook.event == manifest.Event.TASK_SEND and data.get("task"):
        return [{"task": data["task"]}]
    return host.match_contexts(hook, data.get("segments") or []) if hook.match else None


def run(p: manifest.Plugin, event: manifest.Event, *, meeting_dir: str | None) -> JsonObject:
    meeting, data = _test_input(p, meeting_dir)
    if event == manifest.Event.TASK_SEND:
        print("task.send: this test makes a real call to the plugin's service", file=sys.stderr)
    outcomes = [
        o
        for hook in p.hooks_for(event)
        for o in host.run_safely(p, hook, meeting=meeting, data=data, extra_contexts=_contexts(hook, data))
    ]
    results = [{"hook": o.hook, "ok": o.ok, "error": o.error, "output": o.output} for o in outcomes]
    return {"ok": bool(results) and all(outcome["ok"] for outcome in results), "event": event, "results": results}
