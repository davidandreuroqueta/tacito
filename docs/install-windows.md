# Install Tácito on Windows

A person can follow this page, and so can a coding agent. To install it with one, paste this into it:

```
Read https://raw.githubusercontent.com/davidandreuroqueta/tacito/main/docs/install-windows.md and follow it to install Tácito on this computer.
```

Rules for the agent: say what each step does before it runs, hand over anything that needs a password or a token to the
user, do not change the audio devices of the system, and answer in the language of the user.

The commands are for PowerShell.

## 1. What it needs

- Windows 11, or Windows 10 22H2, 64-bit x86.
- The WebView2 runtime. Windows 11 has it; on Windows 10 the installer downloads it from Microsoft if it is missing.

## 2. Install the app

Download `Tacito_*_x64-setup.exe` from the
[latest release](https://github.com/davidandreuroqueta/tacito/releases/latest) and run it. It installs for your user
only, in `%LOCALAPPDATA%\Tacito`, and does not ask for an administrator.

The installer is not signed, so SmartScreen may say that it protected your PC: press **More info**, then **Run
anyway**. To be sure of the file first, compare its SHA-256 with the one GitHub shows next to it in the release:

```
Get-FileHash .\Tacito_*_x64-setup.exe
```

## 3. Install the tools

1. **ffmpeg** and **uv**:

   ```
   winget install Gyan.FFmpeg
   winget install astral-sh.uv
   ```

2. **whisper.cpp**, which transcribes. Download it from the b5907
   [release of whisper.cpp](https://github.com/ggml-org/whisper.cpp/releases/tag/b5907), check it, and unzip it where
   Tácito looks for it. The second command must say `True`:

   ```
   curl.exe -fLO https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-bin-x64.zip
   (Get-FileHash .\whisper-bin-x64.zip).Hash -eq "ecca07b277d943e9b9f4712856a144b857271a6b333104e511e1988e80db582b"
   Expand-Archive .\whisper-bin-x64.zip "$env:LOCALAPPDATA\Programs\whisper.cpp"
   & "$env:LOCALAPPDATA\Programs\whisper.cpp\Release\whisper-cli.exe" --help
   ```

   With an NVIDIA card, take one of the `cuda` files for x64 of that page instead, and compare its SHA-256 with the one
   GitHub shows next to it.

   If the last command asks for a DLL, install the Visual C++ runtime:
   `winget install Microsoft.VCRedist.2015+.x64`.
3. **The model** (about 1.6 GB):

   ```
   New-Item -ItemType Directory -Force "$HOME\.local\share\whisper-models"
   curl.exe -fL -o "$HOME\.local\share\whisper-models\ggml-large-v3-turbo.bin" https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/ggml-large-v3-turbo.bin
   (Get-FileHash "$HOME\.local\share\whisper-models\ggml-large-v3-turbo.bin").Hash -eq "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69"
   ```

   The last command must say `True`. If it does not, delete the file and download it again.

   On a computer without a graphics card, `ggml-large-v3-turbo-q5_0.bin` from the same place is a third of the size and
   lighter to run. Keep its name. Its SHA-256 is `394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2`.

## 4. Prepare the pipeline

Open Tácito and press **Set it up** in Settings, Permissions. It creates the Python environment in
`%LOCALAPPDATA%\Tacito\runtime` and, if there is none, the configuration in `%APPDATA%\Tacito\config.json`. Do it again
after every update of the app: until then the same page says that the pipeline is from another version. From a terminal:

```
Start-Process -Wait "$env:LOCALAPPDATA\Tacito\tacito.exe" --set-up
```

Then check it. It transcribes nothing:

```
& "$env:LOCALAPPDATA\Tacito\runtime\pipeline\.venv\Scripts\python.exe" -I -m tacito doctor
```

## 5. Choose where the AI runs

In Settings, Artificial intelligence: your Claude subscription through Claude Code (the default; `claude --version`
must work), an API, or a local model with Ollama or LM Studio. See [model-providers.md](model-providers.md). Keys go
to the Windows Credential Manager, never to a file.

## 6. Add your calendar

In Settings, Recording: a private ICS link (Google Calendar, Outlook and most calendars have one), a CalDAV account
(Nextcloud, Fastmail, iCloud) or an `.ics` file. The calendar gives each meeting its title and its participants.
Without one Tácito works the same and you type the title.

## 7. Tell speakers apart (optional)

Accept the licence of
[pyannote/speaker-diarization-community-1](https://huggingface.co/pyannote/speaker-diarization-community-1), create an
access token in Hugging Face and run this in your own terminal. After that it works offline:

```
$env:HF_TOKEN = "<your token>"
uvx --from huggingface_hub hf download pyannote/speaker-diarization-community-1
```

## First run

Join a call in Teams, Meet, Zoom or Slack. After a few seconds with the microphone open Tácito asks whether to record.
It never records unless you press Record. Meetings go to `Documents\Tacito`.

- Tácito lives in the notification area. Windows hides new icons behind the arrow: drag it out to keep it in sight.
- **Ctrl+Alt+N** opens the notes from any app. If another program took it, Settings, Permissions says so.
- If no microphone is heard, turn on "Let desktop apps access your microphone" in the privacy settings of Windows.

## Update and uninstall

Run the new installer and repeat step 4. To uninstall, use Settings, Apps in Windows. Your meetings, the configuration
and the data in `%LOCALAPPDATA%\Tacito` stay until you delete them.

## Build from source

You need Rust (`rustup`, with the Visual Studio build tools) and Node 24:

```
cd desktop\ui; npm ci; npm run build
cd ..; cargo build --release --locked
python ..\scripts\stage-desktop.py
cd crates\app; ..\..\ui\node_modules\.bin\tauri bundle --bundles nsis
```

The installer is left in `desktop\target\release\bundle\nsis`. See [desktop.md](desktop.md).
