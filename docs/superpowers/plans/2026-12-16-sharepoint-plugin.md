# SharePoint Plugin Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A bundled `sharepoint` plugin that writes each processed meeting's raw transcript as Markdown into a
OneDrive-synced SharePoint folder, plus a page a coding agent follows to set it up.

**Architecture:** One `command` hook on `meeting.processed` (`plugins/sharepoint/sharepoint_hook.py`), standard library
only, run by the macOS `/usr/bin/python3` (3.9). Pure functions build the path and the file; `handle` applies
exclusion, idempotency, moves and the atomic write. `docs/sharepoint-setup.md` drives the setup through the existing
`tacito plugins` commands.

**Tech Stack:** Python 3.9 standard library, `unittest`, the Tácito plugin host.

**Spec:** `docs/superpowers/specs/2026-12-16-sharepoint-plugin-design.md`

## Global Constraints

- Hook runs under `/usr/bin/python3` 3.9: `from __future__ import annotations`, no `match`, no 3.10+ APIs.
- Scopes exactly `meeting.meta` and `transcript`; event `meeting.processed`; `api` 1.
- English identifiers, literals and docs; no comments of any kind; invented data in fixtures.
- Tests inherit from `support.IsolatedCase`; `support` imported before `tacito`.
- mypy strict and ruff cover `plugins/`.
- No backfill of older meetings.

## Review Focus

- Title with `/`, `:`, `?`, quotes, emoji or 300 characters: file name stays valid for SharePoint and under the cap.
- Meeting without `start` or `title`: falls back to the meeting id, month folder `undated`.
- Invalid `EXCLUDE` regex: clear failure, nothing written.
- `FOLDER` with `~`: expanded; missing `FOLDER`: failure naming OneDrive, nothing created.
- Turn text with newlines: kept on one line so each turn stays one grep-able line.

---

### Task 1: The hook

**Files:**
- Create: `plugins/sharepoint/sharepoint_hook.py`, `plugins/sharepoint/plugin.json`
- Test: `pipeline/tests/test_plugin_sharepoint.py`

**Interfaces:**
- Produces: `safe_name(text: str) -> str`, `relative_path(meeting: dict[str, object], person: str) -> str`,
  `render(meeting: dict[str, object], turns: list[dict[str, object]], person: str) -> str`,
  `handle(envelope: dict[str, object]) -> dict[str, object]`, `main() -> None`, `STATE_FILE = "files.json"`.

- [ ] **Step 1: Write the failing tests** (load the hook with `importlib` like `test_plugin_apple_notes.py`):
  - `safe_name('Q1: plan / review?')` == `'Q1- plan - review-'`; control characters and `"*<>|\` become `-`;
    whitespace collapses; leading/trailing spaces and dots stripped; capped at 120 characters; empty gives `''`.
  - `relative_path({"id": "m", "title": "Weekly sync", "start": "2030-01-02T10:30:00+01:00"}, "alice")` ==
    `"alice/2030-01/2030-01-02 1030 Weekly sync.md"`; no start gives `"alice/undated/m.md"`; no title uses the id.
  - `render` starts with `---\n`, has `title: "Weekly sync"`, `recorded_by: "alice"`, `participants: [...]` as a
    JSON list, `meeting_id`, and lines `[00:00:04] Alice Martin: Good morning` (newlines in text become spaces).
  - `handle`: writes the file under `FOLDER`; second call with same data rewrites same path, one file only; title
    change moves the file (old gone); `EXCLUDE` match writes nothing and removes a file written earlier; invalid
    `EXCLUDE` fails; missing `FOLDER` fails with a message containing `OneDrive` and creates nothing; missing
    `PERSON` or `FOLDER` setting fails; empty transcript skips; `~` in `FOLDER` expands against `HOME`; no `.tmp`
    left behind; output carries one card with the relative path.
  - Manifest loads with scopes `{"meeting.meta", "transcript"}` and event `meeting.processed`.
  - `/usr/bin/python3 -I sharepoint_hook.py` with `{}` prints `{"ok": false, ...}`.
- [ ] **Step 2: Run** `pipeline/.venv/bin/python -I -m unittest discover -s pipeline/tests -p test_plugin_sharepoint.py`;
  expect import failure.
- [ ] **Step 3: Implement.** Front matter values via `json.dumps(..., ensure_ascii=False)` (valid YAML). Times via
  `hh:mm:ss` of each turn's `start`. Write `name.tmp` beside the target then `os.replace`. State in
  `state_dir/files.json` maps meeting id to relative path; stored path differing from the new one is removed after
  the new file is written. Card: `{"id": "sharepoint", "title": "Saved for SharePoint", "subtitle": <relative path>,
  "state": "ok"}`.
- [ ] **Step 4: Run the tests**, expect PASS.
- [ ] **Step 5: Commit.**

### Task 2: Packaging and docs

**Files:**
- Create: `plugins/sharepoint/README.md`, `docs/sharepoint-setup.md`
- Modify: `plugins/README.md`, `docs/plugins.md` (bundled list), `docs/privacy.md` (what it sends),
  `pipeline/tests/test_plugins_gallery.py` (`BUNDLED`), `Tests/ContractSamples/stdout-plugins-catalog.json` if the
  contract test asks for it.

- [ ] **Step 1:** Add `"sharepoint"` to `BUNDLED`; run the gallery and contract tests; expect FAIL until the README
  exists (catalog requires `readme` starting with `# `).
- [ ] **Step 2:** Write the README (what, scopes, file format, behaviour, the one-line setup prompt) and the setup
  page (steps from the spec; never enable without the user's yes; no backfill; test file disclosure).
- [ ] **Step 3:** Run the whole Python suite, mypy, ruff check and format, English checks, gitleaks.
- [ ] **Step 4:** End to end in a temporary `HOME`: `plugins install sharepoint`, `plugins config` for `FOLDER` and
  `PERSON`, `plugins enable --hash`, `plugins test sharepoint meeting.processed --meeting <fixture>`; the `.md`
  appears with the fixture transcript.
- [ ] **Step 5: Commit.**
