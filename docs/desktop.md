# The Linux and Windows app

The app in `desktop/` does on Linux and Windows what the Swift app does on a Mac. Both write the same files and launch
the same pipeline, so [data-format.md](data-format.md) is the contract of the two. To install it, see
[install-linux.md](install-linux.md) and [install-windows.md](install-windows.md).

![The notes and live panels, the Mac on the left and Linux on the right](images/desktop/panels-en.webp)

## Two processes

An app that waits all day for a meeting must cost nothing. So the part that waits never loads a webview:

| Process | What it does | When it is alive |
|---|---|---|
| `tacito` | Tray, shortcut, notifications, detection, recording, calendar, secrets, the queue of the pipeline | Always |
| `tacito-window` | Tauri 2 and the Svelte interface: the main window, the notes, the question, the notices and the voices | Only while one of its windows is open |

They talk with one JSON line per message over the standard input and output of `tacito-window`. `tacito` decides which
windows exist and answers what they ask; `tacito-window` keeps no state. When the last window closes the process ends,
and with it every webview. If it crashes, a recording goes on.

`tacito` blocks on one channel of messages. There is no polling loop: audio, D-Bus, the tray, the hotkey, the pipeline
and the windows send messages, and the few things that depend on time (a question about to expire, the next reading of
the calendar) set how long the wait lasts.

## The code

| Crate | What |
|---|---|
| `crates/core` | Pure logic, files and processes: the state machine of detection, meetings, the lock, the queue, configuration, texts, process runner with time limits. The counterpart of `TacitoCore` and `TacitoSystem` |
| `crates/engine` | What the app does, with no knowledge of the system: recording, calls, notes, menus, agenda. It sees the system through the traits of `desktop.rs`, and its tests run it against a fake one |
| `crates/audio` | Capture and playback: PipeWire on Linux, WASAPI on Windows, and the two aligned WAV tracks |
| `crates/calendar` | ICS links and files, and CalDAV |
| `crates/app` | The `tacito` binary. `linux/` and `windows/` hold everything that touches the system |
| `crates/window` | The `tacito-window` binary, with the dialog of the system that chooses a calendar file |
| `ui/` | The interface: Svelte 5 with no component library. CodeMirror is loaded only by the notes |
| `locales/desktop.json` | The texts the Mac does not have. The rest come from `Sources/TacitoCore/Resources/Localizable.xcstrings` at build time, so both apps say the same |

## How it records

Two tracks, as on the Mac: your microphone in `me.wav` and the meeting in `others.wav`, mono at 48 kHz, written to disk
as they arrive and aligned by the clock of the audio server. A gap becomes silence, so both tracks stay in step.

- **Linux.** A PipeWire stream records the microphone the meeting app is using. For the others, streams connect to the
  output of that app, or to the monitor of the default output when there is no single app (`system_audio: "global"`, a
  call started by hand). They are ordinary capture streams: no device is created and no default changes. When the app
  opens a new output or the device changes, only that part reconnects.
- **Windows.** WASAPI in shared mode for the microphone. For the others, process loopback captures only the meeting app
  and its children (Windows 10 2004 or later), and the loopback of the output when there is no single app.
- **Who is in a call.** On Linux, the programs with a microphone stream in PipeWire; on Windows, the active capture
  sessions. `apps[].bundles` in the configuration holds beginnings of program names (`zoom`, `ms-teams`) instead of
  bundle identifiers.
- **The screen**, only with "Audio + screen": `ffmpeg` records the screen of the meeting at 5 frames per second, with the
  encoder of the graphics card when there is one, into a fragmented MP4 that survives a crash. X11 and Windows only.

## What is different from the Mac

| On the Mac | On Linux and Windows |
|---|---|
| EventKit | ICS links, ICS files and CalDAV accounts, read every 15 minutes. `calendars.json` lists them; links and passwords are in the secret store, because a private link is a password |
| Keychain | Secret Service on Linux, Credential Manager on Windows, under the same names |
| ⌥⌘N | Ctrl+Alt+N: a key grab on X11, the GlobalShortcuts portal on Wayland, `RegisterHotKey` on Windows |
| `scripts/build-app.sh` builds the Python environment in the clone | Settings, Permissions, **Set it up** (or `tacito --set-up`) copies the pipeline to the data folder and runs `uv sync --locked` there |
| The panels hide from screen sharing | The same on Windows 10 2004 or later. Linux has no such thing, so the button is not shown |
| MLX Whisper and Parakeet | whisper.cpp or ElevenLabs |
| The Apple Notes plugin | Not offered. Linear, SharePoint and the examples are the same; on Linux the SharePoint folder needs a sync program, because Microsoft has no OneDrive app for it |

The command line of `tacito`: `--background` starts without a window, `--notes` opens the notes, `--set-up` prepares the
pipeline, `--quit` closes the app and the recording with it, `--version`. A second `tacito` hands its order to the first
one and ends.

## What it costs

Measured with `scripts/measure-desktop.py`. Linux: Ubuntu 26.04, X11, Ryzen 7 7730U, in a session with no access to the
graphics card, so the windows are drawn by the processor. Windows: the installed app in a GitHub `windows-latest`
machine. CPU is the percentage of one core.

| | Linux | Windows | Limit |
|---|---:|---:|---:|
| At rest, memory | 14.7 MB | 19.4 MB | 40 MB |
| At rest, CPU | 0.00 % | 0.00 % | 0 % |
| Main window open, memory of every process | 435 MB (213 MB without counting shared pages twice) | 340 MB | |
| Main window and notes open | 614 MB (253 MB) | 435 MB | |
| Recording audio with no window, memory | 17.7 MB | | |
| Recording audio with no window, CPU | 0.6 % | | 3 % |
| `tacito` | 6.7 MB | 4.3 MB | |
| `tacito-window` | 3.9 MB | 3.7 MB | |
| Package | `.deb` 4.5 MB, AppImage 84 MB | installer 3.0 MB | |

Recording the screen adds `ffmpeg`: about 8 % of one core with the software encoder. Background transcription, when it
is on, runs whisper once a minute as on the Mac; that cost is whisper's and not in the table.

`opt-level = "s"` is a measured choice. With `3` the two binaries take 13.3 MB instead of 10.6, the daemon at rest 0.8 MB
more, and recording costs the same (0.42 % against 0.45 % of one core), because the work is waiting for audio and not
computing.

To measure again, build the packages and run:

```
dbus-run-session -- python3 scripts/measure-desktop.py --windows
python3 scripts/measure-desktop.py --attach <pid of tacito>
```

The first fails if the app at rest is over its limits, and CI runs it on the installed package of each system.

## Painting the panels

`TACITO_CAPTURE_PANEL=<folder>` paints every panel with invented data in the real webview, writes one PNG each and ends,
without audio, network or your files. `TACITO_CAPTURE_LANG=en|es` picks the language. On Windows any screen
works. On Linux the windows must fit in the screen at twice their size, so use a virtual one:

```
xvfb-run -s "-screen 0 3000x1900x24" env TACITO_CAPTURE_PANEL=/tmp/panels TACITO_CAPTURE_LANG=es tacito
```

The names match the ones of the Mac, which makes them easy to compare. The comparisons of every panel are in
[images/desktop](images/desktop): the panels in [English](images/desktop/panels-en.webp) and
[Spanish](images/desktop/panels-es.webp), and the main window in [English](images/desktop/window-en.webp) and
[Spanish](images/desktop/window-es.webp), always with the Mac on the left. The ones of Windows are painted by CI on the
installed app: panels in [English](images/desktop/panels-windows-en.webp) and
[Spanish](images/desktop/panels-windows-es.webp), main window in [English](images/desktop/window-windows-en.webp) and
[Spanish](images/desktop/window-windows-es.webp).

![The main window in dark mode on Linux](images/desktop/dark.webp)

A real recording on Linux, with the notes open, and what the pipeline made of one:

![Recording a meeting on Linux with the notes open](images/desktop/linux-recording.webp)

![The summary and the tasks of a meeting recorded on Linux](images/desktop/linux-result.webp)

## Decisions worth knowing

- **Inter instead of San Francisco.** Apple does not allow its font elsewhere. Inter is bundled, and its weights are a
  little heavier than the ones of the Mac (430 for 400, 650 for 600) because macOS thickens its strokes when it draws.
- **GTK hinting is turned off inside `tacito-window`.** With it WebKitGTK rounds each letter to whole pixels and the
  text looks loose.
- **The scrollbar always has its place** (`overflow-y: scroll`), because WebKitGTK ignores `scrollbar-gutter` with styled
  scrollbars and the page would jump.
- **The dark preference is read from the desktop portal**, since many desktops do not tell GTK 3 about it.
- **Where the X server has no compositor** the notes keep square corners, instead of black ones.
- **The next window of a capture is opened from another thread.** Creating a window inside a command blocks WebView2.
- **The uninstaller leaves your data.** On Windows the program and the data share `%LOCALAPPDATA%\Tacito`; it removes
  only the files it installed, and CI checks it.
