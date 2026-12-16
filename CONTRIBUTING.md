# Contributing to Tácito

Thanks for taking the time. Tácito is a macOS menu-bar app (Swift, SwiftPM, macOS 14.4+), a tray app for Linux and
Windows (Rust and Tauri, in `desktop/`) and a Python pipeline (`pipeline/.venv/bin/python -I -m tacito`). Please read the [Code of Conduct](CODE_OF_CONDUCT.md) first.

## Before you start

- For a bug, search the issues, then open one with the bug form.
- For a big change (a new feature, a new engine or provider, a change to the on-disk format), open an issue first and
  wait for a reply, so you do not spend time on something that will not fit.
- For questions and ideas, including plugin ideas, use
  [Discussions](https://github.com/davidandreuroqueta/tacito/discussions).
- Security problems go through private reporting, see [SECURITY.md](SECURITY.md).

## Setup

For the Linux and Windows app, follow "Build from source" in [docs/install-linux.md](docs/install-linux.md) or
[docs/install-windows.md](docs/install-windows.md), and read [docs/desktop.md](docs/desktop.md). For the Mac app you need macOS 14.4 or later, Xcode 27.2 or later (Swift 6.4, the version CI uses) and Homebrew. The Command Line
Tools alone are not enough: they have no XCTest, so `swift test` fails, and they do not compile the String Catalog.

```
brew install whisper-cpp ffmpeg uv
git clone https://github.com/davidandreuroqueta/tacito.git
cd tacito
uv sync --project pipeline
swift build
```

`scripts/build-app.sh` builds and installs the app with a stable local signature. Use it, not an ad hoc build, if you
want macOS to keep the permissions you grant. The [README](README.md) explains the rest of the install, and
[docs/architecture.md](docs/architecture.md) is the map of the code.

## Tests

```
pipeline/.venv/bin/python -I -m unittest discover -s pipeline/tests
pipeline/.venv/bin/python -I -m unittest discover -s scripts -p "test_*.py"
swift test
```

Run them before opening a pull request, from a git clone (the documentation tests use `git ls-files` and are skipped
in a ZIP download). CI runs the same tests plus the checks in Style below (workflow `.github/workflows/ci.yml`). The tests must not read `~/.config`, use the Keychain, reach the network
beyond `127.0.0.1`, or run whisper, pyannote or a model. They cannot cover audio capture, permissions or the real
meeting apps, so a change there needs the manual checklist below.

For a change to the interface, paint the panels without audio or permissions and look at the PNGs:

```
TACITO_CAPTURE_PANEL=/tmp/tacito-panels TACITO_CAPTURE_LANG=en swift run Tacito
```

For the Linux and Windows app, the checks run in `desktop/` and its `ui/`, and the panels are painted the same way
(see "Painting the panels" in [docs/desktop.md](docs/desktop.md)):

```
cargo fmt --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --locked
npm run lint && npm run check && npm test
```

## Manual test checklist

Use a real call with a second participant (for example your phone, joined with another account). Talk in turns for
about a minute per case, then open `transcript.md` and `meta.json` in the meeting folder. Cover what your change can
affect:

1. Record a real meeting from start to finish. The transcript separates you from the others and has no duplicated
   phrases.
2. Change the audio device in the middle (connect or disconnect headphones). Recording continues without a gap of
   more than a few seconds, and you can still hear the call.
3. Dismiss the "Record this meeting?" prompt: nothing is recorded and it does not ask again during that call.
4. Take notes during the meeting and check they appear in the summary and are never deleted.
5. Record with the screen if you touched screen capture.

## Style

CI runs all of these; a pull request must pass them.

- Swift lint and release build:

  ```
  swift format lint --strict --recursive Sources Tests Package.swift
  swift build -c release
  ```

- Python lint, strict types and coverage (at least 90 %):

  ```
  uv run --project pipeline ruff check pipeline plugins scripts
  uv run --project pipeline ruff format --check pipeline plugins scripts
  uv run --directory pipeline mypy
  pipeline/.venv/bin/python -I -m coverage run --rcfile pipeline/pyproject.toml -m unittest discover -s pipeline/tests
  pipeline/.venv/bin/python -I -m coverage report --rcfile pipeline/pyproject.toml
  ```

- Shell scripts, workflows and a secret scan of the history (`brew install shellcheck actionlint gitleaks`):

  ```
  shellcheck scripts/*.sh
  actionlint
  gitleaks git --redact --no-banner .
  ```

- Swift line coverage: CI runs `swift test --enable-code-coverage` and requires at least 91 % of the lines of
  `TacitoCore` and `TacitoSystem` (the step is in `.github/workflows/ci.yml`).

- Language checks, which keep code, string literals and file names in English:

  ```
  python3 scripts/check-english.py --definitions Sources Tests desktop pipeline plugins scripts Resources Package.swift config.example.json .swift-format
  python3 scripts/check-english.py --literals Sources desktop/crates desktop/ui/src pipeline/tacito plugins scripts
  git ls-files Sources Tests desktop pipeline plugins scripts Resources Package.swift config.example.json | python3 scripts/check-english.py --names -
  ```

- Code, identifiers, string literals and log messages are in English. Spanish lives only in the `es` localization, in
  the old-key tables and samples, in the language data listed in `scripts/english-allowlist.json` and in test data
  that exercises Spanish meetings.
- No comments, docstrings included, and no lint suppressions: put the why in names, tests, `docs/` and the commit
  message. [AGENTS.md](AGENTS.md) lists the few exceptions (tool metadata and required directives).
- Never change the system input or output device, and never record unless the user presses Record.

## Pull requests

- Keep them small and focused: one logical change.
- The pull request title becomes the squash commit message and appears in the release notes, so make it imperative
  and concrete: "Keep recording when the headphones disconnect", not "Fixes" or "Audio stuff".
- Changing a contract means changing the writer, the reader, the sample in `Tests/ContractSamples/` and
  [docs/data-format.md](docs/data-format.md) in the same pull request. Update the docs that your change makes wrong.
- Fill in the pull request template.

## Using AI tools

AI tools are allowed. Declare their use in the pull request. You are responsible for the change: you have read every
line, and you have tested it by hand on the system it changes. Pull requests that look generated and untested will be closed. Agents
should read [AGENTS.md](AGENTS.md).

## Privacy

Meetings are private. Never put real meeting data in fixtures, screenshots, logs, issues or pull requests: no real
names, companies, transcripts, titles or paths with your name. Use invented data ("Alice Martin", "Acme Corp",
`example.com`).

## What to expect

Tácito has a single maintainer who works on it in their free time. Reviews come in batches, and a first response
usually takes up to two weeks. Some features will not fit the project, and the answer may be no; an issue first saves
you the work.

## Releases

Releases are tags named `vX.Y.Z` and follow [Semantic Versioning](https://semver.org): while the version is `0.x`, new
features raise the minor number and fixes alone raise the patch number. The Mac app has no binary: you build it from
source. The Linux and Windows packages are attached to each release. There is no `CHANGELOG.md`: the history is in the
[releases](https://github.com/davidandreuroqueta/tacito/releases). To publish one, the maintainer:

1. Writes `docs/releases/vX.Y.Z.md` in a pull request: highlights, fixes, how to upgrade and known issues. Image links
   are absolute and point at the tag. The same pull request sets the version of `desktop/Cargo.toml` (and the lock,
   with `cargo check`), or the release stops. Labels on the merged pull requests (`enhancement`, `bug`, `breaking-change`) sort
   the generated list.
2. Merges it and pushes an annotated tag on that commit: `git tag -a vX.Y.Z -m "Tácito X.Y.Z"`.
3. A workflow checks that the tag is on `main`, runs CI and creates the GitHub release with the `.deb`, the AppImage and
   the Windows installer that CI built, and with those notes followed by the generated list of pull requests. Without the file, the release has only the list.

## License

By contributing you agree that your contribution is licensed under the [MIT License](LICENSE). There is no CLA.
