from __future__ import annotations

from tacito.json_types import JsonObject

LEGACY_CONFIG_DIR = "~/.config/reuniones"

LEGACY_DEFAULTS: JsonObject = {
    "meetings_dir": "~/Recordings/meetings",
    "me": "Yo",
    "others": "Otros",
    "room": "Sala",
    "language": "es",
    "ignored_calendars": ["cumpleaños", "birthdays", "festivos", "holidays"],
}
