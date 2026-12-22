# Configuration

Tácito reads one JSON file, shared by the app and the pipeline: `~/.config/tacito/config.json`. Put only what you
change in it: every missing key takes its default, and nested tables merge key by key (so
`{"voices": {"threshold": 0.7}}` keeps the other `voices` defaults). A file that exists but is not a valid JSON object,
or whose known keys have the wrong type (`"llm": "x"`, `"live": {"chunk_s": "120"}`), is an error, never silently
replaced by the defaults: every pipeline command stops with `invalid config: ...` (one JSON line `{"ok": false,
"error": ...}` on stdout, exit 2) and `doctor` (below) reports it. The message names the file or the key, not its value.
Keys whose default is `null` are checked by declared type: `email.style` text or list, `email.my_email`, `live.engine`,
`llm.models.*` and `llm.openai_compatible.api_key_secret` text, `plugins.inline` object,
`plugins.secrets.<plugin>.<KEY>` text and `corrections.*` text; `null` is allowed where the default is `null`. Keys
Tácito does not know are kept and not checked.
[`config.example.json`](../config.example.json) shows the common keys.

- Set `TACITO_CONFIG=/path/to/config.json` to use another file. The pipeline then never moves or rewrites a config
  folder. A useful way to try settings without touching the real file.
- `scripts/build-app.sh` creates the file from `config.example.json` if no config exists yet, and points its `python`
  key at the interpreter of `pipeline/.venv` (the only one that can import `tacito`). If the file already exists it
  only updates `python`, keeping the previous file as `config.json.bak`. On Linux and Windows, **Set it up** in
  Settings, Permissions does the same with the environment it prepares in the data folder, and that one replaces
  `<clone>/pipeline/.venv` in the commands of this page (see [install-linux.md](install-linux.md) and
  [install-windows.md](install-windows.md)).
- Run `<clone>/pipeline/.venv/bin/python -I -m tacito doctor` after editing (`<clone>` is the folder of your clone; the
  system `python3` cannot import `tacito`): it checks the engine, the model provider, the voices model and the
  plugins, and transcribes nothing.
- The app's Settings window writes through `<clone>/pipeline/.venv/bin/python -I -m tacito settings set <key>
  <json-value>`, which changes only that key (see "`settings`" in [data-format.md](data-format.md)); API keys go to the
  Keychain with `settings secret`, never to this file.
- Paths accept `~`. Keys are `snake_case`.

The paths in this page and in the other documents are the ones of macOS. On Linux and Windows the same files live
here; `config.json`, the voice library and the plugins are in the configuration folder:

| Folder | macOS | Linux | Windows |
|---|---|---|---|
| Configuration | `~/.config/tacito` | `$XDG_CONFIG_HOME/tacito`, else `~/.config/tacito` | `%APPDATA%\Tacito` |
| Data (usage log, MCP activity, plugin data, backups) | `~/Library/Application Support/Tacito` | `$XDG_DATA_HOME/tacito`, else `~/.local/share/tacito` | `%LOCALAPPDATA%\Tacito` |
| Cache (chat sessions, heavy slots) | `~/Library/Caches/Tacito` | `$XDG_CACHE_HOME/tacito`, else `~/.cache/tacito` | `%LOCALAPPDATA%\Tacito\Cache` |
| Secrets | Keychain | The system keyring (Secret Service: GNOME Keyring, KWallet) | Windows Credential Manager |

Types below: string, number, boolean, list, object; `null` means "not set".

## Recording and detection (read by the app)

These keys are only read by the app (`Sources/TacitoCore/Config.swift` on macOS, `desktop/crates/core/src/config.rs` on
Linux and Windows); the pipeline ignores them.

| Key | Type | Default | What it does |
|---|---|---|---|
| `apps` | list of objects | Teams, Zoom, Slack, Webex, FaceTime and a browser entry | Meeting apps to watch: `{"name", "bundles": [bundle ID prefixes], "browser": bool}`. On Linux and Windows `bundles` holds the beginnings of program names, such as `zoom` or `ms-teams`. A browser needs one more clue than an open microphone (a calendar event, or a window titled Meet, Teams or Zoom) |
| `detect_after_s` | number | `5` | Seconds in a row with the microphone open by the meeting app before asking to record |
| `end_after_s` | number | `20` | Seconds in a row without microphone (or with the app closed) before the meeting counts as over |
| `min_seconds` | number | `30` | Shorter recordings are discarded |
| `max_hours` | number | `4` | Safety cap of one recording |
| `prompt` | string | `"auto"` | How to ask: `auto` (floating panel, plus a notification if allowed), `panel`, `notification` or `both` |
| `system_audio` | string | `"app"` | Audio of the others: `app` (only the processes of the meeting app) or `global` (all system audio except Tácito) |
| `use_meeting_microphone` | boolean | `true` | Record with the microphone the meeting app uses, if known |
| `use_calendar` | boolean | `true` | Use the calendar for title and participants and as a hint that a meeting is on |
| `calendar_margin_min` | number | `10` | Minutes around an event during which it counts as in progress |
| `ignored_calendars` | list | `["birthdays", "holidays"]` | Calendars to ignore (substring, case-insensitive). Also read by the pipeline |
| `python` | string | empty | The interpreter that launches the pipeline (`<clone>/pipeline/.venv/bin/python`); filled in by `scripts/build-app.sh`, or by **Set it up** on Linux and Windows |
| `live.background_transcription` | boolean | `true` | Keep the live transcript up to date every minute while recording (the live panel summary refreshes every 3 minutes), so live questions answer faster |

## Names, language and folders (`meetings_dir`, `me`, `others`, `room`, `language`)

| Key | Type | Default | What it does |
|---|---|---|---|
| `meetings_dir` | string | `"~/Documents/Tacito"` | Archive folder: `<meetings_dir>/<YYYY-MM-DD_HHMM>_<title>/`, plus `index.sqlite` and `INDEX.md` |
| `me` | string | `"Me"` | Label of your own track (the microphone) in transcripts |
| `others` | string | `"Others"` | Label of the meeting audio when voices are not separated |
| `room` | string | `"Room"` | Label of the single track of an in-person meeting (`import`) |
| `language` | string | `"en"` | Language of the transcription and of the texts the pipeline writes (`en` or `es`; any other code falls back to English for the pipeline's own strings and is passed by code to the model and the engine) |

## Transcription engines (`engine`, `whisper_cpp`, `mlx_whisper`, `parakeet`, `elevenlabs`)

`engine` is `whisper_cpp` (default), `mlx_whisper`, `parakeet` or `elevenlabs`. The first three run on your computer;
`elevenlabs` uploads the audio (see [privacy.md](privacy.md)). Only the settings of the chosen engine are used.
`mlx_whisper` and `parakeet` need a Mac with Apple Silicon; everywhere else only `whisper_cpp` and `elevenlabs` are offered.

| Key | Type | Default | What it does |
|---|---|---|---|
| `engine` | string | `"whisper_cpp"` | The engine of the final pipeline |
| `whisper_cpp.bin` | string | `"whisper-cli"` | The whisper.cpp binary (looked up on `PATH`, then in the usual folders of the system: `/opt/homebrew/bin` and `/usr/local/bin` on macOS, `~/.local/bin`, `/usr/local/bin` and `/usr/bin` on Linux, the WinGet and Scoop folders on Windows) |
| `whisper_cpp.models` | list | `["~/.local/share/whisper-models/ggml-large-v3-turbo.bin", "~/.local/share/whisper-models/ggml-large-v3-turbo-q5_0.bin", "~/.local/share/whisper-models/ggml-medium.bin"]` | Model files in order of preference; the first one that exists is used |
| `whisper_cpp.vad` | list | `["~/.local/share/whisper-models/ggml-silero-vad.bin"]` | Optional voice-activity model; without it silences are more likely to cause loops |
| `whisper_cpp.threads` | number | `6` | Threads for whisper.cpp |
| `whisper_cpp.max_context` | number | `0` | `0` stops text carrying over between windows (avoids hallucination loops); the glossary survives |
| `mlx_whisper.model` | string | `"mlx-community/whisper-large-v3-mlx"` | Hugging Face model of the `mlx_whisper` engine |
| `mlx_whisper.package` | string | `"mlx-whisper==0.4.3"` | The pinned package `uv` adds to run the `mlx_whisper` engine |
| `parakeet.model` | string | `"mlx-community/parakeet-tdt-0.6b-v3"` | Hugging Face model of the `parakeet` engine (it ignores the glossary) |
| `parakeet.package` | string | `"parakeet-mlx==0.8.0"` | The pinned package `uv` adds to run the `parakeet` engine |
| `elevenlabs.secret` | string | `"ELEVENLABS_API_KEY"` | Name of the secret that holds the ElevenLabs key (see Secrets below) |
| `elevenlabs.model` | string | `"scribe_v1"` | ElevenLabs speech-to-text model. The request sends the language code that matches `language` (for example `es` becomes `spa`); for a language it does not know, the code is left out and ElevenLabs detects it |

`mlx_whisper`, `parakeet` and the voices model run through `uv run --with <package>`, so `uv` must be installed; see
[privacy.md](privacy.md) for what they download. Each run has a timeout of 30 minutes or four times the length of the
audio, whichever is longer; ffmpeg conversions stop after an hour.

## Voices (`voices`)

Voices are separated locally with pyannote. Each voice leaves an embedding; once you name it, it joins the library
and later meetings recognise it when the cosine similarity reaches `voices.threshold`.

| Key | Type | Default | What it does |
|---|---|---|---|
| `voices.enabled` | boolean | `true` | Separate the others (or the room) into people |
| `voices.package` | string | `"pyannote.audio==4.1.1"` | The package `uv` adds to run pyannote |
| `voices.model` | string | `"pyannote/speaker-diarization-community-1"` | The Hugging Face model; it must already be in the local cache |
| `voices.device` | string | `"mps"` on macOS, `"cuda"` elsewhere | `mps` uses the Apple GPU and `cuda` an NVIDIA one when available; otherwise, and with any other value, it runs on the CPU |
| `voices.threshold` | number | `0.6` | Minimum cosine similarity to recognise a known voice |
| `voices.min_seconds_recognize` | number | `4` | A voice with less speech than this is not matched against the library |
| `voices.min_seconds_learn` | number | `15` | A named voice with less speech than this is not added to the library |
| `voices.embeddings_per_person` | number | `12` | How many recent embeddings the library keeps per person |
| `voices.library` | string | `"~/.config/tacito/voices.json"` | The voice library. Deleting it forgets every voice |

## Glossary and corrections (`glossary`, `extra_glossary`, `corrections`)

| Key | Type | Default | What it does |
|---|---|---|---|
| `glossary` | list | `[]` | Terms passed to the engine as its initial prompt of every window (not `parakeet`); without terms there is no prompt. Keep the lists short, about 200 tokens in all |
| `extra_glossary` | list | `[]` | More terms, added to `glossary`: names of clients, colleagues, products the engine spells wrong |
| `corrections` | object | `{"\\bchat ?gpt\\b": "ChatGPT"}` | Regular expression to replacement, applied (case-insensitive) after transcription. Your entries are added to the default one |

The glossary goes to the transcription engine only. It is not part of any prompt sent to a model.

## Summary, email and live (`summary`, `internal_domains`, `email`, `audio`, `live`)

| Key | Type | Default | What it does |
|---|---|---|---|
| `summary.enabled` | boolean | `true` | Write `summary.md` after transcribing (one model call) |
| `summary.model` | string | `"haiku"` | Model of the `summary` and `after` roles when `llm.provider` is `claude-code` and `llm.models` sets none (see [model-providers.md](model-providers.md)) |
| `summary.structured` | boolean | `true` | Also write `summary.json` (sections, tasks, goals) with the `after` step. Needs `summary.enabled` |
| `internal_domains` | list | `[]` | Email domains of your own organisation: an attendee outside them selects the `client` template. Empty means `client` is never chosen by domain |
| `email.model` | string | `"haiku"` | Model of the `email` role under `claude-code` when `llm.models` sets none |
| `email.style` | string or list | `null` | Style guide for the follow-up email: a file, a folder of `.md` files (`SKILL.md` first) or a list of them; up to 40000 characters in all. `null` means a neutral style |
| `email.my_email` | string | `null` | Your address, left out of the `to` list of the draft |
| `audio.bitrate` | string | `"64k"` | AAC bitrate of the compressed tracks |
| `audio.keep_wav` | boolean | `false` | Keep the `wav` files after compressing them to `m4a` |
| `live.model` | string | `"haiku"` | Model of the `live` and `brief` roles under `claude-code` when `llm.models` sets none |
| `live.engine` | string | `null` | Engine of live transcription; `null` uses `engine` |
| `live.chunk_s` | number | `120` | Longest piece of audio transcribed at once |
| `live.overlap_s` | number | `2` | Seconds of overlap in front of each chunk |
| `live.wait_s` | number | `60` | How long a query waits for the live lock or a heavy slot before answering with what is transcribed |
| `live.llm_timeout_s` | number | `120` | Longest wait for the model in a live call |
| `live.budget_s` | number | `105` | Time bound of a whole live call (the app stops it at 120 s) |
| `live.llm_reserve_s` | number | `40` | What a query leaves for the model when deciding to transcribe one more chunk |
| `live.names` | list | `[]` | Names that count as "you were mentioned" in live; matched without accents or case, whole word |

## Model provider (`llm`)

Which model writes the summary, the live answers, the after-meeting sections, the email and the brief. Summary:

| Key | Type | Default | What it does |
|---|---|---|---|
| `llm.provider` | string | `"claude-code"` | `claude-code`, `anthropic` or `openai-compatible` |
| `llm.models` | object | all `null` | Model per role (`default`, `summary`, `live`, `after`, `email`, `brief`); Settings clears it when you change the provider |
| `llm.max_tokens` | number | `8192` | Output limit sent to the HTTP providers |
| `llm.anthropic.api_key_secret` | string | `"ANTHROPIC_API_KEY"` | Name of the secret with the Anthropic key |
| `llm.anthropic.base_url` | string | `"https://api.anthropic.com"` | Anthropic API address |
| `llm.openai_compatible.base_url` | string | `"http://localhost:11434/v1"` | Base URL of any OpenAI-style server |
| `llm.openai_compatible.api_key_secret` | string | `null` | Name of the secret with the key, if the server wants one |

The full guide, with examples for Ollama and LM Studio, is [model-providers.md](model-providers.md).

## Plugins (`plugins`)

| Key | Type | Default | What it does |
|---|---|---|---|
| `plugins.dir` | string | `"~/.config/tacito/plugins"` | Where installed plugins live (one folder each) |
| `plugins.state` | string | `"~/.config/tacito/plugins-state.json"` | Which plugins are enabled, their non-sensitive settings and last errors |
| `plugins.data` | string | `"~/Library/Application Support/Tacito/plugins"` | Private data folder of each plugin, `<data>/<name>/` |
| `plugins.secrets` | object | `{}` | Maps a plugin setting to the name of a secret (`{"API_KEY": "MY_SECRET"}`) |
| `plugins.inline` | object | `null` | A plugin defined inside `config.json` itself |

See [plugins.md](plugins.md).

## Secrets (`secrets`)

| Key | Type | Default | What it does |
|---|---|---|---|
| `secrets.keychain_service_prefix` | string | `"tacito/"` | Prefix of the Keychain service names |

Keys never go in `config.json`. Every `*_secret` setting holds only the name of a secret. The pipeline looks the name
up in this order:

1. An environment variable with that name.
2. The secret store of the system, through the `keyring` library, with service `<prefix><NAME>` and your user as
   account. On macOS it is the Keychain, read and written with the `security` tool as generic passwords, so the entries
   of earlier versions keep working and no program has to ask for permission again.

To store one:

```
security add-generic-password -s tacito/ANTHROPIC_API_KEY -a "$USER" -w
```

`-w` as the last option makes `security` prompt for the value, so it never lands in your shell history. The app
launches the pipeline from the Dock or at login, where your shell variables do not exist, so use the Keychain for
anything the app should use.

On Linux and Windows, store it with the pipeline, which asks for the value on its standard input:
`python -I -m tacito settings secret anthropic`.

## Heavy work (`heavy`)

Transcription, voices and live transcription wait for free memory and a slot in a semaphore shared by every Tácito
process on the Mac. A slot is a folder `slot-<job>-<pid>` in `heavy.locks`; processes count and create slots under
`flock` on `heavy.locks/.semaphore.lock`, and a slot whose process died is removed by the next one that looks.
`scripts/build-app.sh` takes `slot-build-<pid>`; numbered `slot-<n>` folders with a `pid` file from older builds are
understood too, and a slot with no owner is removed after 60 s.

| Key | Type | Default | What it does |
|---|---|---|---|
| `heavy.locks` | string | `"~/Library/Caches/Tacito/locks"` | Folder of the semaphore slots |
| `heavy.max` | number | `3` | How many heavy jobs may run at once |
| `heavy.min_free_memory_pct` | number | `25` | Percentage of free memory (from `memory_pressure` on macOS, `/proc/meminfo` on Linux and `GlobalMemoryStatusEx` on Windows) required before a job starts; below it the job waits |

## Daily brief

The daily brief (`<clone>/pipeline/.venv/bin/python -I -m tacito brief day --send`) is not a config key: it reads your
agenda and sends a `brief.daily` event to the plugins that listen. To run it every weekday at 8:00, install the launch
agent with `scripts/install-daily-brief.sh`. It renders `scripts/launchd/local.tacito.daily-brief.plist` into
`~/Library/LaunchAgents`, logs to `~/Library/Logs/tacito-daily-brief.log` and prints the line to remove it. With no
plugin listening, nothing is sent. Details: [data-format.md](data-format.md).

## Upgrading from the pre-release Spanish version

An earlier, Spanish-only version kept its config in `~/.config/reuniones/config.json` with Spanish keys. While the new
file does not exist the old one is read in its place (and, like the new one, an invalid old file is an error). The first
pipeline command (or `scripts/build-app.sh`) writes the new config from the old one, translating the keys and writing
down the defaults the old file relied on (`~/Recordings/meetings`, `Yo`, `Otros`, `Sala`, `es`), and copies the voice
library. The old folder is never changed or deleted. With `TACITO_CONFIG` set nothing is moved. Meetings recorded
before the change keep working: see "Upgrading from the pre-release Spanish format" in
[data-format.md](data-format.md).
