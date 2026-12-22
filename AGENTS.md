# AGENTS.md

Tacito is a meeting recorder that lives in the menu bar of a Mac (Swift app, SwiftPM, macOS 14.4+) or in the tray of Linux and Windows (Rust and Tauri app in `desktop/`), plus a Python pipeline (`pipeline/.venv/bin/python -I -m tacito`) that transcribes, summarizes and indexes meetings locally.

## Map

- `Sources/TacitoCore/`: pure logic, unit-tested (`swift test`).
- `Sources/Tacito/`: the app (capture, panels, windows, launching the pipeline).
- `Sources/TacitoSystem/`: files and processes (process runner with timeouts, pipeline invocation, processing queue, meeting lock, config store, archive, notes store, captured streams, log), unit-tested.
- `Sources/ObjCExceptionCatcher/`: ObjC bridge that turns an `NSException` into a Swift error; the microphone capture wraps `AVCaptureSession.startRunning()` and `stopRunning()` in it, which can raise when the input device changes mid-call.
- `desktop/`: the Linux and Windows app, a Cargo workspace. `crates/core` (files, processes, queue, lock, config, texts; the counterpart of `TacitoCore` and `TacitoSystem`), `crates/engine` (recording, calls, notebook, menus and agenda behind the `Desktop` trait), `crates/calendar` (ICS and CalDAV), `crates/audio` (PipeWire and WASAPI), `crates/app` (the `tacito` daemon: tray, shortcut, notifications, secrets; never loads a webview), `crates/window` (the `tacito-window` process that Tauri runs only while a window is open), `ui/` (Svelte), `locales/desktop.json` (texts the Mac does not have; the rest are read from `Sources/TacitoCore/Resources/Localizable.xcstrings`). See `docs/desktop.md`.
- `pipeline/tacito/`: the Python package, small modules grouped by prefix: `cli*` (entry point and subcommands), `process`, `after*`, `summary`, `transcript_*` (processing a meeting), `transcribe`, `audio`, `engines`, `elevenlabs`, `video`, `recording_import` (audio and transcription), `voice*` (voices), `live*`, `brief*`, `index`, `mcp_*`, `llm*`, `model_reply`, `email_draft`, `config*`, `secrets`, `legacy*`, `migrate*` (config and old formats), `heavy`, `files`, `storage`, `doctor` and helpers; `plugins/` is the plugin runner, `locales/` and `templates/` are data.
- `pipeline/tests/`, `Tests/TacitoCoreTests/`, `Tests/TacitoSystemTests/`, `scripts/test_*.py`: the tests.
- `plugins/`: bundled plugins and examples (see `plugins/README.md`).
- `Tests/ContractSamples/`: samples shared by the Swift and Python tests.
- `mobile/`: the iOS and Android app (Expo): records in person, transcribes on the phone and shares the meeting as a `.tacito` file (see `docs/mobile.md`). `app/` are the routes, `src/` the logic and the interface, `modules/meeting-audio` the native audio reader, `tests/` the tests.
- `docs/data-format.md`: the app to pipeline contract (what is written on disk and who reads it).

## Commands

- Python tests: `pipeline/.venv/bin/python -I -m unittest discover -s pipeline/tests`
- Python types: `uv run --directory pipeline mypy` (strict; covers `tacito`, `plugins/` and `scripts/`)
- Python coverage: `pipeline/.venv/bin/python -I -m coverage run --rcfile pipeline/pyproject.toml -m unittest discover -s pipeline/tests` then `pipeline/.venv/bin/python -I -m coverage report --rcfile pipeline/pyproject.toml` (at least 90 %)
- Swift: `swift build`, `swift build -c release` (the configuration `scripts/build-app.sh` installs), `swift test`; full Xcode 27.2 or later, the Command Line Tools have no XCTest
- Swift coverage: `swift test --enable-code-coverage`, then CI reads `xcrun llvm-cov report` for the `TacitoCoreTests` and `TacitoSystemTests` bundles (at least 91 % of the lines of `TacitoCore` and `TacitoSystem`; the app target `Tacito` drives audio, windows and permissions and is checked by hand)
- Desktop, in `desktop/`: `cargo fmt --check`, `cargo clippy --workspace --all-targets --locked -- -D warnings`, `cargo test --workspace --locked`, `cargo build --release --locked`; build the interface first, the binaries embed it
- Desktop coverage: `cargo llvm-cov --workspace --locked --ignore-filename-regex '(/linux/|/windows/|app/src/(main|desk)|window/src/(main|windows|link|desktop|capture/))'` (at least 85 % of the lines of the logic; the files left out drive audio, windows and the system and are checked by hand)
- Desktop interface, in `desktop/ui/`: `npm ci`, `npm run lint`, `npm run check`, `npm test`, `npm run build`
- Desktop packages: `python3 scripts/stage-desktop.py`, then `tauri bundle` in `desktop/crates/app` (see `docs/install-linux.md`); `python3 scripts/measure-desktop.py` measures memory, CPU and sizes and fails over the limits at rest
- Script tests: `pipeline/.venv/bin/python -I -m unittest discover -s scripts -p "test_*.py"`
- Shell lint: `shellcheck scripts/*.sh` (its settings are in `scripts/.shellcheckrc`)
- Workflow lint: `actionlint`
- Secret scan: `gitleaks git --redact --no-banner .`
- Python lint: `uv run --project pipeline ruff check pipeline plugins scripts` and `uv run --project pipeline ruff format --check pipeline plugins scripts`
- Swift lint: `swift format lint --strict --recursive Sources Tests Package.swift`
- Language, definitions: `python3 scripts/check-english.py --definitions Sources Tests desktop pipeline plugins scripts Resources Package.swift config.example.json .swift-format`
- Language, string literals and log messages: `python3 scripts/check-english.py --literals Sources desktop/crates desktop/ui/src pipeline/tacito plugins scripts`
- Language, file names: `git ls-files Sources Tests desktop pipeline plugins scripts Resources Package.swift config.example.json | python3 scripts/check-english.py --names -`
- Phone app, from `mobile/`: `npm run check`, `npm run lint`, `npm run coverage` (at least 90 % of the lines that do not touch native modules)
- UI capture without audio or permissions: `TACITO_CAPTURE_PANEL=<dir>` (and `TACITO_CAPTURE_LANG=en|es`) paints the panels to PNG and exits; `TACITO_CAPTURE_APPEARANCE=dark` paints them as on a Mac in dark mode; the first two variables work with `tacito` on Linux and Windows.

## Rules

- Never change the system input or output device and never create public audio devices (the tap aggregate is private).
- Never record unless the user presses Record.
- Never delete the user's notes.
- Tests must not read `~/.config`, use the Keychain or reach the network beyond `127.0.0.1`, and must not run whisper, pyannote or a model; test cases inherit from `support.IsolatedCase` (temporary `HOME` and `TACITO_CONFIG`), and `support` is imported before `tacito`.
- Writers use the new on-disk format; readers go through `legacy.upgrade`.
- Changing a contract means changing the writer, the reader, the sample in `Tests/ContractSamples/` and `docs/data-format.md` together.
- Install the Mac app only with `scripts/build-app.sh`; an ad hoc signature loses the user's permissions.
- Fixtures and screenshots use invented data only.
- Code, identifiers, string literals and log messages are in English. Spanish only in the `es` localization, the old-key tables and samples, the language data listed with its reason in `scripts/english-allowlist.json`, and test data that exercises Spanish meetings, the `es` localization or the old format.
- No comments anywhere: not in code, docstrings, shell scripts, YAML, Markdown (`<!-- -->`), `.gitignore` or other configuration. Lint suppressions (`# noqa`, `# shellcheck disable`, `swift-format-ignore`, per-line ignores) are comments too and are forbidden: change the code until the check passes. The why goes in names, tests, `docs/` and commit messages. The only exceptions are text a tool reads:
  - metadata a tool shows: an issue form `description`, an argparse `help`;
  - the `# vX.Y.Z` after a pinned action SHA in `.github/workflows/`, which Dependabot reads and updates;
  - PEP 723 inline script metadata (the `# /// script` block at the top of a plugin's `server.py`), which `uv run` reads to install the script's dependencies;
  - directives a file needs: a shebang, `// swift-tools-version`.

## Deviations from the engineering guidelines

The project follows a set of engineering guidelines written for networked services. These parts do not apply to a local, single-user app, and are replaced as follows:

- Source layout (one `src/<module>/` folder per module, split into layers): the code keeps the layout its toolchains expect. SwiftPM targets under `Sources/` (pure logic in `TacitoCore`, files and processes in `TacitoSystem`, the app in `Tacito`) and one Python package, `pipeline/tacito/`, with small modules grouped by prefix. The boundary rules still hold: `TacitoCore` imports no AppKit, and the app reaches the pipeline only through the on-disk contract in `docs/data-format.md`.
- HTTP APIs, versioning, authentication and multi-tenancy: there is no server. The only interfaces are the files in `docs/data-format.md`, the `tacito` command line of the pipeline and the read-only MCP server over stdio.
- Metrics, tracing and centralised logging: none, by design. Nothing leaves the computer without the user's action (`docs/privacy.md`); diagnostics are local log files and the `doctor` command of the pipeline.
