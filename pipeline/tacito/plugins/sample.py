from __future__ import annotations

from tacito.json_types import JsonObject

EXAMPLE_DIR = "2026-03-02_1000_Product committee"
EXAMPLE_META: JsonObject = {
    "title": "Product committee",
    "start": "2026-03-02T10:00:00+01:00",
    "app": "Teams",
    "participants": ["Alice Martin", "Bob Chen", "Sam Taylor"],
}
EXAMPLE_TASKS: list[JsonObject] = [
    {
        "id": 1,
        "text": "Unblock ACME-12 with the Globex team",
        "owner": "Bob Chen",
        "due": "2026-03-06",
        "at_s": 312,
        "done": False,
    },
    {
        "id": 2,
        "text": "Send the ACME-31 release notes to Acme",
        "owner": "Alice Martin",
        "due": None,
        "at_s": 540,
        "done": False,
    },
]
EXAMPLE_DATA: JsonObject = {
    "segments": [
        {"speaker": "Alice Martin", "start": 300.0, "end": 312.5, "text": "ACME-12 is still blocked by Globex."},
        {
            "speaker": "Bob Chen",
            "start": 530.0,
            "end": 541.0,
            "text": "Acme asked about ACME-31, I will send the release notes.",
        },
    ],
    "tasks": EXAMPLE_TASKS,
    "open_tasks": [
        {"text": t["text"], "owner": t["owner"], "date": t["due"], "meeting_title": "Product committee"}
        for t in EXAMPLE_TASKS
    ],
    "task": EXAMPLE_TASKS[0],
    "text": "Today: Product committee at 10:00 with Alice Martin and Bob Chen. Open: unblock ACME-12.",
    "summary": {"sections": [{"title": "Decisions", "points": ["Ship the Acme report on Friday."]}]},
    "notes": "Ask Sam Taylor about ACME-12.",
    "meetings": [
        {"title": "Product committee", "start": "2026-03-02T10:00:00+01:00", "end": "2026-03-02T11:00:00+01:00"}
    ],
}
