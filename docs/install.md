# Install Tácito with an AI agent

This page is written for a coding agent (Claude Code, Codex, Cursor and similar) that installs Tácito on the user's
Mac. A person can follow it too: it is the same procedure as "Install from source" in the [README](../README.md),
with the checks and decisions spelled out.

To start, the user pastes this into their agent:

```
Read https://raw.githubusercontent.com/davidandreuroqueta/tacito/main/docs/install.md and follow it to install Tácito on this Mac.
```

## Rules for the agent

- Work step by step and tell the user what each step does before it runs.
- Stop and hand over to the user for anything that needs their password, a token or a macOS permission: `sudo`,
  the login password the signing certificate asks for, the permission dialogs, and any API key or Hugging Face
  token. The user types those in their own terminal or dialog; never ask them to paste a secret into the chat, and
  never write one to a file.
- Install only with `scripts/build-app.sh`. A build signed any other way loses the permissions the user grants.
- Do not change the system input or output audio device.
- If a step fails, show the error, fix the cause and run the step again. Do not skip a step silently.
- Answer in the user's language.

## 1. Check the Mac

1. macOS 14.4 or later: `sw_vers -productVersion`. Apple Silicon is the reference platform; on Intel, warn that it
   is untested.
2. Full Xcode 27.2 or later, not only the Command Line Tools:
   - `xcode-select -p` must point inside an `Xcode.app`. If it points to `CommandLineTools`, and Xcode is installed,
     ask the user to run `sudo xcode-select -s /Applications/Xcode.app`. If Xcode is missing, ask them to install
     it from the App Store and open it once, then continue.
   - `xcodebuild -version` must print 27.2 or later.
3. Homebrew: `brew --version`. If it is missing, point the user to https://brew.sh and wait.
4. Packages: `brew install whisper-cpp ffmpeg uv` (Homebrew skips the ones already installed).

## 2. Download the whisper model

The default configuration looks for it here (about 1.6 GB). Skip the download if the file already exists and is
larger than 1 GB.

```
mkdir -p ~/.local/share/whisper-models
curl -fL -o ~/.local/share/whisper-models/ggml-large-v3-turbo.bin \
  https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin
echo "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69  $HOME/.local/share/whisper-models/ggml-large-v3-turbo.bin" | shasum -a 256 -c
```

The last command must say `OK`. If it does not, the file is not the one Tácito expects: delete it and download it again.

## 3. Get the code

Ask the user where to keep the repository, and suggest `~/code/tacito`. Tell them that the folder must stay where it
is: the app runs the pipeline from it, so moving or deleting it breaks the app.

- If the folder does not exist: `git clone https://github.com/davidandreuroqueta/tacito.git <folder>`.
- If it already holds a clone of Tácito, this is an update: `git -C <folder> pull`.

Run every later command from that folder.

## 4. Build and install

```
scripts/build-app.sh
```

It takes a few minutes. Warn the user before it starts that macOS will ask for their login password once, to create
the local signing certificate "Tacito Local". If the script stops because less than 25% of memory is free, wait a
minute and run it again. If it waits for another build, let it wait.

When it ends, the app is in `~/Applications/Tacito.app`, the Python environment is in `pipeline/.venv` and, if there
was none, a configuration is in `~/.config/tacito/config.json`.

## 5. Choose the model provider

Summaries, the live panel and Ask Tácito need a language model. Ask the user which one to use:

- Claude Code with their own login (the default). Check that `claude --version` works. Nothing else to set up.
- The Anthropic API, or an OpenAI-compatible server (OpenAI, OpenRouter, Ollama, LM Studio). Set `llm.provider` and
  its settings in `~/.config/tacito/config.json` as shown in [model-providers.md](model-providers.md), keeping the
  other keys of the file. A key goes in the Keychain, never in the file: ask the user to run the `security
  add-generic-password` command from the Secrets section of [configuration.md](configuration.md) themselves.

The user can also change this later in the app, under Settings.

## 6. Open the app and grant the permissions

```
open ~/Applications/Tacito.app
```

It lives in the menu bar. Ask the user to accept the macOS dialogs for the microphone, system audio (the meeting
app's sound) and the calendar. Screen recording is only needed to record the screen. Suggest opening it at login from
its menu.

## 7. Check the setup

```
pipeline/.venv/bin/python -I -m tacito doctor
```

It checks the tools, the whisper model, the model provider and the voices model, and transcribes nothing. Fix every
line marked with a cross and run it again until none is left, except the voices model if the user skips step 8.

## 8. Optional: tell speakers apart

Ask whether the user wants speaker labels. They need pyannote, which needs a free Hugging Face account:

1. The user accepts the licence of
   [pyannote/speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1) and
   creates an access token in their Hugging Face settings.
2. The user runs this in their own terminal, so the token never reaches the agent:

   ```
   HF_TOKEN=<token> uvx --from huggingface_hub hf download pyannote/speaker-diarization-community-1
   ```

3. Run the doctor of step 7 again.

After that it runs offline. Without it, everything works but voices are not separated.

## 9. Optional: use the meetings from the AI

Tácito is a read-only MCP server. For Claude Code, from the repository folder:

```
claude mcp add --scope user tacito -- "$PWD/pipeline/.venv/bin/python" -I -m tacito mcp
```

For other tools, the app shows the right command or settings block under **Connect your AI** in the sidebar.

## 10. Finish

Give the user a short summary:

- what was installed and where (the repository folder, `~/Applications/Tacito.app`, the whisper model);
- the model provider chosen, and whether speaker labels and the MCP server are set up;
- anything that failed or was skipped;
- how to update: `git pull` in the repository folder, then `scripts/build-app.sh` again (or paste the same prompt to
  the agent);
- the first run: join a call in Teams, Meet, Zoom or Slack; after a few seconds with the microphone open, Tácito asks
  whether to record. It never records unless the user presses Record. Notes and summaries go to `~/Documents/Tacito`.
