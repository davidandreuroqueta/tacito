from __future__ import annotations

from tacito import storage
from tacito.json_types import JsonObject
from tacito.plugins import state

MAX_SKIP_REASON = 200


def awaiting_approval(event: str) -> None:
    try:
        waiting = [p.name for p in state.awaiting_approval() if p.hooks_for(event)]
    except Exception as e:
        storage.log(f"plugins: could not list plugins awaiting approval ({type(e).__name__})")
        return
    for name in waiting:
        storage.log(f"plugins: {name} skipped (needs approval again: its files changed)")


def skip_reason(output: JsonObject) -> str | None:
    reason = output.get("skipped")
    if not isinstance(reason, str) or not reason.strip():
        return None
    return " ".join(reason.split())[:MAX_SKIP_REASON]


def hook_skipped(plugin: str, output: JsonObject) -> None:
    reason = skip_reason(output)
    if reason:
        storage.log(f"plugins: {plugin} skipped ({reason})")
