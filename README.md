# Tácito

An app for macOS, Linux, Windows and your phone that records your meetings, transcribes them on your computer and turns them into notes, tasks and follow-ups.

[Español](README.es.md)

[![CI](https://github.com/davidandreuroqueta/tacito/actions/workflows/ci.yml/badge.svg)](https://github.com/davidandreuroqueta/tacito/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/davidandreuroqueta/tacito)](https://github.com/davidandreuroqueta/tacito/releases)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![macOS 14.4+](https://img.shields.io/badge/macOS-14.4%2B-lightgrey)
![Linux](https://img.shields.io/badge/Linux-PipeWire-lightgrey)
![Windows 10 and 11](https://img.shields.io/badge/Windows-10%20%7C%2011-lightgrey)

<img src="docs/images/tour.gif" alt="Tour of Tácito: live panel, Home, Ask Tácito, transcript, AI settings, plugins and Connect your AI" width="800">

See [what is new](https://github.com/davidandreuroqueta/tacito/releases/latest) in the latest release.

Tácito notices when a meeting starts, asks before it records, and keeps everything in plain files in a folder you
own. Transcription runs on your computer. The only thing that has to leave it is the text you send to a language model for
summaries, and you choose which model (or run one locally).

## Features

- Detects meetings in Teams, Meet, Zoom and Slack and asks before recording; it never records unless you say so.
- Records two tracks, your microphone and the meeting app's audio, without changing your audio devices.
- Transcribes locally with whisper.cpp (or MLX Whisper, Parakeet) and tells the speakers apart with pyannote.
- Lets you type timestamped notes and paste screenshots while the meeting runs.
- Shows a live panel with decisions, tasks and questions, and answers "where are we?" from the transcript so far.
- Writes a summary, tasks and a follow-up email draft after the meeting, from your notes and the transcript.
- Opens in a full-screen workspace: Home with your upcoming and latest meetings, every meeting with My notes, Overview and Transcript tabs (speaker labels, and a player that marks the turn you are hearing), and ⌘K search.
- Answers questions about your meetings in the Ask Tácito panel ("What did we agree in my last 1:1?", "Which tasks are still open?"), about one meeting or all of them, citing the meetings it used.
- Keeps a Dictionary of names, products and acronyms that the transcription must spell correctly.
- Lets you choose where the AI runs from Settings: your Claude subscription through Claude Code, the Anthropic, OpenAI or OpenRouter APIs, or a local model with Ollama or LM Studio, with a model per job, a connection test and the usage of the last 30 days. A conversation with Ask Tácito is one session, so follow-ups only send what is new.
- Has a plugin gallery: the plugins bundled with Tácito install in one click and show what they can see and when they act, next to your own.
- Copies a short recording notice to paste in the meeting chat.
- Searches every meeting and person with a local index (SQLite).
- Extends with plugins that speak MCP, such as the bundled Linear plugin that creates issues from tasks.
- Serves your meetings to other tools as a read-only MCP server (`python -m tacito mcp`).

<img src="docs/images/main-window.png" alt="Tácito window: sidebar, a meeting with its overview, and the Ask Tácito assistant" width="720">

<img src="docs/images/notes-panel.png" alt="Notes panel with timestamps in the margin while recording" width="300">
<img src="docs/images/live-panel.png" alt="Live panel with decisions, tasks, questions and quick prompts" width="300">
<img src="docs/images/after-summary.png" alt="After-meeting summary built from the notes and the transcript" width="300">
<img src="docs/images/settings-ai.png" alt="AI settings: where the model runs, connection, models and usage" width="460">
<img src="docs/images/plugins.png" alt="Plugin gallery with bundled and custom plugins" width="460">

## Linux and Windows

The same app, with the same panels and the same files, lives in the tray of Linux and Windows. It has its own
installers: a `.deb` and an AppImage for Linux, and a `.exe` for Windows, in the
[latest release](https://github.com/davidandreuroqueta/tacito/releases/latest).

- [Install it on Linux](docs/install-linux.md)
- [Install it on Windows](docs/install-windows.md)
- [How it is made, what it costs and what differs from the Mac](docs/desktop.md)

It waits in the tray with less than 20 MB of memory and no CPU. The rest of this page is about the Mac app; features,
privacy, configuration and plugins are the same in the three systems.

<img src="docs/images/desktop/dark.webp" alt="Tácito on Linux in dark mode: Home, a meeting, the AI settings and the panels" width="720">

## On your phone

The meetings that happen around a table have their own app, for iPhone and Android. You press Record, put the phone on
the table and write notes; it transcribes on the phone, without internet or an account. Then you send the meeting to
your computer as one file, and there it becomes a meeting like any other, with its voices and its summary.

- [How it works, how to install it and what it does not do](docs/mobile.md)

<img src="docs/images/mobile-en.webp" alt="Tácito on an iPhone: recording with notes, the summary, the transcript with its player and the list of meetings" width="720">

## Privacy

Recording, transcription, voices, notes and search happen on your Mac, and nothing is sent anywhere by Tácito itself:
there is no telemetry, no analytics and no update check. What can leave your Mac depends on the options you choose:

| Piece | What leaves the Mac |
|---|---|
| Recording, notes, screenshots, search | Nothing |
| Transcription with `whisper_cpp`, `mlx_whisper` or `parakeet` | Nothing (first runs download models and packages) |
| Transcription with `elevenlabs` | The audio, only if you set that engine on purpose |
| Summary, live answers, Ask Tácito, email draft | Text only, to the model provider you pick (Claude Code, Anthropic API or an OpenAI-compatible server; with Ollama on your Mac nothing leaves) |
| Plugins | The data of the scopes you approved; plugins run as your user with no sandbox |

Tell the people in your meetings that you are recording. The full, row-by-row account is in
[docs/privacy.md](docs/privacy.md).

## Requirements on a Mac

- macOS 14.4 or later. Apple Silicon is the reference platform; Intel is untested.
- Xcode 27.2 or later (Swift 6.4), the full app from the App Store, selected with `sudo xcode-select -s
  /Applications/Xcode.app`. It is the version CI uses, and it may need a newer macOS than the app does. The Command
  Line Tools alone are not enough: they build the binary, but they cannot compile the interface texts or run the
  tests, and `scripts/build-app.sh` refuses to install such a build.
- Homebrew packages: `brew install whisper-cpp ffmpeg uv`.
- A whisper model for whisper.cpp (about 1.6 GB). The default configuration looks for it here:

  ```
  mkdir -p ~/.local/share/whisper-models
  curl -fL -o ~/.local/share/whisper-models/ggml-large-v3-turbo.bin \
    https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin
  echo "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69  $HOME/.local/share/whisper-models/ggml-large-v3-turbo.bin" | shasum -a 256 -c
  ```

- A model provider for summaries: Claude Code (the default, using your own login), the Anthropic API, or any
  OpenAI-compatible server, Ollama included. See [docs/model-providers.md](docs/model-providers.md).
- Optional, to tell speakers apart: pyannote. Accept the licence of
  [pyannote/speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1) on
  Hugging Face, create an access token, and download the model once:

  ```
  HF_TOKEN=<your token> uvx --from huggingface_hub hf download pyannote/speaker-diarization-community-1
  ```

  After that it runs offline. Without the model, voices are simply not separated.

## Install from source on a Mac

There is no prebuilt binary for macOS: you build the app yourself, which takes a few minutes.

### With an AI agent

Paste this into Claude Code, Codex or any coding agent, and it installs Tácito step by step, stopping for the
passwords and permissions only you can give:

```
Read https://raw.githubusercontent.com/davidandreuroqueta/tacito/main/docs/install.md and follow it to install Tácito on this Mac.
```

The steps it follows are in [docs/install.md](docs/install.md). To do it by hand:

### By hand

1. Clone the repository:

   ```
   git clone https://github.com/davidandreuroqueta/tacito.git
   ```

2. Enter the folder:

   ```
   cd tacito
   ```

3. Build and install:

   ```
   scripts/build-app.sh
   ```

   The script creates a self-signed local certificate called "Tacito Local" (macOS asks for your login password once),
   builds in release mode, signs the app with that certificate, installs it in `~/Applications/Tacito.app`, prepares
   the Python environment in `pipeline/.venv` with `uv`, and writes `~/.config/tacito/config.json` if you have none.
   The stable signature is what lets macOS keep the permissions you grant. If less than 25% of memory is free, the
   script stops with a message (run it again later); if another build holds the slot, it waits for it.

4. Open the app: `open ~/Applications/Tacito.app`. It lives in the menu bar; use its menu to open it at login.

5. Grant the permissions when macOS asks: microphone, system audio (the meeting app's sound) and calendar. Screen
   recording is only needed if you choose to record with the screen.

6. Check the setup:

   ```
   pipeline/.venv/bin/python -I -m tacito doctor
   ```

   It checks the tools, the whisper model, the model provider and the voices model, and transcribes nothing. Fix any
   line marked with a cross.

To update, run `git pull` and launch `scripts/build-app.sh` again. Do not move or delete the cloned folder: the app
runs the pipeline from there.

### First run

Join a call in Teams, Meet, Zoom or Slack. After a few seconds with your microphone open, Tácito asks whether to
record. Press Record, take notes if you like, and when the call ends the pipeline transcribes it and writes the
summary into the meeting folder (`~/Documents/Tacito` by default).

## Configuration

Settings live in `~/.config/tacito/config.json`; every key is optional and has a default. Language, engines, voices,
model roles, live panel and email style are covered in [docs/configuration.md](docs/configuration.md). A
starting point is [config.example.json](config.example.json).

## Plugins

Plugins add actions (send tasks to Linear, send a meeting's transcript to a shared SharePoint library, save the
daily brief to a file) and live cards through MCP servers or commands. Nothing runs until you review and approve it. The format, scopes and security model are in
[docs/plugins.md](docs/plugins.md); the bundled ones are in [plugins/](plugins/README.md).

## Use your meetings from your AI

Tácito is also a read-only MCP server, so Claude, Codex, Cursor, VS Code or any app that speaks MCP can search your
meetings, read transcripts, list open tasks and look up a person. In the app, open **Connect your AI** in the sidebar,
pick your AI and copy the command or settings block, already filled in with the path of your install. The same page
shows which tools are set up and when each one last used your meetings. For Claude Code, from the cloned folder:

```
claude mcp add --scope user tacito -- "$PWD/pipeline/.venv/bin/python" -I -m tacito mcp
```

<img src="docs/images/connect-ai.png" alt="Connect your AI page with the status of each tool" width="720">

The server runs on your Mac and only reads; what your AI reads goes to that AI's provider, as in any chat.

## Architecture

A menu-bar app in Swift (on Linux and Windows, a tray app in Rust) detects and records; a Python pipeline (`python -m tacito`) transcribes, summarizes, indexes and
serves search. They talk through the meeting folder and one-line JSON, with no server and no open port. See
[docs/architecture.md](docs/architecture.md) and [docs/data-format.md](docs/data-format.md).

## Contributing

Read [CONTRIBUTING.md](CONTRIBUTING.md) before opening a pull
request, follow the [Code of Conduct](CODE_OF_CONDUCT.md), and
report security problems as described in [SECURITY.md](SECURITY.md).

## License

MIT. See [LICENSE](LICENSE). The logos of the AI apps in Settings are trademarks of their owners and are not
covered by it: see [TRADEMARKS.md](TRADEMARKS.md).
