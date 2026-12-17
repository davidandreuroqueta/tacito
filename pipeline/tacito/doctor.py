from __future__ import annotations

import importlib.metadata
import os

from tacito import advice, audio, config, engines, free_memory, llm, platforms, secrets, voices
from tacito.engines import Engine


class _Report:
    def __init__(self) -> None:
        self.ok = True

    def check(self, good: bool, message: str) -> None:
        self.ok = self.ok and good
        print(("  ✓ " if good else "  ✗ ") + message)

    @staticmethod
    def note(good: bool, message: str) -> None:
        print(("  ✓ " if good else "  · ") + message)


def plugins_check() -> tuple[bool, str]:
    from tacito.plugins import state as plugin_state
    from tacito.plugins.model import HookKind

    enabled = plugin_state.enabled_plugins()
    try:
        sdk = f"SDK mcp {importlib.metadata.version('mcp')}"
    except importlib.metadata.PackageNotFoundError:
        sdk = "SDK mcp not installed"
    sdk_missing = sdk.endswith("not installed") and any(h.kind == HookKind.MCP_TOOL for p in enabled for h in p.hooks)
    return not sdk_missing, f"plugins: {sdk} · {len(enabled)} enabled"


def _whisper_cpp(report: _Report) -> None:
    settings = config.current()["whisper_cpp"]
    binary = engines.whisper_cli()
    found = os.path.exists(binary)
    report.check(found, f"whisper-cli: {binary}" if found else advice.missing("whisper-cli"))
    model = engines.first_existing(settings["models"])
    report.check(model is not None, f"model: {model or 'none of ' + str(settings['models'])}")
    vad = engines.first_existing(settings["vad"])
    report.note(bool(vad), f"VAD silero: {vad or 'no (optional; without it, silences are more likely to cause loops)'}")


def _uv(report: _Report) -> None:
    found = platforms.find_tool("uv")
    report.check(found is not None, f"uv: {found}" if found else advice.missing("uv"))


def _engine(report: _Report) -> None:
    engine = config.current()["engine"]
    report.check(engine in engines.ENGINES, f"engine: {engine}")
    if engine == Engine.WHISPER_CPP:
        _whisper_cpp(report)
    elif engine in engines.APPLE_SILICON_ONLY:
        if engine not in engines.available():
            report.check(False, f"{engine} needs a Mac with Apple Silicon: set `engine` to {Engine.WHISPER_CPP}")
        _uv(report)
    elif engine == Engine.ELEVENLABS:
        try:
            secrets.secret(config.current()["elevenlabs"]["secret"])
            report.check(True, "ElevenLabs key found")
        except RuntimeError as e:
            report.check(False, str(e))


def _model_provider(report: _Report) -> None:
    good, detail = llm.check()
    try:
        model = llm.model_for("summary")
    except llm.LLMError:
        model = "?"
    provider = config.current()["llm"]["provider"]
    report.check(good, f"model provider: {provider} · {model}" + ("" if good else f" ({detail})"))


def _voices() -> None:
    settings = config.current()["voices"]
    snapshot = os.path.expanduser("~/.cache/huggingface/hub/models--" + settings["model"].replace("/", "--"))
    cached = os.path.isdir(snapshot)
    state = "model in cache" if cached else "model not downloaded: voices will not be separated"
    _Report.note(cached, f"voices (pyannote): {state}; {len(voices.read_library()['people'])} known people")


def _loaded_config(report: _Report) -> bool:
    path = config.config_path()
    try:
        config.current()
    except config.ConfigError as e:
        print(f"Config: {path} (invalid)")
        report.check(False, str(e))
        return False
    print(f"Config: {path} ({'found' if os.path.exists(path) else 'missing: defaults in use'})")
    return True


def doctor() -> int:
    report = _Report()
    if not _loaded_config(report):
        return 1
    cfg = config.current()
    print(f"Meetings folder: {config.meetings_dir()}")
    ffmpeg = audio.ffmpeg()
    found = os.path.exists(ffmpeg)
    report.check(found, f"ffmpeg: {ffmpeg}" if found else advice.missing("ffmpeg"))
    _engine(report)
    if cfg["summary"]["enabled"]:
        _model_provider(report)
    terms = len(cfg["glossary"]) + len(cfg.get("extra_glossary", []))
    print(f"  · glossary: {terms} terms; prompt of {len(engines.glossary_prompt())} characters")
    if cfg["voices"]["enabled"]:
        _voices()
    report.check(*plugins_check())
    print(
        f"  · free memory: {free_memory.percentage()}% (minimum to transcribe {cfg['heavy']['min_free_memory_pct']}%)"
    )
    return 0 if report.ok else 1
