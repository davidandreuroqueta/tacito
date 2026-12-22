# Install Tácito on Linux

A person can follow this page, and so can a coding agent. To install it with one, paste this into it:

```
Read https://raw.githubusercontent.com/davidandreuroqueta/tacito/main/docs/install-linux.md and follow it to install Tácito on this computer.
```

Rules for the agent: say what each step does before it runs, hand over anything that needs a password or a token to the
user, do not change the audio devices of the system, and answer in the language of the user.

## 1. What it needs

- A desktop with **PipeWire**, the default of Ubuntu, Fedora and Debian: `pw-cli info 0` must answer.
- 64-bit x86 and glibc 2.39 or later (`ldd --version`): Ubuntu 24.04, Debian 13, Fedora 40 or later.
- A keyring (GNOME Keyring or KWallet), only to store API keys and calendar passwords.

## 2. Install the app

Download the package from the [latest release](https://github.com/davidandreuroqueta/tacito/releases/latest). The
packages are not signed, so before you install one compare its SHA-256 with the one GitHub shows next to it in the
release:

```
sha256sum tacito_*
```

**Ubuntu and Debian.** The package brings the system libraries it needs, `ffmpeg` and, where the distribution has it
(Ubuntu 26.04 and later), `whisper.cpp`:

```
sudo apt install ./tacito_*_amd64.deb
```

**Other distributions.** The AppImage carries its libraries inside, except PipeWire and glibc:

```
chmod +x tacito_*_amd64.AppImage
./tacito_*_amd64.AppImage
```

If it says that FUSE is missing, add `--appimage-extract-and-run`. Keep the file in a folder that will not move: "Open
at login" points at it. Install `ffmpeg` with the package manager of your distribution.

## 3. Install the tools

1. **uv**, which prepares the Python environment: `sudo snap install astral-uv --classic`, `pipx install uv`, or
   the installer of https://docs.astral.sh/uv.
2. **whisper.cpp**, which transcribes. Check it with `whisper-cli --help`. If it is missing:
   - with a package: `sudo apt install whisper.cpp` (Ubuntu 26.04 or later). To transcribe on the graphics card, add
     `sudo apt install libggml0-backend-vulkan`;
   - without one: download the program from the b5907
     [release of whisper.cpp](https://github.com/ggml-org/whisper.cpp/releases/tag/b5907), check it, and link it where
     Tácito looks for it:

     ```
     curl -fLO https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-bin-ubuntu-x64.tar.gz
     echo "a6199027fe5b4239c84171d2bca4c0ff44ec86a515494d5a39b237b212d429bd  whisper-bin-ubuntu-x64.tar.gz" | sha256sum -c
     mkdir -p ~/.local/opt ~/.local/bin
     tar -xzf whisper-bin-ubuntu-x64.tar.gz -C ~/.local/opt
     ln -s ~/.local/opt/whisper-bin-ubuntu-x64/whisper-cli ~/.local/bin/whisper-cli
     ```

     Go on only if the check says `OK`. Those binaries use the processor only. To use the graphics card, build
     whisper.cpp with `-DGGML_VULKAN=1`.
3. **The model** (about 1.6 GB):

   ```
   mkdir -p ~/.local/share/whisper-models
   curl -fL -o ~/.local/share/whisper-models/ggml-large-v3-turbo.bin \
     https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin
   echo "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69  $HOME/.local/share/whisper-models/ggml-large-v3-turbo.bin" | sha256sum -c
   ```

   The last command must say `OK`. If it does not, delete the file and download it again.

   On a computer without a graphics card, `ggml-large-v3-turbo-q5_0.bin` from the same place is a third of the size and
   lighter to run. Keep its name. Its SHA-256 is `394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2`.

## 4. Prepare the pipeline

Open Tácito and press **Set it up** in Settings, Permissions. From a terminal, `tacito --set-up` does the same. It
creates the Python environment in `~/.local/share/tacito/runtime` and, if there is none, the configuration in
`~/.config/tacito/config.json`. Do it again after every update of the app: until then the same page says that the
pipeline is from another version.

Then check it. It transcribes nothing:

```
~/.local/share/tacito/runtime/pipeline/.venv/bin/python -I -m tacito doctor
```

## 5. Choose where the AI runs

In Settings, Artificial intelligence: your Claude subscription through Claude Code (the default; `claude --version`
must work), an API, or a local model with Ollama or LM Studio. See [model-providers.md](model-providers.md). Keys go
to the system keyring, never to a file.

## 6. Add your calendar

In Settings, Recording: a private ICS link (Google Calendar, Outlook and most calendars have one), a CalDAV account
(Nextcloud, Fastmail, iCloud) or an `.ics` file. The calendar gives each meeting its title and its participants.
Without one Tácito works the same and you type the title.

## 7. Tell speakers apart (optional)

Accept the licence of
[pyannote/speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1), create an
access token in Hugging Face and run this in your own terminal. After that it works offline:

```
HF_TOKEN=<your token> uvx --from huggingface_hub hf download pyannote/speaker-diarization-community-1
```

## First run

Join a call in Teams, Meet, Zoom or Slack. After a few seconds with the microphone open Tácito asks whether to record.
It never records unless you press Record. Meetings go to `~/Documents/Tacito`.

## What depends on your desktop

- **GNOME hides tray icons** unless the AppIndicator extension is on (Ubuntu turns it on; elsewhere install
  `gnome-shell-extension-appindicator`). Without it, open Tácito again from the applications menu: the same process
  shows its window. Settings, Permissions says whether the icon is visible.
- **The shortcut Ctrl+Alt+N** opens the notes. On X11 it works at once. On Wayland Tácito asks the desktop for it
  through the GlobalShortcuts portal (KDE, GNOME 48 or later). Where there is no such portal, add a shortcut in the
  keyboard settings of your desktop with the command `tacito --notes`.
- **Wayland does not let an app see other windows.** A call in a browser is then recognised by the calendar and not by
  the title of its window, and the screen cannot be recorded with the meeting. The audio is recorded the same.

## Update and uninstall

Install the new package over the old one and repeat step 4. To uninstall: `sudo apt remove tacito`, or delete the
AppImage. Your meetings, `~/.config/tacito` and `~/.local/share/tacito` stay until you delete them.

## Build from source

You need Rust (`rustup`), Node 24 and the libraries of the CI job `desktop` in `.github/workflows/ci.yml`:

```
cd desktop/ui && npm ci && npm run build
cd .. && cargo build --release --locked
python3 ../scripts/stage-desktop.py
cd crates/app && ../../ui/node_modules/.bin/tauri bundle --bundles deb,appimage
```

The packages are left in `desktop/target/release/bundle`. See [desktop.md](desktop.md).
