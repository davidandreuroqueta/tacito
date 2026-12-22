from __future__ import annotations

import contextlib
import dataclasses
import os
from collections.abc import Iterator
from dataclasses import dataclass

from tacito import after, files, json_line
from tacito.json_types import JsonObject
from tacito.messages import message, shown
from tacito.plugins import events, host, manifest, state, templates
from tacito.plugins.launch import HookError

TaskResult = JsonObject | str
SEND_LOCK = ".tasks-send.lock"


class _Unavailable(LookupError):
    pass


@dataclass(frozen=True)
class Sender:
    plugin: manifest.Plugin
    hook: manifest.Hook
    meeting: JsonObject | None


@dataclass
class Report:
    sent: list[JsonObject] = dataclasses.field(default_factory=list)
    already: list[object] = dataclasses.field(default_factory=list)
    errors: list[JsonObject] = dataclasses.field(default_factory=list)


def _https(url: object) -> str | None:
    safe = events.clean_cards([{"id": "x", "url": url}], plugin="", event="")[0]["url"]
    return safe if isinstance(safe, str) and safe.lower().startswith("https://") else None


def _link(out: JsonObject, raw: JsonObject | None = None) -> JsonObject:
    ref = out.get("ref")
    if isinstance(ref, int) and not isinstance(ref, bool):
        ref = str(ref)
    if not isinstance(ref, str) or not ref.strip():
        keys = ", ".join(str(k)[:40] for k in list(raw if raw is not None else out)[:20])
        raise HookError(f"result mapping gave no ref (response keys: {keys})")
    return {"ref": ref[: events.MAX_ID], "url": _https(out.get("url"))}


def _send_one(sender: Sender, t: JsonObject) -> TaskResult:
    raw_hook = dataclasses.replace(sender.hook, result=None)
    task = host.envelope_task(t)
    [outcome] = host.run_safely(
        sender.plugin, raw_hook, meeting=sender.meeting, data={"tasks": [task]}, extra_contexts=[{"task": task}]
    )
    try:
        if not outcome.ok:
            raise HookError(outcome.error or "failed")
        return _link(templates.map_result(sender.hook.result, outcome.output), outcome.output)
    except HookError as e:
        return json_line.error_text(str(e))


def _answer_link(answer: JsonObject | None) -> TaskResult:
    try:
        if answer is None:
            raise HookError("the command returned no result for this task")
        if answer.get("error") or "ref" not in answer:
            raise HookError(json_line.error_text(str(answer.get("error") or "the command returned no ref")))
        return _link(answer)
    except HookError as e:
        return str(e)


def _by_task_id(answers: object) -> dict[int, JsonObject]:
    rows = [a for a in answers if isinstance(a, dict)] if isinstance(answers, list) else []
    return {row["id"]: row for row in rows if type(row.get("id")) is int}


def _send_batch(sender: Sender, pending: list[JsonObject]) -> dict[object, TaskResult]:
    tasks = [host.envelope_task(t) for t in pending]
    [outcome] = host.run_safely(sender.plugin, sender.hook, meeting=sender.meeting, data={"tasks": tasks})
    if not outcome.ok:
        return {t["id"]: outcome.error or "failed" for t in pending}
    by_id = _by_task_id(outcome.output.get("results"))
    return {t["id"]: _answer_link(by_id.get(t["id"])) for t in pending}


def _sender(folder: str, plugin_name: str, hook_index: int) -> Sender:
    plugin = next((p for p in state.enabled_plugins() if p.name == plugin_name), None)
    if plugin is None:
        raise _Unavailable(message("plugin_not_enabled", name=plugin_name))
    hook = next((h for h in plugin.hooks_for(manifest.Event.TASK_SEND) if h.index == hook_index), None)
    if hook is None:
        raise _Unavailable(f"plugin {plugin_name} has no task.send hook {hook_index}")
    return Sender(plugin, hook, host.meeting_for(plugin, folder))


def _pending(
    tasks: dict[object, JsonObject], wanted: list[object], *, plugin_name: str, report: Report
) -> list[JsonObject]:
    pending = []
    for i in wanted:
        if i not in tasks:
            report.errors.append({"id": i, "error": shown(message("task_not_found"))})
        elif plugin_name in after.task_links(tasks[i]):
            report.already.append(i)
        else:
            pending.append(tasks[i])
    return pending


def _save_link(folder: str, task_id: object, *, plugin_name: str, link: JsonObject) -> bool:
    with after.summary_lock(folder):
        summary = after.read_summary(folder)
        task = next((t for t in summary.get("tasks") or [] if isinstance(t, dict) and t.get("id") == task_id), None)
        if task is None:
            return False
        task["links"] = after.task_links(task) | {plugin_name: link}
        after.save_summary(folder, summary)
    return True


def _deliver(folder: str, sender: Sender, *, pending: list[JsonObject], report: Report) -> None:
    command = sender.hook.kind == manifest.HookKind.COMMAND
    batch = _send_batch(sender, pending) if command and pending else {}
    for t in pending:
        result = batch[t["id"]] if command else _send_one(sender, t)
        if isinstance(result, str):
            report.errors.append({"id": t["id"], "error": result})
        elif _save_link(folder, t["id"], plugin_name=sender.plugin.name, link=result):
            report.sent.append({"id": t["id"], **result})
        else:
            report.errors.append({"id": t["id"], "error": shown(message("task_gone"))})


@contextlib.contextmanager
def _sending(folder: str) -> Iterator[None]:
    with files.file_lock(os.path.join(folder, SEND_LOCK)):
        yield


def send_tasks(folder: str, plugin_name: str, *, hook_index: int = 0, ids: list[int] | None = None) -> JsonObject:
    try:
        sender = _sender(folder, plugin_name, hook_index)
    except _Unavailable as e:
        return json_line.failure(e)
    report = Report()
    with _sending(folder):
        with after.summary_lock(folder):
            summary = after.read_summary(folder)
        tasks = {t.get("id"): t for t in summary.get("tasks") or [] if isinstance(t, dict)}
        wanted: list[object] = (
            list(dict.fromkeys(ids)) if ids is not None else [i for i, t in tasks.items() if not t.get("done")]
        )
        pending = _pending(tasks, wanted, plugin_name=plugin_name, report=report)
        _deliver(folder, sender, pending=pending, report=report)
    return {
        "ok": not report.errors,
        "plugin": plugin_name,
        "sent": report.sent,
        "already": report.already,
        "errors": report.errors,
    }
