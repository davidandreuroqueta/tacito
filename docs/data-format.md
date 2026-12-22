# Data format and CLI contract

Reference of every contract between the app, the pipeline and the plugins: the command line, the files of a meeting,
the JSON each command prints and the old on-disk format. One section per piece. Implementation: `pipeline/tacito/`
and `Sources/TacitoCore/`; the key tables live in `pipeline/tacito/legacy_keys.json`, mirrored in
`Sources/TacitoCore/LegacyKeys.swift`, and the shared samples in `Tests/ContractSamples/` are checked by both test
suites. Settings are in [configuration.md](configuration.md), plugins in [plugins.md](plugins.md), what leaves your
Mac in [privacy.md](privacy.md).

## Command line

Entry point: `<venv>/bin/python -I -m tacito <command>` (the interpreter of `pipeline/.venv`, the only one that can
import `tacito` and the `mcp` SDK). Every command prints one JSON line on stdout (except `search`/`list`/`pending`
without `--json`, `index`, `doctor` and `migrate` without `--json`, which print text); logs and warnings go to
stderr. Failure: the `after`, `task`, `email`, `ask`, `glossary`, `usage` and `models` commands print `{"ok": false, "error": "..."}` and exit 1; `import` and
`name-voices` print `{"state": "error", "error": "..."}` (with `folder`, and `title` and `reason` for `import`) and exit 1; `process`
prints `{"folder", "state": "error", "title", "error": "<type>: <message>"}`, logs the same on stderr and exits 1, and
bumps `retries` in `meta.json` when the transcription failed (a later failure, such as the index, does not use
up a retry; a failed summary does, but it is not an error of `process`: the transcript is there and it exits 0); wrong usage: exit 2. SIGTERM ends a command and the programs it started, with exit 143, and leaves the
meeting in the state it had. An invalid `config.json`
stops every command except `doctor` with `{"ok": false, "error": "invalid config: ..."}` and exit 2. `TACITO_CONFIG`
points to another `config.json` and disables the automatic config migration. Output is UTF-8 with `\n` line ends on every system.

The apps set `TACITO_UI_LANGUAGE` (`en` or `es`) to the language of their interface, and the errors a person can cause
or fix come in it: in `error`, in the `error` and `last_error` that end up in `meta.json` and in the state of the
plugins, and in the `detail` of `settings test-llm`. When `error` is translated, `error_en` carries the same reason in
English and the apps write that one to their log. Without the variable, as in a terminal, everything is in English. The
logs of the pipeline, the usage lines and the faults of a plugin's manifest always are. The texts are under `error` in
`pipeline/tacito/locales/`. This language is not `language`, which is the one of the summaries.

The folders below are the ones of macOS; [configuration.md](configuration.md) gives their place on Linux and Windows.

| Command | Usage | Result (stdout) |
|---|---|---|
| `process` | `process <folder> [--force]` | `{folder, state, title}`; see "Meetings left halfway" |
| `pending` | `pending [--json]` | the folders whose processing has not ended; see "Meetings left halfway" |
| `index` | `index [<folder>]` | rebuilds `index.sqlite` and `INDEX.md`; with a folder, only its entry, which it removes when the folder is no longer there (the app calls it after deleting an empty note) |
| `search` | `search <text> [--json] [-n N]` | rows `{folder, date, title, app, duration_min, participants, state, project, snippet}` |
| `list` | `list [-n N] [--json]` | the same rows |
| `import` | `import <audio> --title T --project P [--start ISO] [--participants "a,b"] [--process]` | last line `{folder, state, title, already_imported}` |
| `import` | `import <meeting.tacito> [--process]` | the same line, for a meeting sent by the phone app; see "Meetings from the phone app" |
| `notes` | `notes <folder>` | after editing `notes.md`: rewrites `transcript.md` and reindexes |
| `name-voices` | `name-voices <folder> '{"Speaker 2": "Dan"}'` | `{folder, state, voices}`; `""` removes a name; the voice joins the library (`voices.library`, changed under `flock` on `<library>.lock`) |
| `doctor` | `doctor` | checks tools, models and config; transcribes nothing |
| `live` | `live <folder> --transcribe`, `--mode summary\|minute\|five\|questions\|free [--question T\|-]`, `--mode panel`, `--segments [--since SEC]`, `--cards` | see "Live" |
| `after` | `after <folder>` | `{ok, folder, template, sections, tasks, untouched_goals}` |
| `task` | `task <folder> <id> --done true\|false [--text T]` | `{ok, task}` |
| `email` | `email <folder>` | `{ok, subject, body, to}` and writes `email.md` |
| `tasks` | `tasks send <folder> --plugin NAME [--hook N] [--ids 1,2]` | see "`tasks send`" below |
| `send` | `send <folder> --plugin NAME [--hook N]` | see "`send`" below |
| `plugins` | `plugins list\|catalog\|install\|uninstall\|enable\|disable\|config\|test ...` | see [plugins.md](plugins.md) and "Plugin files and output" |
| `brief` | `brief event ...`, `brief day ...` | see "Brief" |
| `ask` | `ask <question>\|- [--folder F] [--history JSON] [--session ID]`, `ask --end-session ID` | `{ok, answer, sources}` (and `session` with `--session`); see "`ask`" |
| `glossary` | `glossary list\|add <term>\|remove <term>` | `{ok, terms, base}`; see "`glossary`" |
| `settings` | `settings get\|set <key> <json-value>\|secret <provider> [--unset]\|test-llm` | `{ok, settings}`; see "`settings`" |
| `usage` | `usage [--days N]` | `{ok, since, calls, by_role, by_provider, total}`; see "`usage`" |
| `models` | `models [--provider P] [--base-url URL]` | `{ok, provider, models, suggested, error}`; see "`models`" |
| `mcp` | `mcp` | MCP server over stdio |
| `connections` | `connections` | `{ok, clients, unknown}`; AI tools with the MCP server configured or connected; see "`connections`" |
| `migrate` | `migrate [--dry-run] [--json] [--backup-dir DIR]` | see "Upgrading from the pre-release Spanish format" |

An old Spanish command or flag (`procesar`, `--forzar`, `brief dia --enviar`...) answers on stderr
`unknown command 'procesar' (renamed to 'process')` with exit 2. Names and flags are never translated by the CLI: the
app and the plugins must use the English ones. There is no language option on the command line: the language of the texts the
pipeline writes is `language` in `config.json` (`en` or `es`; any other code falls back to English for the pipeline's
own strings and is passed by code to the model).

### `ask`

`ask <question> [--folder F] [--history JSON] [--session ID]` answers a question about the meetings ("what did we
agree in the last one-on-one?", "which tasks of Ana are still open?") with the `ask` role, which uses the model of the
`live` role (150 s). With `-` as the question it reads it from standard input: the apps always do, because other
programs on the computer can see the arguments of a process. It writes nothing in the meetings folder but the index the first time, like `search`; with
`--session` it keeps the chat in a session file (see "Chat sessions").

- Without `--folder` it picks up to 6 meetings from the index: a full-text search that ORs the content words of the
  question (words of 3 or more letters that are not `patterns.stopwords` or `patterns.question_words` of any locale),
  or the latest meetings if nothing matches. When the question is about time (`patterns.recent_signal`: "last",
  "yesterday", "this week", "último", "ayer"...) the 3 latest meetings always come first (the 6 latest when
  nothing matches).
- `--folder F` (a name or path of a direct child of the meetings folder with `meta.json`) answers about that meeting
  only.
- The model gets, per meeting, title, date, participants, the summary (`summary.json` sections and tasks, else
  `summary.md`), `notes.md` and the transcript (`transcript.json`, else `transcript.md`), cut to share 60000
  characters among the meetings; then the open tasks (as the MCP `open_tasks`: all of them, or those of the meeting
  with `--folder`), today's date and the question. It answers in `language`, cites meetings by title and date and
  says so when the meetings do not hold the answer. Long dashes are removed.
- `--history` is a JSON list of earlier turns `[{"question": "...", "answer": "..."}]`; the last 4 go to the model
  so follow-up questions work. Each call without `--session` resends the whole context. With `--session`,
  `--history` is ignored.

```json
{"ok": true, "answer": "- ...", "sources": [{"folder": "/.../2026-11-25_1000_Weekly", "title": "Weekly", "date": "2026-11-25 10:00"}]}
```

`sources`: the meetings given to the model, the `--folder` one when there is one, in the form `search` prints. An
empty question (or longer than 2000 characters), an unknown flag or a `--history` that is not that list: `{"ok":
false, "error"}` and exit 2. Unknown folder or a model failure: `{"ok": false, "error"}` and exit 1.

#### Chat sessions

`--session ID` (8 to 64 letters, digits or dashes, chosen by the app, one per chat) keeps one conversation with the
model instead of resending everything on every question:

- The first question sends the meetings, the open tasks and the question, as above.
- A follow-up sends only the meetings of this question that the session has not sent yet (under `MORE MEETINGS:`)
  and the question. When every meeting was already sent, it sends only the question. When the search finds nothing
  for a follow-up, it falls back to the meetings this session already sent (not to the latest meetings), so "and
  who said that?" adds nothing.
- `claude-code`: the first turn runs `claude -p --session-id <uuid>`, later turns `claude -p --resume <uuid>` with
  only the new message, both in the fixed empty folder `~/Library/Caches/Tacito/claude-workdir` (Claude Code finds a
  session by its folder). If Claude Code no longer has the session, the turn starts a fresh one.
- `anthropic`: the session file keeps the messages and resends them with two prompt-cache breakpoints
  (`cache_control: {"type": "ephemeral"}` on the first message, which holds the meetings, and on the newest one), so
  follow-ups read the meetings from the cache.
- `openai-compatible`: the session file keeps the messages and resends them every turn.
- The session starts over by itself (and says so with `reset: true`) when the next message would take the chat past
  150000 characters (system prompt, questions, meetings and answers), after 20 turns, or when the provider or the
  model changed. The fresh session sends the meetings of the current question again.

```json
{"ok": true, "answer": "- ...", "sources": [...],
 "session": {"id": "chat-2f9c1d7a", "turns": 2, "context_chars": 41210, "new_meetings": 0, "reset": false}}
```

`turns`: questions answered in this session, this one included. `context_chars`: size of the chat so far.
`new_meetings`: meetings sent with this question. `reset`: this question started a new session.

`ask --end-session ID` deletes the session file: `{"ok": true, "session": "ID", "ended": true}` (`false` when there
was none). It does not delete Claude Code's own copy of the chat (see [privacy.md](privacy.md)).

Session file `~/Library/Caches/Tacito/chats/<ID>.json` (mode 0600, written by the pipeline only):

```json
{"id": "chat-2f9c1d7a", "provider": "claude-code", "model": "haiku", "folders": ["/.../2026-11-25_1000_Weekly"],
 "turns": 2, "context_chars": 41210, "claude_session": "<uuid>", "claude_cost_usd": 0.0123,
 "messages": []}
```

`messages` (`[{"role": "user"|"assistant", "content": "..."}]`) is empty for `claude-code`, which keeps the chat
itself. A file that cannot be read starts a new session.

### `usage`

`usage [--days N]` (default 30, 1 to 3650) sums the model calls of the last N days from the usage log:

```json
{"ok": true, "since": "2026-11-11T09:00:00+01:00", "calls": 12,
 "by_role": {"ask": {"calls": 5, "input_tokens": 52000, "output_tokens": 900, "cost_usd": 0.061, "seconds": 31.4}},
 "by_provider": {"claude-code": {"calls": 12, "...": "..."}},
 "total": {"calls": 12, "input_tokens": 88000, "output_tokens": 4100, "cost_usd": 0.093, "seconds": 120.5}}
```

Each bucket sums the known values; `input_tokens`, `output_tokens` and `cost_usd` are `null` when no call of the
bucket reported them.

Usage log `~/Library/Application Support/Tacito/usage.jsonl`: one line per model call of every role (`summary`,
`after`, `email`, `live`, `brief`, `ask`), failed calls included, written under `flock` on `usage.jsonl.lock`. Past
2 MB it is cut to its last 5000 lines. It never holds prompts or answers:

```json
{"at": "2026-12-11T10:02:03+01:00", "role": "ask", "provider": "claude-code", "model": "haiku", "seconds": 2.481,
 "input_chars": 41200, "output_chars": 310, "input_tokens": 10450, "output_tokens": 95, "cache_read_tokens": 9800,
 "cost_usd": 0.0031, "ok": true}
```

- `input_tokens`: all input tokens of the call, cache reads and writes included; `cache_read_tokens` is the part read
  from the prompt cache.
- `claude-code` runs with `--output-format json`: tokens come from its `usage` and the cost from `total_cost_usd`
  (for a resumed session, the difference with the previous turn, since Claude Code reports the session total). On a
  subscription the cost is what the same tokens would cost on the API, not a charge. Output that is not that JSON is
  taken as the answer, with unknown usage.
- `anthropic`: tokens from the response `usage`; `cost_usd` is `null`.
- `openai-compatible`: `prompt_tokens`, `completion_tokens` and `prompt_tokens_details.cached_tokens` when the server
  sends them, and `usage.cost` when it does (OpenRouter); otherwise `null`.

### `models`

`models [--provider P] [--base-url URL]` lists the models a provider offers, so the app can offer them before you
save a provider. Both flags default to the current config; `--base-url` must start with `http://` or `https://`.

- `claude-code`: the aliases `haiku`, `sonnet` and `opus`, without network.
- `anthropic`: `GET <base_url>/v1/models` with the configured key.
- `openai-compatible`: `GET <base_url>/models`, with the key when one is configured.

```json
{"ok": true, "provider": "openai-compatible", "models": ["llama3.1", "qwen3"], "suggested": "llama3.1", "error": null}
```

`suggested`: `llm.models.default` when it is in the list (for the configured provider), else `haiku` or
`claude-haiku-5-5` when listed, else the first model. A server that cannot be reached, a missing key or an odd answer
still prints `ok: true`, with `models: []` and the reason in `error`. An unknown provider or a bad flag: `{"ok": false,
"error"}` and exit 2.

### `glossary`

`glossary list | add <term> | remove <term>`: the user's dictionary, the terms the transcription engine must spell
right (see `glossary` and `extra_glossary` in [configuration.md](configuration.md)).

```json
{"ok": true, "terms": ["Globex", "Entra ID"], "base": ["Tácito"]}
```

`terms` is `extra_glossary`, the only key `add` and `remove` change; `base` is `glossary`, read-only here. The words
after `add`/`remove` are joined with one space and trimmed. A term must have 1 to 80 characters and no line breaks
or other control characters, otherwise `{"ok": false, "error"}` and exit 2. `add` ignores a term already there in
any case; `remove` removes it in any case; both keep the order and leave at most one spelling of each term. More than
500 terms: exit 1. A change rewrites `config.json` atomically under `flock` on `<config>.lock`, keeps the previous
file as `config.json.bak`, keeps every other key and writes the old key `glosario_extra` as `extra_glossary`.
If nothing changes, nothing is written. Without `config.json`, `add` creates it with only `extra_glossary` (the rest
keeps its defaults), unless the pre-release config (`~/.config/reuniones/config.json`) is still there unmigrated:
then it refuses with exit 1, because the new file would hide it.

### `settings`

What the app's Settings window shows and changes. Every form prints one JSON line on stdout; a failure is
`{"ok": false, "error": "..."}` with exit 2 for wrong usage or an invalid value and exit 1 at run time.

`settings get` prints `{"ok": true, "settings": S}` (sample: `Tests/ContractSamples/stdout-settings.json`):

```json
{"me": "Sam Taylor", "language": "en", "engine": "whisper_cpp",
 "engines": ["whisper_cpp", "mlx_whisper", "parakeet", "elevenlabs"],
 "voices_enabled": true, "summary_enabled": true, "summary_structured": true,
 "email_style": null, "my_email": null,
 "llm": {"provider": "claude-code", "providers": ["claude-code", "anthropic", "openai-compatible"],
         "models": {"default": null, "summary": null, "after": null, "email": null, "live": null, "brief": null},
         "effective": {"summary": "haiku", "after": "haiku", "email": "haiku", "live": "haiku", "brief": "haiku"},
         "anthropic": {"base_url": "https://api.anthropic.com", "key_set": false},
         "openai_compatible": {"base_url": "http://localhost:11434/v1", "key_set": false, "key_required": false},
         "claude_code": {"found": true, "path": "/usr/local/bin/claude"}}}
```

- `effective` is the model each role really uses (its own model, else `default`, else the provider's default), or
  `null` when none can be chosen (`openai-compatible` without `llm.models.default`).
- `key_set` says whether the provider's key is in the environment or the Keychain (see `secrets` in
  [configuration.md](configuration.md)); the value is never read out. `key_required` is `false` when
  `llm.openai_compatible.api_key_secret` is `null`.
- `email_style` is `email.style`; a list of style guides is shown one per line.
- `claude_code` is where the `claude` binary was found, if anywhere.

`settings set <key> <json-value>` writes one key and prints the fresh `get`. The value is JSON (`'"es"'`, `true`,
`null`). Accepted keys:

| Key | Value |
|---|---|
| `me` | non-empty text, one line, at most 80 characters (trimmed) |
| `language` | `"en"` or `"es"` |
| `engine` | one of `engines` |
| `use_calendar`, `voices.enabled`, `summary.enabled`, `summary.structured` | `true` or `false` |
| `email.style` | text of at most 2000 characters, or `null` |
| `email.my_email` | an email address of at most 200 characters, or `null` |
| `llm.provider` | one of `providers` |
| `llm.models.default`, `.summary`, `.after`, `.email`, `.live`, `.brief` | a model name of 1 to 100 characters without spaces or control characters, or `null` |
| `llm.anthropic.base_url`, `llm.openai_compatible.base_url` | an `http` or `https` URL of at most 300 characters |

Any other key or value: exit 2 and nothing is written. The write is the one `glossary` does: atomic, under `flock` on
`<config>.lock`, with the previous file kept as `config.json.bak`, every other key kept, old pre-release key names
written with their new names, and the same refusal when the unmigrated pre-release config is still there. A config
that has an old and a new name for the same key with different values is left alone (exit 1). If the value is already
there, nothing is written.

A key belongs to one server. When `llm.openai_compatible.base_url` changes to another host or port, the same write sets
`llm.openai_compatible.api_key_secret` to that server's name if a key is stored for it, else to `null`, so a key is
never sent to a server it was not saved for. `models --base-url` with another host sends no key.

A model name belongs to one provider. When `llm.provider` changes, or `llm.openai_compatible.base_url` changes to another
host or port while `openai-compatible` is the provider, the same write sets every chosen `llm.models.*` to `null`.
`openai-compatible` has no default model, so the apps then ask `models` for the list. With Ollama and LM Studio they save
`suggested` as `llm.models.default`; with any other server they ask you to choose.

`settings secret <anthropic|openai-compatible> [--unset]` reads the key as one line on stdin and stores it in the
Keychain under `<secrets.keychain_service_prefix><name>`, where `<name>` is `llm.anthropic.api_key_secret` or
`llm.openai_compatible.api_key_secret`. For `openai-compatible` with no secret name, it first sets
`llm.openai_compatible.api_key_secret` in `config.json` to the name of that server: `"OPENAI_API_KEY"` for
`api.openai.com`, else `"SERVER_<HOST>_API_KEY"` (for example `SERVER_OPENROUTER_AI_API_KEY`). `--unset` deletes the
Keychain entry and, for `openai-compatible`, sets the name back to `null`. An empty line is exit 2. It prints the fresh `get`; the key is never printed, logged or
put in an error.

`settings test-llm` makes one real, minimal call through the configured provider (role `summary`, 60 s) and prints
`{"ok": true, "working": true, "detail": "haiku: OK", "seconds": 1.42}`. A failing model is still exit 0, with
`working: false` and the error in `detail`.

## Files of a meeting

`<meetings_dir>/<YYYY-MM-DD_HHMM>_<Title>/` (`meetings_dir` defaults to `~/Documents/Tacito`).

What Tácito creates, here and in its other folders, only the user can read: files 0600, folders 0700. The Mac app and the
pipeline set it once for the whole process (`umask` 077), so a new writer needs nothing. Rewriting a file keeps the mode
it had.

| File | Content |
|---|---|
| `meta.json` (`version` 3) | `title`, `title_source` (`calendar`, `app`, `summary`, `imported`, `you`: typed by the user, and never replaced by the summary), `app_title`, `start`, `end`, `state` (`recording`, `recorded`, `transcribed`, `summarized`, `notes`, `error` with `error` and `retries`), `unfinished` and `summary_error` (see "Meetings left halfway"), `kind` (`meeting`, `notes`), `participants`, `duration_s`, `warnings`, `incidents`, `microphone` (the input devices used, in order, each `Name [transport]` with transport `built-in`, `bluetooth`, `usb`, `aggregate`, `virtual` or `other`; meetings recorded before say `integrado`, `agregado` or `otro`; shown to people, nothing parses it), `plugins_processed`, `sends` (per plugin, the last `meeting.send`: `{hook, state: pending\|sent\|error, at, error?, detail?}`), `project` (the project name, or `null` for "no project") with `project_source` (`you`: chosen by the user, `suggested`: preselected by the app and left as it was, `auto`: assigned by the app alone, `imported`: `import --project`; without `project_source` the meeting is undecided, and a `project` string without it reads as `imported`), ... Written by the app and the pipeline; unknown keys are kept |
| `me.wav/m4a`, `others.wav/m4a`, `room.wav/m4a`, `<track>.recovered.*` | audio tracks (`me`, `others`, or `room` for in-person) |
| `screen.mp4`, `screenshots/` | screen video and captures |
| `.meeting.lock`, `.summary.lock`, `.tasks-send.lock` | empty `flock` files. The pipeline changes `meta.json` only under `.meeting.lock`, re-reading it and changing only its own keys, so concurrent `process`, `summary` and `name-voices` never undo each other; `transcript.json`, `voices.json` and
`transcript.md` are written under it too (by `process`, `notes`, `summary` and `name-voices`, each re-reading
`meta.json` inside the lock), and `brief event --folder` writes `brief.json` under it. The app takes the same lock (exclusive `flock(2)` on `<folder>/.meeting.lock`) for every read-modify-write of its own: closing a recording, turning a discarded recording into a note (`meta.json`), changing the calendar event of a recording (`title`, `title_source`, `participants` and `event` in `meta.json`, without `event` for a call outside the calendar, then `brief.json` emptied to `{"ok": true, "brief_md": "", "goals": [], ...}` until the brief of the new event replaces it) and saving edited goals (`brief.json`). It waits at most 10 s, off the main thread, and on timeout writes nothing and shows the error. A `meta.json` that exists but cannot be read is never written over: the change fails and the file stays as it was. Anyone else rewriting these files must hold the lock too. On Windows, where `flock` does not exist, every lock file of this document is an exclusive lock of its first byte (`LockFileEx`, offset 0, length 1) |
| `transcript.json` | list of `{start, end, speaker, text, track, voice}` (`speaker`: the configured `me`/`others`/`room` label or a voice name; `track`: `me`, `others` or `room`, the audio file the times refer to, so the app plays the right one; meetings transcribed before it have no `track`, and the app then infers it from `speaker`) |
| `transcript.md`, `summary.md`, `notes.md`, `email.md` | text for people. `email.md` is `Subject: <subject>`, a blank line, the body |
| `notes.json` | `{paragraphs: [{text, ...}]}` with the instant of each paragraph, in seconds of the audio while it is being recorded (time asleep does not count) |
| `voices.json` | `{model, invitees, voices: [{id, track, label, name, source, similarity, seconds, sample, embedding}]}`; `track` is `me`/`others`/`room`, `source` is `known`/`calendar`; ids are opaque (`Speaker N`) |
| `summary.json` | see "After" |
| `brief.json` | the saved "Before" brief |
| `live/` | `state.json`, `segments.jsonl`, `answers.jsonl`, `mentions.jsonl`, `panel.json`, `cards.json`, `plugins.json` (see "Live") |
| `pipeline.log` | pipeline log (no secrets, prompts or transcript text; it can mention meeting titles and speaker names) |

### Meetings left halfway

- While it works, `process` keeps in `unfinished` what would be left to do if it were cut short: `summary`, or
  `delivery` (the index and the plugins). It removes the key when it ends, also when a transcription fails, which is
  `state: "error"`.
- When the model fails, the meeting keeps the state it had reached and `summary_error` says why (sample
  `meta.summary-failed.json`). A later run writes only the part of the summary that is missing, removes the key and,
  because the plugins had the meeting without its summary, dispatches `meeting.processed` again. A transcript too
  short to summarize is not a failure.
- `retries` counts the runs in which the transcription or the summary failed. A success removes it.
- `pending` lists the meetings in `recorded` or `error` with audio, the ones in `recording` whose audio has not changed
  for two minutes (the app went down), and the ones transcribed with `unfinished` or `summary_error`. A meeting with
  three `retries` is no longer listed. The app asks on launch, and once more two minutes later for a recording that was
  cut short just before.
- `process --force` starts again from the audio and forgets `retries`, `summary_error` and `plugins_processed`. Without
  audio it starts from the transcript. The app runs it for "Process again".

Name resolution (`storage.path` in Python, `MeetingFiles.url` in Swift): the current name if it exists; otherwise the
legacy Spanish name if it exists; otherwise the current name (for writing). Inside `live/` the same rule applies to
each file, and to the folder itself (`vivo/`). Writers always use the current names and the current keys. `tacito migrate`
never renames a file of a meeting (it only rewrites keys inside JSON). The pipeline may delete files it
derived itself: `voices.json` when a meeting is reprocessed with `voices.enabled` off (a separation that fails keeps
it, with the names given by hand), and the `wav` once compressed to `m4a`.
Nothing else renames or deletes a file of a meeting.

The user's project list lives in `<meetings_dir>/projects.json` (`{"version": 1, "projects": ["Acme", ...]}`, in
creation order, names unique ignoring case; sample `Tests/ContractSamples/projects.json`). The app appends to it when
the user creates a project and offers these names plus every `project` found in the meetings. When a recording ends,
the app scores the earlier meetings that have a `project_source` (same calendar series `event.id`, shared
participants, similar title words) and writes `project` with `auto` or `suggested`, or nothing when it has no clue;
any change by the user writes `you` and runs `notes <folder>`, so `transcript.md` and the index carry the new project
(sample `Tests/ContractSamples/meta.project.json`). A meeting the user or `import` already filed is never guessed again.
The project never decides whether a meeting is sent.

### Meetings from the phone app

The phone app (`mobile/`, see [mobile.md](mobile.md)) keeps each meeting in a folder with the names and keys above and
shares it as `<folder>.tacito`: a ZIP without compression that holds, at its root, `meta.json` and, when they exist,
`transcript.json`, `notes.md`, `notes.json` and `room.m4a`. Any other name, or a file over its size limit, rejects the
whole import. Sample of the unpacked folder: `Tests/ContractSamples/phone-meeting/`.

- `meta.json` carries `phone` (`{id, system}`: a random id of the meeting, and `ios` or `android`; on the phone also
  `deleted_at` while the meeting is in Recently deleted, which is never shared), `start`, `end`,
  `duration_s`, `title`, `title_source` (`default`, `summary` or `you`), `project`, `app` (`In person`), `warnings` and
  `sends`. `import` requires `start`, `end`, `duration_s` and `phone.id`, keeps only the keys it knows, keeps from
  `sends` only what is `sent` or `error` (a file cannot ask to send anything) and adds `imported` (`{source, at}`).
  A title with `title_source: you` survives the summary.
- `transcript.json` has the turns without voices. `import` names the speaker with the configured `room` label.
- With `room.m4a` the meeting is imported as `recorded`, so the pipeline transcribes it again and separates the
  voices. Without it, it is imported as `transcribed`, with its `transcript.md`.
- A meeting whose `phone.id` is already in `meetings_dir` is not imported again: the answer is the existing folder,
  with `already_imported` `true`.
- A file that cannot be imported answers `{folder: null, state: "error", title, error, reason}`. `reason` is `not_a_phone_meeting` when the
  file is not a ZIP or its `meta.json` is not one of the phone, and `null` for any other failure, such as a file that
  cannot be read. The Mac app reads both lines (samples `Tests/ContractSamples/stdout-import.json` and
  `stdout-import-refused.json`); it runs `import` without `--process` and puts the folder in its own queue.

The index lives in `<meetings_dir>/index.sqlite` (table `meetings`: `folder, date, title, app, duration_min,
participants, state, project`; FTS5 table `texts`: `folder, title, participants, summary, text, notes`) plus
`INDEX.md` (its notes link uses the resolved file name). `index` rebuilds it from scratch in one transaction (a
failed rebuild leaves the previous index); the first `list` or `search` on an empty index builds it the same way;
`process`, `notes`, `name-voices` and `index <folder>` update their own meeting, and wait up to a minute for a rebuild
in progress. `INDEX.md` is replaced whole. An old `indice.sqlite` is left alone.

## Brief "Before", daily brief and MCP (`brief.py`, `mcp_server.py`)

They only read the index (`mode=ro`) and the meeting folders. The only write is `brief.json` with `--folder`.
All accept `--index FILE` (default: the one from `config.json`).

### `brief event`

```
brief event --title T --start ISO [--end ISO] [--participants "a@example.com,Jane Doe"] [--folder F] [--index FILE]
```

- Validation: title up to 300 characters, ISO 8601 times (no zone = local time), up to 100 participants; `--folder`
  must exist.
- Previous meetings: earlier than `start`, with at least 2 invitees in common (1 if there is only one, not counting
  the configured `me`) or a similar title (Jaccard >= 0.5 ignoring `RE:`/`FW:`). The 5 most recent. An email matches
  a name when the words of its local part are in the name.
- Open tasks: from `summary.json` > `tasks` of each previous meeting (`done == false`); else bullets of `summary.md`
  that sound like follow-ups, or `- [ ]` items. At most 12.
- With previous meetings it calls the model (`live.model`, no tools, 90 s); without them it calls nothing. If the model
  fails: a brief without AI, `"ai": false` and `"warning"`.

```json
{"ok": true, "brief_md": "**With whom:** ...", "goals": ["..."], "ai": true,
 "previous": [{"folder": "/.../2026-12-01_1716_Title", "date": "2026-12-01T17:16:35+01:00", "title": "..."}],
 "open_tasks": [{"text": "...", "owner": null, "date": "2026-11-27", "title": "...", "folder": "/..."}],
 "warning": "only when the model failed"}
```

`brief.json` has this same shape (`goals` entries may be a string or `{text, covered}`).

### `brief day`

```
brief day [--send] [--date YYYY-MM-DD] [--agenda FILE] [--icalbuddy PATH]
```

- Agenda, in order: `--agenda FILE` if given, else `~/.config/tacito/today-agenda.json` if its `date` is the day (an app from before
  the rename may still write `~/.config/reuniones/agenda-hoy.json`, which is read as a fallback); a file larger than
  1 MB is ignored; `icalBuddy` (20 s); none (it is
  sent anyway, with the tasks).
- Open tasks: from meetings of the last 14 days.
- `--send` dispatches the plugin event `brief.daily` with `data = {"text", "meetings": [{"title", "start", "end"}],
  "open_tasks": [{"text", "owner", "date", "meeting_title"}]}` and `meeting: null`; each plugin receives only what its
  scopes allow (`summary`: `text`; `meeting.meta`: `meetings`; `tasks`: `open_tasks`, with `meeting_title` only for
  plugins that also have `meeting.meta`). Nothing is dispatched when there
  are neither meetings nor tasks. A failing plugin does not break the brief. With no plugin listening, `sent` is
  `false` and stderr says `brief.daily: no active plugin handles it`.
- Output: `{"ok": true, "text", "agenda_source": "today-agenda.json|icalBuddy|none", "sent", "plugins": [{plugin, ok,
  error}], "meetings": [{title, start, end}], "open_tasks": [...]}`.

### `today-agenda.json` (written by the app)

```json
{"date": "2026-12-02", "generated_at": "2026-12-02T07:55:00+01:00",
 "events": [{"title": "Committee", "start": "2026-12-02T10:00:00+01:00", "end": "2026-12-02T10:30:00+01:00",
             "participants": ["Jane Doe", "jane@example.com"]}]}
```

Rewritten at launch and when the calendar changes; at most 50 events and 1 MB; invalid events are ignored.

### `calendars.json` (Linux and Windows app only)

The calendars added in Settings, in the configuration folder. The pipeline does not read it.

```json
{"version": 1, "calendars": [
  {"id": "c1", "name": "Work", "kind": "link", "user": "", "address": ""},
  {"id": "c2", "name": "Team", "kind": "account", "user": "sam", "address": "https://calendar.example/dav/team/"},
  {"id": "c3", "name": "Exported", "kind": "file", "user": "", "address": "/home/sam/team.ics"}]}
```

A private link (`link`) and the password of an account (`account`) are secrets: they are in the secret store of the
system under `calendar-<id>`, never in this file.

### launchd

`scripts/launchd/local.tacito.daily-brief.plist` runs `brief day --send` at 8:00 Monday to Friday, log in
`~/Library/Logs/tacito-daily-brief.log`. Installed by `scripts/install-daily-brief.sh`. The label changed from
`local.tacito.brief-dia`: an old installation must be unloaded by hand:
`launchctl bootout gui/$(id -u)/local.tacito.brief-dia`.

### MCP server (`python -m tacito mcp`)

JSON-RPC 2.0 over stdio, one line per message, at most 1 MB; methods `initialize`, `ping`, `tools/list`, `tools/call`.
Read only. Server name `tacito`.

| Tool | Arguments | Returns |
|---|---|---|
| `search_meetings` | `query` (text up to 300), `limit` (1-50, default 10) | `{"meetings": [{folder, date, title, app, duration_min, participants, state, project, snippet}]}` |
| `transcript` | `folder` (name or path; direct child of the meetings folder with `meta.json`) | `{folder, file: "transcript.md"\|"notes.md", text (up to 200000 chars), truncated}` |
| `open_tasks` | `person` (optional) | `{"tasks": [{text, owner, date, title, folder}]}` (up to 100) |
| `person` | `name` (name or email) | `{name, seen_as, total_meetings, first, last, meetings: [{folder, date, title}] (up to 20), open_tasks (up to 30)}` |

An invalid argument gives `isError: true` with `{"error": "..."}`; an unknown tool, JSON-RPC error -32602. The tools
were renamed from their Spanish names (`buscar_reuniones`, `transcripcion`, `tareas_abiertas`, `persona`): clients that registered the
server under the old names must register it again and update any prompt that names them.

```
claude mcp add tacito -- <clone>/pipeline/.venv/bin/python -I -m tacito mcp
```

Activity log `~/Library/Application Support/Tacito/mcp-activity.json`, written by the server on `initialize` (one
session) and on each `tools/call` of a known tool (one call), atomically under `flock` on `mcp-activity.json.lock`:

```
{"clients": {"claude-code": {"name": "claude-code", "version": "2.1.0", "first_seen": "2026-12-01T09:00:00+01:00",
             "last_seen": "2026-12-02T09:00:00+01:00", "sessions": 3, "calls": 12,
             "tools": {"search_meetings": 9, "transcript": 3}}}}
```

Keyed by `clientInfo.name` from `initialize` (cut to 100 characters; `unknown` when missing or not text); `version`
is `clientInfo.version` or `null`. Times are ISO 8601 with offset. At most 50 clients: the one with the oldest
`last_seen` is dropped. No arguments and no results are written. A write that fails (or a lock held for more than
2 s) skips that record and prints one line on stderr per server run; the server keeps answering.

### `connections`

`connections` tells which AI tools have the MCP server configured and which have connected to it. Read only: it
opens each tool's config file only to look for a server named `tacito` (or one whose command line contains
`-m tacito mcp`) and never prints its contents; a missing or invalid file counts as not configured.

```
{"ok": true,
 "clients": [{"id": "claude-code", "configured": true, "config_path": "/Users/me/.claude.json", "connected": true,
              "name": "claude-code", "version": "2.1.0", "first_seen": "2026-12-01T09:00:00+01:00",
              "last_seen": "2026-12-02T09:00:00+01:00", "sessions": 3, "calls": 12}, ...],
 "unknown": [{"name": "my-agent", "version": null, "first_seen": "...", "last_seen": "...", "sessions": 1, "calls": 0}]}
```

`clients` always has these ids in this order (the app's `AIClients`), each with the config it reads:

| `id` | Config read | Servers key |
|---|---|---|
| `claude-code` | `$CLAUDE_CONFIG_DIR/.claude.json`, `~/.claude.json`, `~/.claude*/.claude.json` | `mcpServers`, `projects.*.mcpServers` |
| `claude-desktop` | `~/Library/Application Support/Claude/claude_desktop_config.json` (`~/.config/Claude` on Linux, `%APPDATA%\Claude` on Windows) | `mcpServers` |
| `codex` | `~/.codex/config.toml` | `[mcp_servers.*]` |
| `cursor` | `~/.cursor/mcp.json` | `mcpServers` |
| `vscode` | `~/Library/Application Support/Code/User/mcp.json` (`~/.config/Code` on Linux, `%APPDATA%\Code` on Windows), then `settings.json` | `servers`; `mcp.servers` |
| `gemini` | `~/.gemini/settings.json` | `mcpServers` |
| `devin` | none known: `configured` is `null` | |
| `opencode` | `~/.config/opencode/opencode.json` | `mcp` |

`config_path`: the first file where the entry was found, else `null`. `connected`: the activity log has a client
whose name maps to that id, matched case-insensitively by substring in this order: `claude-ai`,
`local-agent-mode` (the Claude Desktop Cowork shell sends `local-agent-mode-<server name>`), `claude desktop`,
`claude-desktop` -> `claude-desktop`; `claude-code`, `claude code` -> `claude-code`; `cursor` (Cursor sends
`cursor-vscode`) -> `cursor`; `visual studio code` (VS Code sends its product name: `Visual Studio Code`,
`Visual Studio Code - Insiders` or, in the OSS build, `Code - OSS`), `code - oss`, `vscode`, `vs code` ->
`vscode`; `codex` (`codex-mcp-client`) -> `codex`; `gemini` (`gemini-cli-mcp-client`) -> `gemini`; `devin` ->
`devin`; `opencode` -> `opencode`. Several
names of one id are merged: sessions and calls add up, `first_seen` is the earliest, and `name`, `version` and
`last_seen` come from the latest. Without activity: `connected: false`, `null` texts and zero counts. Names that map
to no id go to `unknown`, newest first.

## After, email and sending tasks (`after.py`, `email_draft.py`)

### Templates (`pipeline/tacito/templates/{client,internal,one-on-one,committee}.md`)

Choice, in order: `meta.json.template` if it is one of the four; "committee" in the title (or `event.title`) ->
`committee`; an attendee with an email outside `internal_domains` (config) -> `client`; 2 people -> `one-on-one`;
otherwise `internal`. `internal_domains` is empty by default (then `client` is never chosen by domain).

### `after <folder>` -> `summary.json`

One model call (`summary.model`, 900 s) reading `transcript.json`, `notes.md`/`notes.json` and `brief.json`.
Written atomically, serialised with `flock` on `<folder>/.summary.lock` (it was `.resumen.lock`; the two names never
coexist in practice, nothing reads the old lock).

```json
{"template": "client",
 "sections": [{"title": "Agreements", "points": [{"text": "...", "author": "notes", "at_s": 754},
                                                  {"text": "...", "author": "ai", "at_s": null}]}],
 "tasks": [{"id": 1, "text": "...", "owner": "Alex", "due": "2026-12-05", "at_s": 812, "done": false,
            "links": {"linear": {"ref": "ACME-12", "url": "https://linear.app/..."}}}],
 "untouched_goals": ["..."]}
```

- `author: "notes"`: the line of `notes.md` as written, with its `at_s` from `notes.json`; everything else is `ai`.
  Notes the model does not use go to a final section.
- `at_s`: seconds from the start of the meeting (integer) or `null`. It was called `minute` (and `minuto` before
  that); readers accept both and `migrate` rewrites them as `at_s`. `due`: `YYYY-MM-DD` or `null`. No long dashes in any text.
- `links`: one object per plugin that received the task, `{"<plugin>": {"ref", "url"}}` (`url` https only, or `null`).
  Legacy `linear`/`linear_url` task keys are read as `links.linear` and rewritten as `links` on the next write.
- Regenerating keeps `done` and `links` of tasks with the same text; vanished tasks that were done or linked stay at
  the end. Ids are renumbered 1..n. Open tasks are `summary.json` > `tasks` with `done == false`; if it is missing
  the readers try the old `tareas.json`, then `summary.md`.

### `task <folder> <id> --done true|false [--text T]`

`{"ok": true, "task": {...}}`. Unknown id or no `summary.json`: `ok: false`. The ids change when the summary is
regenerated, so the app also sends the text it shows: `--text` marks the task with that text (the one with `<id>` when
several have it), and answers `ok: false` when none has it.

### `email <folder>`

A draft of the follow-up email. The prompt (role `email`, 300 s) includes the style guide from `email.style` (file,
folder or list; from a folder its `.md` files with `SKILL.md` first, each under a `### <path>` header, 40000
characters in total); without `email.style` a neutral style. Data: title, meeting date and today's, attendees,
sections and tasks. Long dashes are removed. It writes `email.md` (`Subject: <subject>`, blank line, body) and sends
nothing.

```json
{"ok": true, "subject": "...", "body": "...", "to": ["jane@example.com", "alex@example.com"]}
```

`to`: attendee emails minus the recorder's (`email.my_email` or the name that starts with the configured `me`).

### `tasks send <folder> --plugin NAME [--hook N] [--ids 1,2]`

Sends tasks of `summary.json` to the `task.send` hook (index `--hook`, 0 by default) of an enabled plugin. Without
`--ids`, every task not done. Two sends of one meeting never overlap (`flock` on `<folder>/.tasks-send.lock`, held
while the plugin runs). The `summary.json` lock is taken only to read the tasks and, after each task, to re-read the
file and add its link, so `task --done` and `after` never wait for a plugin. The link goes to the task with the text
that was sent, whatever its id is by then; a task that disappeared meanwhile is reported in `errors` (`sent, but the
task is no longer in summary.json`).

- A task with `links.<plugin>` is not sent again: it goes to `already`.
- Envelope of each task: `{"id", "text", "owner", "due", "at_s"}`. `mcp_tool` hook: one call per task; the `result`
  mapping must give a non-empty `ref`, otherwise the error is `result mapping gave no ref (response keys: a, b)`
  (keys only). `command` hook: one run with all pending tasks in `data.tasks`, answering `{"ok": true, "results":
  [{"id", "ref", "url"} | {"id", "error"}]}`.
- `summary.json` is saved after each task sent, so repeating never duplicates; a failure does not mark the task.

```json
{"ok": true, "plugin": "linear", "sent": [{"id": 1, "ref": "ACME-12", "url": "https://linear.app/..."}],
 "already": [2], "errors": []}
```

Any error entry, a plugin not enabled or without `task.send`: `ok: false` and exit 1.

### `send <folder> --plugin NAME [--hook N]`

Sends the meeting to the `meeting.send` hook (index `--hook`, 0 by default) of an enabled plugin. Nothing reaches a
`meeting.send` hook unless the user asks: the app runs this command from the button of the meeting window and from
the action of the "Recording finished" notification.

- If `meta.json` has `plugins_processed`, the hook runs now with the data of `meeting.processed` (`summary`, `tasks`,
  `transcript`, `notes`, filtered by scope).
- Otherwise the request waits: `sends.<plugin>` becomes `{"hook", "state": "pending", "at"}` and `process` runs it
  right after stamping `plugins_processed`. Both steps read and write `meta.json` under `.meeting.lock`, so a request
  made while the meeting is being processed is either sent by `process` or sent now, never lost. A pending request
  whose plugin is no longer enabled when processing ends becomes an `error`.
- The result is kept in `meta.json` as `sends.<plugin>`: `{"hook", "state": "sent", "at", "detail"}` (`detail`: the
  subtitle, or else the title, of the first card) or `{"hook", "state": "error", "at", "error"}`. Cards are stored
  like those of `meeting.processed`, with `event: "meeting.send"`.
- Sending again runs the hook again; hooks must be idempotent.

```json
{"ok": true, "plugin": "sharepoint", "hook": 0, "state": "sent", "at": "2026-12-02T11:05:00+01:00",
 "detail": "alice/2026-12/2026-12-02 1000 Acme quarterly review.md"}
```

`state: "pending"` is also `ok: true`. A failure of the hook (`state: "error"`), a plugin not enabled or without
`meeting.send`, or a folder without `meta.json`: `ok: false` with `error`, and exit 1. Wrong arguments: exit 2.

## Live (`live.py`, `live_panel.py`, `plugins/live.py`)

```
live <folder> --transcribe
live <folder> --mode panel
live <folder> --segments [--since SEC]
live <folder> --cards
live <folder> --mode summary|minute|five|questions|free [--question TEXT|-]
```

`--question -` reads the question from standard input, as `ask -` does.

One JSON line; error `{"ok": false, "error": "..."}` and exit 1; SIGTERM: `{"ok": false, "error": "cancelled"}` and 143.
Files in `live/`: `state.json` (`covered`, `updated_at`, `me`, `others`), `segments.jsonl` (`{speaker: "me"|"others", start,
end, text}`), `answers.jsonl`, `mentions.jsonl` (`{at_s, text, reason: "name"|"question"}`), `panel.json`,
`cards.json`, `plugins.json`; locks `.lock`, `.panel.lock`, `.plugins.lock`, `.cards.lock`.
Every `at_s` is seconds from the start of the meeting: in an answer or a command result it is how far the audio
reached; in a panel item, mention or card, where it was said. It was `minute` (and `minuto`); readers accept both. The
mode called `minute` (`--mode minute`, "the last minute") is a different thing and keeps its name.

### Engine (`live.engine`)

`null` (default) = the engine of the final pipeline (`engine`). Any engine works, e.g. `"parakeet"` (no glossary, no
punctuation, ~30 s phrases, so it is not the default).

### `--transcribe`

```json
{"ok": true, "mode": "transcribe", "busy": false, "at_s": 341.3, "covered_until": 341.3, "transcribed": 341.3,
 "seconds": 19.9, "new_mentions": [{"at_s": 319.09, "text": "Likewise, Sam.", "reason": "name"}]}
```

"You were mentioned": after catching up, every `others` segment containing a name from `live.names` (no accents or
case, whole word) gives `reason: "name"`; one with "?" and a second-person word gives `reason: "question"`. Saved to
`live/mentions.jsonl` without repeating `(at_s, text)`; `new_mentions` only has this call's.

### `--mode panel`

Incremental passive panel in `live/panel.json`; only the previous panel plus the new segments go to the model
(`live.model`). With no new segments the model is not called and the saved panel returns with `"new": false`. If the
model fails: `ok: false` and the saved panel does not change. Serialised with `flock` on `live/.panel.lock`.

```json
{"ok": true, "mode": "panel",
 "decisions": [{"text": "...", "at_s": 57}],
 "tasks": [{"text": "...", "owner": "Dan", "at_s": 27}],
 "questions": [{"text": "...", "at_s": 260}],
 "covered_until": 341.3, "new": true, "at_s": 341.3, "new_mentions": [], "seconds": 13.2}
```

Up to 20 items per list, texts up to 300 characters without long dashes.

### `--segments [--since SEC]`

Read only: segments of `segments.jsonl` with `start >= since`, in order.

```json
{"ok": true, "mode": "segments", "since": 300.0, "covered_until": 341.3,
 "segments": [{"speaker": "others", "start": 302.79, "end": 306.7, "text": "..."}]}
```

### `--cards`

Cards from plugins with `live.segments` hooks. It does not transcribe nor take the `live/` lock or the heavy-process
semaphore.

```json
{"ok": true, "mode": "cards",
 "cards": [{"plugin": "issue-keys", "event": "live.segments", "id": "ACME-12", "title": "ACME-12",
            "subtitle": "Mentioned by Bob Chen", "fields": [{"label": "Status", "value": "In progress"}],
            "url": "https://tracker.example/ACME-12", "state": "ok", "at_s": 12.0}]}
```

- Batch: segments whose key `"<start>|<speaker>"` is not in `live/plugins.json` > `dispatched`, as `{speaker, start,
  end, text}` in `data.segments` (only if the plugin has the `segments` scope). Without a batch or without plugins with
  `live.segments`, it returns the saved cards.
- Hook without `match`: one run with the batch. Hook with `match`: one call per new match (at most 20 per batch), all in
  one MCP session, with `match` and `segment` in the template. A hook with `match` requires the `segments` scope.
  `seen` keeps at most the 1000 most recent matches per hook.
- Budget: 45 s per call for all hooks (10 s each). A hook that no longer fits gets its batch on the next call. On
  timeout the hook's MCP server gets SIGTERM, then SIGKILL. Three failed runs in a row silence the plugin for that
  meeting; a success resets the counter. Failures go to the plugin's last error and never fail `--cards`.
- A failing hook keeps its batch: segments stay in `deferred` and its matches do not go to `seen`. In a hook with
  `match` each call stands on its own: the cards of the good ones are kept and their matches go to `seen`; a call with
  no answer (time limit, lost connection) leaves its segment in `deferred`; a call the tool answers with an error, such
  as an issue that does not exist, is dropped until someone says it again. The run counts as failed only when no call
  worked and one had no answer.
- Cards are sanitised (at most 20 per answer; `url` http/https only; texts up to 300 characters; `state` `ok`,
  `pending`, `error`; `at_s` in seconds, by default the `start` of the originating segment; a plugin card that says
  `minute` is read as `at_s`). They are stored in `live/cards.json` replacing the same `plugin` + `event` +
  `id`, sorted by `at_s`, at most 200. A `cards.json` written before the rename keeps `minute` until it is rewritten or `migrate`
  runs; readers (`legacy.upgrade("live_cards", ...)`, `LegacyKeys.upgrade(.liveCards, ...)`) take it as `at_s`. Never
  enter a model prompt.
- State in `live/plugins.json`: `{"dispatched": [...], "seen": {"<plugin>#<hook>": [...]}, "failures": {"<plugin>": n},
  "deferred": {"<plugin>#<hook>": [...]}}`. Two concurrent `--cards`: the second runs no hooks (`flock` on
  `live/.plugins.lock`) and returns what is saved. The `plugins.json` of old meetings is not converted.

## Plugin files and output (`pipeline/tacito/plugins/`)

The plugin format, events, scopes, approval and security model are in [plugins.md](plugins.md). What matters as a
file contract:

- Every `plugins` subcommand prints one JSON line on stdout and the rest on stderr. Exit 0 if `ok`, 1 on failure, 2
  on wrong usage. `plugins list --json` gives `{"ok": true, "sdk": true, "plugins": [...], "invalid": [...]}`; each
  plugin has `name`, `version`, `description`, `status` (`disabled`, `enabled`, `needs_approval`), `hash`, `scopes`,
  `servers`, `hooks`, `user_config` and `last_error`, plus the display fields: `display_name` (else `name`), `summary`
  (else `description`), `category`, `author`, `homepage`, `icon` (absolute path of the PNG or `null`), `symbol`,
  `tint`, `readme` (the plugin's `README.md`, at most 20000 characters, or `null`), `source` (`bundled` when it is an
  exact copy of a plugin in the repository's `plugins/`, else `custom`), `modified` (`true` when it has the name of a
  bundled plugin but its files differ: an edited copy, an older version or another plugin) and `dir` (its folder).
  Sample: `Tests/ContractSamples/stdout-plugins-list.json`.
- What the approval screen shows comes from the same list. Each item of `servers` has `name`, `kind`, `url`, `command`,
  `env` (the names of the environment variables its process gets: those it declares and the sensitive settings) and
  `headers` (the names of the HTTP headers it sends). Each item of `hooks` has `event`, `index`, `kind`, `label`,
  `server`, `tool`, `input` (the template of the call as JSON text, or `null`), `match` (or `null`), `command` and
  `env`. Values of variables and headers never appear.
- `plugins catalog --json` lists the plugins shipped in the repository (`apple-notes` only on macOS): `{"ok": true, "dir": "<repo>/plugins",
  "plugins": [...], "invalid": [...]}`, from the folders with a `plugin.json` right under `<repo>/plugins/` or one
  level deeper (`plugins/examples/*`), where `<repo>` is two levels above the installed `tacito` package. Each item
  has `name`, `version`, `description`, the display fields above but `source`, `modified` and `dir`, `scopes`, `events` (the
  events its hooks listen to) and `installed` (a folder of that name exists in `plugins.dir`). Sample:
  `Tests/ContractSamples/stdout-plugins-catalog.json`.
- `plugins install <name>` copies a bundled plugin into `plugins.dir` (created if missing) and prints
  `{"ok": true, "name": ..., "status": "disabled"}`; it never carries an earlier approval, so it still has to be
  enabled with `--hash`. A name already in `plugins.dir` or not in the catalog is exit 1.
- `plugins uninstall <name>` only takes bundled names: it disables the plugin, deletes its sensitive settings from the
  Keychain (those of the installed copy and those of the bundled one), removes `plugins.dir/<name>` (only the link, if
  it is a symlink) and keeps its data folder; it prints `{"ok": true, "name": ..., "status": "disabled"}`. A
  custom plugin is exit 1: remove its folder by hand.
- A plugin's state (enabled, non-sensitive config, last error) is `plugins.state`; its data folder is
  `plugins.data/<name>/`; both are set in [configuration.md](configuration.md).
- `hash` (what `plugins enable --hash` approves) is a SHA-256 over every file of the plugin folder: for each file,
  sorted by relative path, the path, the owner execute bit and the SHA-256 of its content (a symlink counts as its
  target text). Only a file named `.DS_Store`, which the Finder writes when you look at the folder, is left out. Any
  other change to the folder, compiled Python included, sets the plugin to `needs_approval`. A symlink that leaves the
  folder makes the plugin invalid. Tácito runs plugins with `PYTHONDONTWRITEBYTECODE=1`, so that running one does not
  change its own hash.
- Without the `meeting.meta` scope, `meeting.id` is `HMAC-SHA256(key, "<plugin>\0<folder name>")` cut to 32 hex
  characters. The key is 32 random bytes created once in `plugins.data/.meeting-id-key` (mode 0600) and kept across
  runs, so the id is stable per meeting and plugin but cannot be matched against guessed folder names. Deleting the
  key changes every id.
- `meeting.processed` is dispatched once per meeting: `process` stamps `plugins_processed` (an ISO date) in
  `meta.json` afterwards. `process --force` clears it, and so does a summary that arrives after having failed. Delivery is at least once, so hooks with side effects must
  be idempotent.
- Cards from `output.cards` are sanitised and stored in `live/cards.json` with `event: "meeting.processed"` (see
  "Live"). A plugin failure goes to `last_error` and never changes the meeting. Plugin output never enters a model
  prompt.
- Inside the envelope the names are English: `title`, `start`, `participants`, `text`, `owner`, `due`, `at_s`,
  `done`, and transcript segments are `{speaker, start, end, text}` with `speaker` `me` or `others`.

## Upgrading from the pre-release Spanish format

Meetings recorded by the Spanish-key version (`meta.json` `version` 2) keep working without migration: readers resolve
legacy file names and rename legacy keys on read (`legacy.upgrade(kind, doc)` / `LegacyKeys.upgrade`); a command that
writes to such a meeting (mark a task, name a voice, regenerate the summary, send tasks) reads the old keys, writes the
new keys into the same file and loses no unknown key nor the old `linear` links. Keys that are data (a person called
"voz" in the voice library, a plugin called `tareas` in `links`, a section titled "estado") are never renamed.

`python -m tacito migrate [--dry-run] [--json] [--backup-dir DIR]` rewrites, in place, the JSON of the meetings in
`meetings_dir` with the current keys (`meta.json`, `transcript.json`, `voices.json`, `notes.json`, `summary.json`/
`tareas.json`, `brief.json`, and the JSON/JSONL of `live/`):

- It **never renames, moves or deletes** a file or folder. The legacy names (`resumen.json`, `notas.json`, `voces.json`,
  `vivo/`, `yo.wav`, `capturas/`, `resumen.md`...) stay and readers resolve them forever. A file only changes its
  content, with the same indentation.
- Before writing anything it copies every file it will touch to `--backup-dir` (default: a dated folder under
  `~/Library/Application Support/Tacito/backups`; it must not exist yet and must be outside the meetings folder),
  writes a `manifest.json` with SHA-256 hashes and reads each copy back. If the verification fails nothing is written.
- `meta.json` goes last and carries `version: 3`, so a meeting interrupted half way is read correctly and the next run
  finishes it without duplicating or losing files. Folders recorded in the last 2 minutes (audio still being written),
  symlinks and folders that are not Tácito's are skipped and listed under `skipped`.
- Meetings already at `version` 3 are scanned too: the seconds field `minute` (summary points and tasks, live answers,
  mentions, panel items and `live/cards.json`) is rewritten as `at_s`, so a second run finds nothing to do.
- A file where a legacy key and its new twin hold different values is not rewritten (`conflict`).
- Each file is compared with its backed-up original and rewritten under the meeting's `.meeting.lock`, so it never
  overwrites a change the app or the pipeline made meanwhile (that stops the run with `the file changed after the
  backup`).
- On error it does not raise: `ok: false`, `error`, and `failed: {file, error}`.
- After rewriting it rebuilds the index (`indexed`: number of meetings). The old `indice.sqlite` and `INDICE.md` are left
  and reported under `leftovers` so they can be deleted by hand.
- Run it with the app closed. `--dry-run` prints what would change and writes nothing.

Result with `--json`: `{ok, dry_run, meetings, migrated, already, skipped: [{folder, reason}], files, backup, indexed,
actions: [{meeting, path}] (dry run), warning?, failed?, error?, leftovers?}`; without `--json` the dry run prints
one `rewrite <path>` line per file.
