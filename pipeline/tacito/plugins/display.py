from __future__ import annotations

import os
import re
import unicodedata
import urllib.parse

from tacito.json_types import JsonObject
from tacito.plugins.model import Display, Plugin, PluginError

TEXT_LIMITS = {"displayName": 40, "summary": 140, "category": 30, "author": 60}
MAX_URL = 300
MAX_ICON_BYTES = 512 * 1024
MAX_README_CHARS = 20000
SYMBOL = re.compile(r"[a-z0-9.]{1,60}")
TINT = re.compile(r"#[0-9A-Fa-f]{6}")
README = "README.md"


def _text(ext: JsonObject, key: str) -> str | None:
    value = ext.get(key)
    if value is None:
        return None
    limit = TEXT_LIMITS[key]
    valid = isinstance(value, str) and value.strip() and len(value) <= limit
    if not valid or any(unicodedata.category(ch) == "Cc" for ch in str(value)):
        raise PluginError(f"{key} must be a single line of 1-{limit} characters")
    return str(value).strip()


def _pattern(ext: JsonObject, key: str, pattern: re.Pattern[str], *, what: str) -> str | None:
    value = ext.get(key)
    if value is None:
        return None
    if not isinstance(value, str) or not pattern.fullmatch(value):
        raise PluginError(f"{key} must be {what}")
    return value


def _homepage(ext: JsonObject) -> str | None:
    value = ext.get("homepage")
    if value is None:
        return None
    parsed = urllib.parse.urlsplit(value) if isinstance(value, str) else None
    valid = parsed is not None and parsed.scheme == "https" and bool(parsed.hostname)
    if not valid or len(str(value)) > MAX_URL or any(ch.isspace() for ch in str(value)):
        raise PluginError(f"homepage must be an https URL of at most {MAX_URL} characters")
    return str(value)


def _icon(ext: JsonObject, root: str) -> str | None:
    value = ext.get("icon")
    if value is None:
        return None
    if not isinstance(value, str) or os.path.isabs(value) or ".." in value.replace("\\", "/").split("/"):
        raise PluginError("icon must be a relative path inside the plugin folder")
    if not value.lower().endswith(".png"):
        raise PluginError("icon must be a .png file")
    base = os.path.realpath(root)
    path = os.path.realpath(os.path.join(base, value))
    if os.path.commonpath([base, path]) != base or not os.path.isfile(path):
        raise PluginError(f"icon {value} is not a file inside the plugin folder")
    if os.path.getsize(path) > MAX_ICON_BYTES:
        raise PluginError("icon is larger than 512 KB")
    return path


def parse(ext: JsonObject, root: str) -> Display:
    return Display(
        display_name=_text(ext, "displayName"),
        summary=_text(ext, "summary"),
        category=_text(ext, "category"),
        author=_text(ext, "author"),
        homepage=_homepage(ext),
        icon=_icon(ext, root),
        symbol=_pattern(ext, "symbol", SYMBOL, what="an SF Symbols name ([a-z0-9.], at most 60 characters)"),
        tint=_pattern(ext, "tint", TINT, what="a color as #RRGGBB"),
    )


def readme(root: str) -> str | None:
    path = os.path.join(root, README)
    if not os.path.isfile(path):
        return None
    try:
        with open(path, encoding="utf-8", errors="replace") as f:
            return f.read(MAX_README_CHARS)
    except OSError:
        return None


def fields(p: Plugin) -> JsonObject:
    d = p.display
    return {
        "display_name": d.display_name or p.name,
        "summary": d.summary or p.description,
        "category": d.category,
        "author": d.author,
        "homepage": d.homepage,
        "icon": d.icon,
        "symbol": d.symbol,
        "tint": d.tint,
        "readme": readme(p.root),
    }
