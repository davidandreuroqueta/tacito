# Architecture

Tácito has two halves that talk through plain files and one-line JSON:

- The **app** lives in the menu bar or the tray. It detects meetings, asks before recording, records the audio and
  shows the panels. There are two: one in Swift for macOS 14.4+, and one in Rust and Tauri for Linux and Windows.
- The **pipeline** (Python, `python -m tacito`) transcribes, separates voices, summarizes, indexes, runs plugins and
  serves search over MCP. The app launches it as a child process.

The meeting folder is the contract between them. Nothing runs a server, and nothing listens on a network port.

This page describes the Mac app and the pipeline. The Linux and Windows app follows the same design, writes the same
files and has its own page: [desktop.md](desktop.md).

```mermaid
flowchart LR
  subgraph App["Tacito.app (Swift)"]
    Detect["Detection<br/>(mic + calendar + windows)"]
    Rec["Recorder<br/>(mic track + meeting-audio track)"]
    UI["Panels, notes, search, voices"]
  end
  subgraph Folder["Meeting folder on disk"]
    Files["meta.json, me.m4a, others.m4a,<br/>notes.md, transcript.json, summary.json, ..."]
  end
  subgraph Pipe["python -m tacito"]
    Process["process: transcribe, voices,<br/>summary, index"]
    Live["live, after, email, brief"]
    Host["plugin host"]
    MCP["mcp (stdio server)"]
  end
  Detect --> Rec --> Files
  UI -- "launches, reads one JSON line on stdout" --> Pipe
  Pipe <--> Files
  Process --> Index[("index.sqlite")]
  Live --> Model["model provider"]
  Process --> Model
  Process --> Host
  Host --> Plugins["plugins (MCP servers or commands)"]
  MCP --> Index
  Client["MCP client (for example Claude Code)"] --> MCP
```

## From a meeting to an archive

1. Every 2 seconds the app asks Core Audio which meeting app has the microphone open, and EventKit which event is in
   progress. A small state machine (`Detection.swift`) goes from free to candidate (5 s) to asking to recording to
   done (20 s without the microphone).
2. It asks "Record this meeting?" in its own floating panel (and optionally a notification). It never records unless
   you press Record. The panel names the calendar event it picked (the one in progress, with a video link, closest to
   now) and, when another event overlaps or you are on a call the calendar does not know, lets you pick another event
   or "Another call (no calendar event)". While recording, "Change the event" in the menu bar does the same: the app
   rewrites `title`, `participants` and `event` in `meta.json`, empties `brief.json` and asks for the brief of the new
   event.
3. The recorder writes two tracks that share one start instant: your microphone and the meeting app's audio.
4. When the meeting ends the app writes `meta.json` and runs `python -m tacito process <folder>`.
5. The pipeline transcribes each track, removes the echo of speakers from your track, splits the other track into
   voices, writes `transcript.json` and `transcript.md`, compresses the audio, asks the model for `summary.md` and
   `summary.json`, indexes everything and finally dispatches `meeting.processed` to the plugins you approved.

## Module map

### App: `Sources/`

| Where | What |
|---|---|
| `Sources/TacitoCore/` | Pure logic with unit tests (`swift test`): `DetectionMachine` (the state machine), `Config`, `ConfigLoading` and `ConfigKeyReader` (the keys the app reads, decoded one by one), `TrackAlignment`, `MeetingFiles` and `MeetingMeta` (what is on disk), `LegacyKeys` (readers of the old format), `Live`, `LivePanel`, `Before`, `After`, `Plugins`, `Voices` (what the panels show), `Agenda` (today's agenda file), `PipelineCommand` (arguments, budgets and the one-line JSON answer), `RecordingFlow` (the start, stop and quit rules of a recording), `EventChoice` (the events offered for a recording and how changing it rewrites `meta.json`), `BriefRuns` (which brief of a meeting is current once its event changes), `RecordingSummary`, `CaptureRecovery`, `RestartThrottle` and `LooseNote` (rules the app follows while recording), `PhoneMeeting` and `PhoneImportReport` (what `import` answered for each `.tacito` file and what the window says about it), `ReadingSession` and `PlaybackSpeed` (listening while reading: the turn being played, when the transcript moves and at what speed), `Phrase` and `L10n` (each message as localized text plus its English source) |
| `Sources/TacitoSystem/` | Files and processes, no UI or capture, with tests: `ProcessRunner` and `RunningProcess` (the only way the app launches a process), `PipelineInvocation` (`python -I -m tacito` requests and their failures), `ProcessingQueue` (one `process` at a time), `PhoneImportQueue` (one `import` at a time, once the app has started), `ConfigStore` (the last valid config), `Archive` (meeting folders and `meta.json`), `NotesStore` (notes on disk), `EmailDraftStore` (the follow-up email, saved while it is edited), `TrackWriter` (a track kept in its place, also when the disk fills up), `BackgroundSlot` (the cancellable background live job), `Deadline` (work raced against a time limit), `Log` and `LogFile` |
| `Sources/Tacito/` | The app. `main` and `AppDelegate` (composition and app life cycle) with `AppContext` (the shared objects and status); detection: `MeetingObserver`, `DetectionLoop`, `MeetingCalendar`; recording: `RecordingCoordinator`, `RecordingCleanup`, `BriefLauncher`, `Recorder`, `MicrophoneCapture` (`MicrophoneSession`, `MicrophoneReceiver`), `SystemAudioCapture` (`TapAggregate`), `SCKCapture`, `ScreenCapture`, `WAVTrack` (`MonoConverter`, `RateCorrection`); after recording: `ProcessingFeedback`, `NotesCoordinator`, `BackgroundLive`, `AgendaWriter`, `PluginsCoordinator`; the pipeline from the UI: `PipelineCommands`, `LiveProcess`; the menu bar: `StatusItemPainter`, `StatusMenuBuilder`, `ApplicationMenu`, `AppDelegate+Actions`; prompts: `Prompts`, `PromptPanel`, `Preferences`; windows and panels: `MainWindow` (the full-screen workspace: `MainModel`, `MainView`, `Sidebar`, `TopBar`, `HomeView`, `MeetingsPage`, `MeetingDetailView` with its tabs, `MeetingPlayer` with `PlayerBar` and `TranscriptRow`, `ImportBanner` and `MeetingDrop` for the meetings of the phone, `AssistantPanel`, `DictionaryView`, `Workspace` that loads a meeting and runs `ask` and `glossary`, `SettingsForm`, `MainModelUpdater`, `MainWindowBinding`, `PermissionsModel`, `PermissionRows`), `NotesPanel` (`Notebook` and its `NotebookLayout`), `NotesEditor`, `PanelModel`, `PanelController`, `LivePanelView`, `AfterPanel`, `BeforePanel`, `VoicesWindow`, `PeopleWindow`, `PluginSettings`, `Search` |
| `Sources/ObjCExceptionCatcher/` | A small Objective-C bridge that turns an `NSException` raised by `AVCaptureSession` (a device that disappears mid-change) into an `NSError`, because Swift cannot catch them |

### Pipeline: `pipeline/tacito/`

| Module | What |
|---|---|
| `cli`, `__main__` | The commands (`cli.COMMANDS`); see [data-format.md](data-format.md) |
| `config`, `secrets`, `strings`, `locales/` | Defaults and loading; environment then Keychain; the pipeline's own texts (`en`, `es`) |
| `process`, `progress`, `transcribe`, `audio`, `video` | Orchestration, what is left of a meeting that failed or was cut short, the transcription engines and cleaning, audio conversion, frames from the screen video |
| `voices` | Speaker separation with pyannote and the voice library |
| `summary`, `after`, `email_draft`, `templates/` | The model-written outputs and the four summary templates |
| `live`, `live_panel` | Live transcription, answers and the passive panel during a recording |
| `brief`, `mcp_server`, `index` | The brief before a meeting and the daily brief; the read-only MCP server; the SQLite index |
| `llm` | The three model providers behind one call (see [model-providers.md](model-providers.md)) |
| `plugins/` | Manifest loading and approval, the host, the command and MCP runner, state, live cards |
| `heavy` | The semaphore for heavy work |
| `storage`, `legacy`, `legacy_keys.json`, `migrate` | Reading and writing meeting files; the old format; `migrate` |
| `uvscript`, `termination` | Runs a small script in an isolated `uv` environment with one extra package; SIGTERM ends a command through its own cleanup, so no model outlives it |
| `doctor` | The `doctor` command |

## Why it is built this way

### Audio

- **The meeting's audio comes from a Core Audio process tap** (`AudioHardwareCreateProcessTap` with a
  `CATapDescription`) on the processes of the meeting app. It copies the app's audio before it reaches the output, so
  it works the same with speakers, wired headphones or AirPods, and Tácito never changes the system output device.
  The aggregate device the tap needs is private: it does not appear in Sound settings and no other app can use it.
  ScreenCaptureKit is the fallback if the tap fails.
- **Two tracks give you "who is speaking" for free.** Your microphone is you, the tap is everyone else. With speakers
  the microphone also picks up the others, so the pipeline removes the duplicated phrases by comparing text and energy.
- **The two tracks stay aligned by host time.** Both start at one shared instant and each block of audio is placed
  where its timestamp says. After a gap the aligner inserts silence, so the tracks stay in sync sample by sample and
  can be cross-checked.
- **Re-attaching.** If the meeting's microphone changes, a default device changes, a device disappears, or audio stops
  for a few seconds, that part is rebuilt and the gap is filled with silence. Bursts of "configuration changed"
  events are debounced.
- **The declared sample rate is not trusted.** The tap track measures the real rate (samples against host time) and
  relabels blocks if they do not match.
- **The microphone is the one the meeting uses**, so a Bluetooth headset is not forced into hands-free mode if the
  meeting uses the Mac's microphone.

### Pipeline

- **Why Python.** The tools for transcription, speaker separation and MCP are driven from Python (whisper.cpp, MLX
  models, pyannote, the MCP SDK). Running them in a separate process keeps heavy, crash-prone work out of the app and
  lets each be swapped by changing a setting.
- **Why Swift never runs plugins.** The app only launches `python -m tacito` and reads files and one-line JSON. Plugins
  (commands and MCP servers that can talk to anything) run in the pipeline's host, which owns approval, time limits,
  secrets and sanitising of what comes back. The app shows cards and results that the host stored in the meeting
  folder. See [plugins.md](plugins.md).
- **The command line is the interface.** Every command prints one JSON line on stdout and logs to stderr, so the app,
  the scripts and the plugins use the same entry points. See [data-format.md](data-format.md).
- **Heavy work shares a semaphore.** Transcription, voices, live transcription and frame extraction wait for free
  memory and one of a few slots (`heavy.*` in [configuration.md](configuration.md)), so one Mac running several jobs
  does not run out of memory.
- **Tolerant readers, strict writers.** Writers always use the current file names and keys; readers also understand the
  old Spanish names and keys, and unknown keys are kept when a file is rewritten. A contract change means changing the
  writer, the reader, the shared sample in `Tests/ContractSamples/` and [data-format.md](data-format.md) together.
- **Local first.** Audio, video and screenshots never go to a model. What leaves the Mac, per engine, provider and
  plugin, is listed in [privacy.md](privacy.md).

### App

- **The microphone opens through `AVCaptureSession`, not `AVAudioEngine`.** On macOS the engine builds an I/O unit
  tied to the default output too: with Bluetooth earbuds as output, every start flipped them between A2DP and
  hands-free (audio dropouts for the user) and could hang in `prepare()`. The capture session opens only the input.
- **Which microphone.** The one the meeting app uses; never an aggregate device (the meeting app's voice processing
  creates a private one that drags in the earbuds' output); if unknown, the default input, but a Bluetooth default the
  meeting may not use is replaced by the built-in microphone, because opening it switches the earbuds to hands-free.
- **Re-attaching never chains.** The microphone, the tap and ScreenCaptureKit share one set of rules
  (`CaptureRecovery`). Every trigger (device change, session error, a few seconds without audio) keeps a single pending
  retry, retries back off up to 30 s, and the user is told if there is still no audio after 15 s.
- **A capture is back when audio arrives, not when it starts.** A microphone can open without error and deliver
  nothing. That counts as a failed attempt, so the third one uses the built-in microphone, and the panel says that a
  track is recording again only once there is audio.
- **A clock that changes sample rate is re-measured, not rebuilt.** Rebuilding the tap aggregate on every rate change
  made some earbuds loop between profiles; the tap compensates drift and the track measures the real rate instead.
- **Captures start and stop on their own queues** (`async`), never with `queue.sync` from the main thread: starting a
  capture session while a headset switches profile can take seconds.
- **The screen video** records the display where the meeting window is, excluding Tácito's own windows (recording only
  the meeting window goes black when the meeting app switches windows to share). It is a fragmented MP4, so a crash
  or a full disk still leaves a playable file, and it lasts until the moment recording stops even if the screen did not change.
- **The prompt is Tácito's own floating panel, always**, plus a system notification when allowed: focus modes and
  screen sharing silence notifications. The panel does not take focus and is hidden from screen sharing.
- **Quitting closes the recording, within 15 seconds.** `applicationShouldTerminate` cancels the background live
  transcription and answers `terminateLater` while a recording is starting, stopping or running. It waits for it, closes
  the WAV files, the video and `meta.json`, flushes the log and quits. If closing takes longer than `Deadline.quit`
  (15 s) the app quits anyway and the pipeline closes the recording. The meeting is transcribed on the next launch
  (`pending`). Closing the app in the middle of a transcription or a summary ends the model too, and the next launch
  goes on from there.
- **Every process has a time limit.** `ProcessRunner` sends SIGTERM when the limit or a cancellation arrives and
  SIGKILL after a grace period, because Python's SIGTERM handler does not run while native code (whisper, MLX) holds
  the interpreter. Output is read through pipes with a size cap and a bounded drain, so a child that leaves a
  grandchild holding stdout open cannot block the app. Input (a plugin secret, for example) travels through a pipe,
  never a temporary file and never the arguments. Each pipeline command has its budget in `PipelineBudget`; a failure
  is shown to the user instead of becoming an empty list.
- **The player plays the tracks together.** A meeting has your track and the others' in two files that share one start
  instant, so `AudioClipPlayer` opens both and starts them at the same device time: a conversation is heard whole, with
  nothing written to disk. One sound plays at a time in the app, and starting a recording stops it.
- **The transcript follows the audio until the person scrolls away.** Only a scroll made by hand stops it
  (`NSScrollView.didLiveScrollNotification`), and seeing the turn again, or the button, resumes it. Pausing or changing
  the speed does not move the page.
- **A click on selectable text goes to AppKit, not to SwiftUI.** `textSelection` puts an `NSTextView` over the text that
  keeps the click and the space bar. `SelectableTextClick` and `SelectableTextSpace` watch the events of the window, so
  a click plays the turn, a drag still selects and the space bar still plays and pauses.
- **A file from the phone has one way in.** Double click, AirDrop, drop and menu all end in `PhoneImportQueue`, which
  runs the `import` command and its checks; the app never opens the file.
- **`process` runs one meeting at a time** and appends to the meeting's `pipeline.log`, so the log of a failed attempt
  survives the retry.
- **A broken `config.json` does not reset the app.** Each key is decoded on its own: a wrong value keeps its last valid
  value, a missing key takes its default on the next reload, a file that is not JSON keeps the whole last valid config,
  and the problem is logged once and shown in Settings. A missing file means the defaults.
- **Notes are saved one second after typing stops**, an unreadable `notes.md` is never overwritten, and a loose note
  started just before a recording moves into it.
- **The ⌥⌘N shortcut uses `RegisterEventHotKey`**, which works with any app in front and needs no Accessibility
  permission.
- **The log** (`~/Library/Logs/Tacito/tacito.log`) rotates at 5 MB keeping one previous file. It names a meeting only by its
  folder and does not record notice texts, questions or note contents. Its lines are fixed English text whatever the
  interface language: messages are `Phrase` values whose English side goes to the log, and system errors are logged
  as domain, code and path. Only the app opens the log; tests and the capture mode never write to it.
- **Concurrency is checked by the compiler.** Every target builds with strict concurrency checking and no warnings;
  each Swift source file stays within 200 lines (a test enforces it, with the `LegacyKeys` data table exempt by name).

