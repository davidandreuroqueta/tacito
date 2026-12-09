import os

from tacito import transcript_md

META = {
    "title": "Comité de producto",
    "start": "2026-11-24T10:30:00+01:00",
    "end": "2026-11-24T11:15:00+01:00",
    "duration_s": 2700,
    "app": "Teams",
    "project": "Acme",
    "participants": ["Ana", "Luis"],
    "voices": ["Ana", "Speaker 2"],
    "engine": "whisper.cpp large-v3-turbo",
    "warnings": ["3 frases de eco del altavoz quitadas de la pista del micro"],
    "auto_screenshots": [{"t": 65, "file": "screenshots/001.png"}],
}
TURNS = [
    {"start": 0.0, "end": 4.0, "speaker": "Sam", "text": "empezamos"},
    {"start": 5.0, "end": 9.0, "speaker": "Ana", "text": "revisamos el lanzamiento"},
]


def render(d: str) -> str:
    with open(os.path.join(d, "notes.md"), "w", encoding="utf-8") as f:
        f.write("# Dates\nSend the tasks spreadsheet\n")
    transcript_md.write_transcript(d, dict(META), [dict(t) for t in TURNS], summary="- A decision.\n- Another one.")
    with open(os.path.join(d, "transcript.md"), encoding="utf-8") as f:
        return f.read()
