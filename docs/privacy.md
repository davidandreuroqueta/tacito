# Privacy

Tácito records meetings, so this page says exactly what stays on your Mac and what can leave it, piece by piece. It
describes what the code does; if you change an option, read its row. It says "Mac" throughout, and the same holds on
Linux and Windows unless a row says otherwise; the folders of each system are in [configuration.md](configuration.md).

**Tell the people in the meeting that you are recording.** Many places require their consent, and it is the polite
thing to do.

## What leaves your Mac

With the defaults (`whisper_cpp` for transcription, voices on, the `claude-code` provider for the summary), audio
never leaves your Mac and text goes to Anthropic through your own Claude Code login. Everything else in this table is
opt-in.

| Piece | What leaves the Mac | Where to |
|---|---|---|
| Recording (microphone, meeting audio, screen video, screenshots, notes) | Nothing | Stays in the meeting folder |
| Transcription with `whisper_cpp`, `mlx_whisper` or `parakeet` | Nothing while transcribing. The first run of `mlx_whisper` and `parakeet` downloads the model, and `uv` downloads the engine package (see Downloads) | Hugging Face, PyPI |
| Transcription with `elevenlabs` | **The audio**: each track is converted to a 48 kbps AAC file and uploaded | `api.elevenlabs.io`, only if you set `"engine": "elevenlabs"` |
| Voices (pyannote) | Nothing while processing. The model is downloaded once, beforehand (see Downloads) | Hugging Face, once |
| Summary, live answers, Ask Tácito, after-meeting sections, email draft, brief | **Text**: see "What the model receives" | The provider you choose (next three rows) |
| Provider `claude-code` | The text, through the `claude` command and your Claude Code account | Anthropic, under the terms of that account |
| Provider `anthropic` | The text, with your API key | `api.anthropic.com` (or `llm.anthropic.base_url`) |
| Provider `openai-compatible` | The text, with your key if you set one | The address in `llm.openai_compatible.base_url`. With Ollama or LM Studio on your Mac (`localhost`), **nothing leaves the Mac** |
| Plugins | Only the data of the scopes you approved, and then wherever the plugin sends it | Up to the plugin (see Plugins) |
| MCP server (`python -m tacito mcp`) | Nothing by itself: it talks over stdio to the client that started it | The client you connect decides (see MCP server) |
| Calendar on macOS | Nothing: it is read on your Mac (EventKit, and `icalBuddy` for the daily brief) | Nowhere |
| Calendar on Linux and Windows | Requests to read the calendars you add, with their private link or your user and password. Nothing about your meetings is sent | The server of each calendar, every 15 minutes; with an `.ics` file, nowhere |
| Telemetry, analytics, update checks, crash reports | None. The Mac app has no network client, and the one of the Linux and Windows app only reads the calendars you add | Nowhere |

## Recording

The microphone, the meeting app's audio and (only if you choose "With screen") the screen video are written to the
meeting folder under `meetings_dir`. They are never sent to a model. Frames taken from the screen video stay in the
folder too, and the model only ever receives text.

## Transcription

- `whisper_cpp`, `mlx_whisper` and `parakeet` run on your Mac.
- `elevenlabs` is a paid cloud service. Only if you set `"engine": "elevenlabs"`, the pipeline uploads the meeting's
  audio to `api.elevenlabs.io`, together with your ElevenLabs key, to get the text back. ElevenLabs' own terms
  govern what it does with the audio. If recordings must stay on your Mac, do not use this engine.

## Voices

pyannote runs locally, in offline mode. It needs its model in the Hugging Face cache, which you download once from
huggingface.co (accepting the model's licence and using a Hugging Face access token). After that, no network is used.
`python -m tacito doctor` says whether the model is in the cache.

Each voice leaves an embedding (a vector of 256 numbers, a voice fingerprint, not audio). It is stored in the
`voices.json` of the meeting. When you name a voice, its fingerprints are also added to the library `voices.library`
(`~/.config/tacito/voices.json` by default). Deleting that file forgets every named voice; deleting a meeting's
`voices.json` removes that meeting's fingerprints.

## What the model receives

Only text. Never the audio, the video, the screenshots, the voice fingerprints, your glossary or the output of a
plugin.

| Role | What is sent |
|---|---|
| `summary` | The transcript (with times and speaker labels), your notes, and the participants' names from the calendar |
| `after` | The same, plus the goals of the brief before the meeting and the chosen template |
| `email` | The meeting title and date, attendees' names, the summary sections and the tasks, plus your email style guide if you set `email.style` |
| `live` | The meeting title, your notes, the transcript so far (all of it or the last minutes, depending on the question) and your question |
| `ask` (Ask Tácito) | Your question, and for up to six meetings found in the local index (or only the meeting you have open): title, date, participants, summary, notes and part of the transcript, plus the open tasks; at most about 60,000 characters of meetings per question. In a chat session the meetings already sent are not sent again; without one, the last answers of the chat go along |
| `brief` | The event title, time and invitees, the first part of the summary of earlier meetings with the same people or title, and open tasks |

That text goes to the provider you chose, and nowhere else. See [model-providers.md](model-providers.md) to choose or
to go fully local.

## Plugins

A plugin is code you install and approve. It receives, per hook, only the data of the scopes you approved. Without
`meeting.meta` it gets only an opaque meeting id, keyed with a random secret kept on your Mac, so a plugin or the
server it talks to cannot recover the date or title by guessing folder names:

| Scope | What the plugin can receive |
|---|---|
| `meeting.meta` | Title, start time, app, participants and project, the meeting folder name (which holds its date and title), the day's meetings for `brief.daily` and the meeting title of each open task |
| `segments` | Live transcript segments (speaker, times, text) |
| `summary` | The summary sections, and the text of the daily brief |
| `tasks` | The meeting's tasks and your open tasks |
| `transcript` | The full transcript |
| `notes` | Your notes for the meeting |

Plugins run as your user with **no sandbox**: a plugin can read your files and use your network. The scopes limit
what Tácito hands over, not what the code can do once it runs. Tácito cannot see where a plugin sends data. Only
install plugins you trust and have read; approval covers every file in the plugin folder, so a changed script stops
the plugin until you approve it again, but not programs outside the folder it launches (a link that leaves the folder
is refused). The sensitive
settings of a plugin (API keys) live in the Keychain (the system keyring on Linux, the Credential Manager on
Windows). On macOS Tácito passes them to the `security` tool on its standard input,
never on the command line, so other processes cannot read them in the process list. It writes them as one
interactive `security -i` command, so long tokens are kept whole (the password prompt of `security` would cut them at
128 characters), reads the value back and reports an error if the Keychain kept anything else; a value longer than
about 4000 bytes is refused. The Keychain does not protect them
from a plugin, though: Tácito stores them with the `security` tool, so any program running as your user, a plugin
included, can ask `security` for them, and for any other Keychain item that tool may read, without a prompt. Full
model: [plugins.md](plugins.md).

The bundled `linear` plugin sends, per task you send, the title, team, due date and a description with the meeting
title and date to Linear's hosted MCP server (`mcp.linear.app`).

The bundled `sharepoint` plugin writes, for each meeting you send (from the "Recording finished" notification or the
Share section of the meeting; nothing is sent on its own), the full transcript with the title, start time, app and
participants into the folder you configure. It makes no network call itself; when that folder is a SharePoint library
synced by OneDrive, OneDrive uploads the file to SharePoint, where everyone with access to the library can read it.

## Phone app

The [phone app](mobile.md) keeps recordings, transcripts and notes in its own storage on the phone and transcribes
there. It has no telemetry and no server of its own. It uses the network for two things:

- It downloads the transcriber from Hugging Face once, when you ask for it.
- If your organisation registered the app and you sign in, it sends the transcript of a meeting, with your name, its
  title, start time and app, to the SharePoint folder of the project you chose, only when you press Send. Your notes
  and the audio are never sent there. The sign-in is kept in the phone's secure storage.

Sharing a meeting with your computer goes through the share sheet of the phone: the app or service you pick there
receives the file, with the transcript, your notes and, unless you turn it off, the audio.

On an iPhone with Apple Intelligence, the language model of the system writes the summary on the phone. Tácito uses
only that model, never a server.

- The locked screen and the Dynamic Island show that a recording runs and for how long, never its title.
- An audio file opened from another app is copied into Tácito; the original stays where it was.
- A deleted meeting waits 30 days in Settings, Recently deleted, and then its files are removed. "Delete now" removes
  them at once.
- The backup of the phone leaves the meetings out unless you include them in Settings, iCloud backup.

Tácito is an open source project by David Andreu Roqueta. For any question about your data,
[open an issue](https://github.com/davidandreuroqueta/tacito/issues).

## MCP server

`python -m tacito mcp` is a read-only server that talks JSON-RPC over stdin and stdout; it opens no port. It can
search your meetings and return transcripts, open tasks and a person's history to whatever client started it. If that
client is a chat assistant, what the tool returns goes to that assistant's model: that is your choice of client, not
something Tácito does.

The server keeps an activity log in `~/Library/Application Support/Tacito/mcp-activity.json` so the app can show
which AI tools have connected and when: for each client, the name and version it announces, the first and last time
it connected, how many sessions and tool calls it made, and how many times it called each tool by name. It never
stores what was asked (no queries, names or folders) nor what was returned. The `connections` command reads the
config files of other AI tools (Claude Code, Claude Desktop, Codex, Cursor, VS Code, Gemini CLI, opencode) only to
look for the `tacito` entry; it does not change them and does not copy or print their contents.

## Downloads

Tácito itself contacts no server except the ones above. Setting things up does download:

- `mlx_whisper`, `parakeet` and the voices model run through `uv run --with <package>`: `uv` downloads the package
  from PyPI the first time (and again when `voices.package` changes).
- `mlx_whisper` and `parakeet` fetch their model from Hugging Face the first time they run. The voices model does
  not: it must already be in your cache.
- `whisper_cpp` needs a whisper.cpp binary and model files that you install yourself.
- On Linux and Windows, **Set it up** runs `uv sync`, which downloads the Python packages of the pipeline from PyPI (and
  Python itself if the computer has none). On Windows 10 the installer downloads WebView2 from Microsoft if it is missing.

## Secrets

A key you save for an OpenAI-compatible server is used only with that server: changing the address never sends it to the
new one. API keys are read from environment variables or the secret store of the system, never from `config.json`; settings hold only the
name of a secret. Logs (`pipeline.log` in each meeting folder) contain no secrets and no prompts or transcript text, but they can mention meeting titles and speaker names.
Details in [configuration.md](configuration.md).

## Usage log and chat sessions

- `~/Library/Application Support/Tacito/usage.jsonl` records each model call: time, role, provider, model, duration,
  character and token counts, and cost. It holds no prompt, no answer and no meeting text.
- A chat of Ask Tácito keeps a session file in `~/Library/Caches/Tacito/chats/` (only your user can read it). With
  the `anthropic` and `openai-compatible` providers it holds the chat's messages, meeting text included; with
  `claude-code` it holds only counters and the Claude Code session id, and Claude Code itself keeps the chat in its
  own history (under `~/.claude/projects/`, in the entry of `~/Library/Caches/Tacito/claude-workdir`). The app ends
  a chat with `ask --end-session`, which deletes the session file, when you start a new one. A chat left open when you
  quit stays until the first question you ask after it has been idle for 24 hours. Claude Code's copy stays until you
  delete it there.
  One-off calls (summary, email, live answers, brief) keep no Claude Code history.

## Other accounts on the same computer

Only your user can read the files and folders Tácito creates. If an earlier version left its settings folder or the index
of your meetings readable by others, it closes them the next time it runs. It does not change folders you made yourself,
nor files that were already in your meetings. To close those too:
`chmod -R go-rwx <your meetings folder>`.

Other users of the computer can also list the running programs with their arguments. The questions you type in the app,
what Tácito tells Claude Code and the notes it creates in Apple Notes travel through standard input or a private
temporary file, so they do not show there. The folder and the title of a meeting, a search and the names you give to
voices still do, for the moment the command runs.

## Everything that stays local

Your recordings, transcripts, notes, summaries, the search index, the voice library, your configuration and the
approval state of your plugins, the usage log, the MCP activity log and the chat sessions all live in your own folders (`meetings_dir`,
`~/.config/tacito`, `~/Library/Application Support/Tacito`, `~/Library/Caches/Tacito`). Delete a meeting by deleting its folder and running `python -m tacito
index`.
