from __future__ import annotations

import json
import os
import re
import subprocess
import urllib.request
import uuid

from tacito import audio, config, secrets
from tacito.json_types import JsonObject

API_URL = "https://api.elevenlabs.io/v1/speech-to-text"
REQUEST_TIMEOUT_S = 1800
MAX_PAUSE_IN_SEGMENT_S = 0.8
MAX_SEGMENT_CHARS = 300
UPLOAD_BITRATE = "48k"

LANGUAGES = {
    short: long
    for short, long in (
        pair.split(":")
        for pair in [
            "en:eng",
            "es:spa",
            "fr:fra",
            "de:deu",
            "it:ita",
            "pt:por",
            "ca:cat",
            "nl:nld",
            "pl:pol",
            "ru:rus",
            "uk:ukr",
            "tr:tur",
            "sv:swe",
            "da:dan",
            "no:nor",
            "fi:fin",
            "cs:ces",
            "el:ell",
            "ro:ron",
            "hu:hun",
            "ja:jpn",
            "ko:kor",
            "zh:zho",
            "ar:ara",
            "hi:hin",
            "id:ind",
            "gl:glg",
            "eu:eus",
        ]
    )
}


def language_code(language: str) -> str | None:
    code = str(language).strip().lower().replace("_", "-").split("-")[0]
    if len(code) == 3 and code in LANGUAGES.values():
        return code
    return LANGUAGES.get(code)


def _form_fields(model: str) -> list[tuple[str, str]]:
    fields = [("model_id", model)]
    code = language_code(config.language())
    if code:
        fields.append(("language_code", code))
    return fields + [("timestamps_granularity", "word"), ("tag_audio_events", "false"), ("diarize", "false")]


def _multipart(fields: list[tuple[str, str]], payload: bytes, boundary: str) -> bytes:
    parts = [f'--{boundary}\r\nContent-Disposition: form-data; name="{k}"\r\n\r\n{v}\r\n'.encode() for k, v in fields]
    file_head = (
        f'--{boundary}\r\nContent-Disposition: form-data; name="file"; filename="audio.m4a"\r\n'
        "Content-Type: audio/mp4\r\n\r\n"
    )
    parts.append(file_head.encode() + payload + b"\r\n")
    parts.append(f"--{boundary}--\r\n".encode())
    return b"".join(parts)


def segments_from_words(words: list[JsonObject]) -> list[JsonObject]:
    segs: list[JsonObject] = []
    current: JsonObject | None = None
    for w in words:
        if w.get("type") != "word":
            if current is not None and w.get("type") == "spacing":
                current["text"] += " "
            continue
        if (
            current is None
            or w["start"] - current["end"] > MAX_PAUSE_IN_SEGMENT_S
            or len(current["text"]) > MAX_SEGMENT_CHARS
        ):
            current = {"start": w["start"], "end": w["end"], "text": ""}
            segs.append(current)
        current["text"] += w["text"]
        current["end"] = w["end"]
    return [dict(s, text=re.sub(r"\s+", " ", s["text"]).strip()) for s in segs]


def transcribe(wav16: str, tmp: str) -> tuple[list[JsonObject], str]:
    settings = config.current()["elevenlabs"]
    m4a = os.path.join(tmp, "upload.m4a")
    subprocess.run(
        [audio.ffmpeg(), "-y", "-v", "error", "-i", wav16, "-c:a", "aac", "-b:a", UPLOAD_BITRATE, m4a],
        check=True,
        timeout=audio.CONVERT_TIMEOUT_S,
    )
    with open(m4a, "rb") as f:
        payload = f.read()
    boundary = "----tacito" + uuid.uuid4().hex
    req = urllib.request.Request(
        API_URL,
        data=_multipart(_form_fields(settings["model"]), payload, boundary),
        method="POST",
        headers={
            "xi-api-key": secrets.secret(settings["secret"]),
            "Content-Type": f"multipart/form-data; boundary={boundary}",
        },
    )
    with urllib.request.urlopen(req, timeout=REQUEST_TIMEOUT_S) as response:
        j = json.load(response)
    return segments_from_words(j.get("words", [])), f"elevenlabs · {settings['model']} (API)"
