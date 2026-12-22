from __future__ import annotations

import json
import os
import subprocess
import uuid
from collections.abc import Callable
from enum import StrEnum

from tacito import audio, config, elevenlabs, platforms, strings, uvscript
from tacito.json_types import JsonObject
from tacito.messages import message

Segment = JsonObject
EngineResult = tuple[list[Segment], str]
EngineFn = Callable[[str, str], EngineResult]

MIN_MODEL_BYTES = 100_000


class Engine(StrEnum):
    WHISPER_CPP = "whisper_cpp"
    MLX_WHISPER = "mlx_whisper"
    PARAKEET = "parakeet"
    ELEVENLABS = "elevenlabs"


APPLE_SILICON_ONLY = frozenset({Engine.MLX_WHISPER, Engine.PARAKEET})


def available() -> list[Engine]:
    return [e for e in Engine if e not in APPLE_SILICON_ONLY or platforms.is_apple_silicon()]


def _require_apple_silicon(engine: Engine) -> None:
    if engine not in available():
        raise RuntimeError(message("needs_apple_silicon", engine=engine, other=Engine.WHISPER_CPP))


def first_existing(paths: list[str]) -> str | None:
    for candidate in paths:
        p = os.path.expanduser(candidate)
        if os.path.exists(p) and os.path.getsize(p) > MIN_MODEL_BYTES:
            return p
    return None


def glossary_prompt() -> str:
    terms = list(dict.fromkeys(config.current()["glossary"] + config.current().get("extra_glossary", [])))
    return strings.t("transcript.whisper_prompt", terms=", ".join(terms)) if terms else ""


def whisper_cli() -> str:
    return platforms.tool(config.current()["whisper_cpp"]["bin"])


def _whisper_cpp_args(wav16: str, *, model: str, base: str, vad: str | None) -> list[str]:
    settings = config.current()["whisper_cpp"]
    args = [whisper_cli(), "-m", model, "-f", wav16, "-l", config.current()["language"], "-t", str(settings["threads"])]
    args += ["-oj", "-of", base, "-mc", str(settings.get("max_context", 0)), "-sns"]
    prompt = glossary_prompt()
    args += ["--carry-initial-prompt", "--prompt", prompt] if prompt else []
    return args + (["--vad", "-vm", vad] if vad else [])


def engine_whisper_cpp(wav16: str, tmp: str) -> EngineResult:
    settings = config.current()["whisper_cpp"]
    model = first_existing(settings["models"])
    if not model:
        raise RuntimeError(message("no_whisper_model"))
    base = os.path.join(tmp, "w" + uuid.uuid4().hex[:6])
    vad = first_existing(settings["vad"])
    args = _whisper_cpp_args(wav16, model=model, base=base, vad=vad)
    completed = subprocess.run(
        args, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=audio.model_timeout(wav16)
    )
    if completed.returncode != 0 or not os.path.exists(base + ".json"):
        raise RuntimeError(message("program_failed", program="whisper-cli", detail=(completed.stderr or "")[-400:]))
    with open(base + ".json", encoding="utf-8") as f:
        j = json.load(f)
    segs = [
        {"start": s["offsets"]["from"] / 1000, "end": s["offsets"]["to"] / 1000, "text": s["text"].strip()}
        for s in j.get("transcription", [])
        if s.get("text", "").strip()
    ]
    return segs, f"whisper.cpp · {os.path.basename(model)}" + (" · VAD" if vad else "")


_MLX_SCRIPT = r"""
import json, sys, mlx_whisper
r = mlx_whisper.transcribe(sys.argv[1], path_or_hf_repo=sys.argv[3], language=sys.argv[4],
                           initial_prompt=sys.argv[5] or None, condition_on_previous_text=False,
                           word_timestamps=True, hallucination_silence_threshold=2.0)
segments = [{"start": s["start"], "end": s["end"], "text": s["text"].strip()}
            for s in r["segments"] if s["text"].strip()]
json.dump(segments, open(sys.argv[2], "w"))
"""

_PARAKEET_SCRIPT = r"""
import json, sys
from parakeet_mlx import from_pretrained
m = from_pretrained(sys.argv[3])
r = m.transcribe(sys.argv[1], chunk_duration=60, overlap_duration=15)
sentences = [{"start": s.start, "end": s.end, "text": s.text.strip()} for s in r.sentences if s.text.strip()]
json.dump(sentences, open(sys.argv[2], "w"))
"""


def engine_mlx_whisper(wav16: str, tmp: str) -> EngineResult:
    _require_apple_silicon(Engine.MLX_WHISPER)
    settings = config.current()["mlx_whisper"]
    args = [wav16, settings["model"], config.current()["language"], glossary_prompt()]
    segs = uvscript.run_list(
        uvscript.Script(settings["package"], _MLX_SCRIPT, timeout=audio.model_timeout(wav16)), args=args, tmp=tmp
    )
    return segs, f"mlx-whisper · {settings['model']}"


def engine_parakeet(wav16: str, tmp: str) -> EngineResult:
    _require_apple_silicon(Engine.PARAKEET)
    settings = config.current()["parakeet"]
    script = uvscript.Script(settings["package"], _PARAKEET_SCRIPT, timeout=audio.model_timeout(wav16))
    return uvscript.run_list(
        script, args=[wav16, settings["model"]], tmp=tmp
    ), f"parakeet · {settings['model']} (no glossary)"


ENGINES: dict[str, EngineFn] = {
    Engine.WHISPER_CPP: engine_whisper_cpp,
    Engine.MLX_WHISPER: engine_mlx_whisper,
    Engine.PARAKEET: engine_parakeet,
    Engine.ELEVENLABS: elevenlabs.transcribe,
}
