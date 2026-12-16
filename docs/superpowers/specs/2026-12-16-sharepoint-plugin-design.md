# SharePoint plugin: raw transcripts for agents

## Intent

Every person on the team runs Tácito with this plugin. After each meeting, its raw transcript lands in a shared
SharePoint document library, so the user can point Claude Code (or any agent) at the whole team's meetings and ask
questions across them. The readers are agents, not people: the format favours grep and a single read over looks.

"Raw" means the turns of `transcript.json` as the `transcript` scope delivers them (speaker, start, end, text). No
model touches that text; only the deterministic cleanup of `transcript_cleanup.py` (echo, Whisper loops, the user's
`corrections`, merging fragments into turns). The summary, tasks, notes and email are not uploaded.

## Goals

- One Markdown file per processed meeting, written into a OneDrive-synced copy of the SharePoint library.
- Organised by person and month.
- Set up by pasting one prompt into a coding agent, in the style of `docs/install.md`.
- Meetings whose title matches a user-defined pattern are never written.

## Non-goals

- Uploading meetings recorded before the plugin was enabled (no backfill command; decided by the user).
- Projects. Classifying meetings by project is a separate, later piece of work in the app (an end-of-meeting
  notification that learns from title and attendees). When it lands, `project` becomes one more front matter field;
  the folder layout does not change. Project lists will be per person, not shared.
- Uploading audio, summaries, tasks or notes.
- Talking to Microsoft Graph or any network service.

## Anti-goals

- A meeting excluded by `EXCLUDE` reaching the folder, even briefly.
- A half-written file being synced.
- Two files for the same meeting (renamed title, `meeting.processed` delivered twice).
- The setup agent enabling the plugin without the user's explicit confirmation of its scopes.

## Constraints

- Plugin rules of `docs/plugins.md`: `api` 1, `command` hook, last stdout line is a JSON object, 120 s limit,
  `meeting.processed` is at least once so the hook is idempotent.
- Python standard library only (`/usr/bin/env python3`, like `apple-notes`).
- Repository rules in `AGENTS.md`: English identifiers and literals, no comments, invented data in fixtures, strict
  mypy and ruff over `plugins/`, tests inherit from `support.IsolatedCase`.

## Approaches

- **Write into the OneDrive-synced folder** (chosen): the plugin writes a file; the OneDrive client uploads it. No
  auth, no tokens, works offline, and the user's agent reads the same synced folder locally. Cost: depends on
  OneDrive running; if it is stopped nothing uploads and Tácito cannot tell.
- **Microsoft Graph upload**: works without OneDrive and reports upload failures, but needs an Entra app registration
  (likely admin consent), a device-code login and refresh tokens in the Keychain. Several times the work and attack
  surface.
- **Hosted MCP server, like `linear`**: discarded, there is no official SharePoint MCP server that takes a plain token.

## Design

### Manifest

`plugins/sharepoint/plugin.json`: scopes `meeting.meta` and `transcript`; one `meeting.processed` command hook.
Settings (`userConfig`):

| Key | Required | Meaning |
|---|---|---|
| `FOLDER` | yes | Absolute path of the synced library folder, e.g. `~/Library/CloudStorage/OneDrive-Contoso/Meetings` |
| `PERSON` | yes | Name of the person's folder inside `FOLDER` |
| `EXCLUDE` | no | Regular expression, case-insensitive, searched in the title; a match skips the meeting |

### Path

`<FOLDER>/<PERSON>/<YYYY-MM>/<YYYY-MM-DD HHMM> <title>.md`, from `meeting.start` (local time as stored) and
`meeting.title`, with the title made safe for file names (no `/`, `:` or control characters, trimmed, length
capped). Without a title, the meeting folder name (`meeting.id`) stands in.

### File

```
---
title: Weekly committee
start: 2026-12-16T10:30:00+01:00
app: Teams
participants: [Alice Martin, alice.martin@globex.example, Bob Chen]
recorded_by: alice
meeting_id: 2026-12-16 1030 Weekly committee
---

[00:00:04] Alice Martin: Good morning, shall we start?
[00:00:09] Bob Chen: Yes, first the budget.
```

Front matter values are quoted when YAML would misread them. Times are `start` of each turn as `hh:mm:ss`.

### Behaviour

- Excluded title: write nothing, remove any file this plugin wrote earlier for that meeting, report `ok`.
- Empty transcript: write nothing, report `ok` with a reason.
- Write to a temporary file in the target folder, then `os.replace`.
- `state_dir` keeps `{meeting_id: relative path}`. If the new path differs from the stored one (title or `PERSON`
  changed), the old file is moved, not copied.
- `FOLDER` missing or not a directory: fail with a clear error (OneDrive stopped or not synced); never create
  `FOLDER` itself. `PERSON` and month folders are created as needed.
- Output a card with the written path.

### Setup prompt

`docs/sharepoint-setup.md`, written for a coding agent like `docs/install.md`, and the one-line prompt in
`plugins/sharepoint/README.md`. The agent:

1. Checks Tácito is installed and finds the pipeline interpreter.
2. Lists `~/Library/CloudStorage`. If the library is not synced, explains how (Sync, or Add shortcut to My files, in
   SharePoint on the web) and waits.
3. Asks for `PERSON` and `EXCLUDE`, proposing sensible examples.
4. `plugins install sharepoint`, `plugins config` for each key.
5. Shows the user the scopes and what leaves the Mac, and enables with `--hash` only after the user says yes.
6. Runs `plugins test sharepoint meeting.processed --meeting <recent folder>` and checks the file appeared, then
   tells the user that test file is now in the shared library and offers to delete it.

It never backfills older meetings.

### Also

- `plugins/README.md`: one line for the new plugin.
- `docs/privacy.md`: what the plugin sends (raw transcript, title, start, app, participants) and where (the synced
  folder, then SharePoint via OneDrive).
- Tests in `pipeline/tests` for path building, title sanitising, exclusion (including removal), idempotency, move on
  rename, atomic write and the missing-folder error.

## Left to the builder

Exact title sanitising rules and length cap, the YAML quoting helper, the card fields, and the wording of the setup
page.

## Revision: send each meeting by hand

After the first real use the user changed the trigger: no title rules and no automatic upload. A meeting reaches the
library only when the user sends it.

- New plugin event `meeting.send`, a meeting-level twin of `task.send`: the hook declares a `label`, and the app shows
  it as a button. Same data keys as `meeting.processed`.
- The "Recording finished" notification carries one "Send to <label>" action per enabled `meeting.send` hook. The
  transcript does not exist yet, so `tacito send` records `sends.<plugin> = pending` in `meta.json` and `process`
  sends it right after stamping `plugins_processed`; both sides work under `.meeting.lock`, so a request is never
  lost or sent twice by that race.
- The Share section of a meeting (floating panel and main window) shows the state from `meta.json` and offers Send,
  Send again or Retry, so a meeting not sent from the notification can be sent later.
- Not answering the notification sends nothing.
- The plugin drops `EXCLUDE` and listens to `meeting.send` with the label `SharePoint`. A meeting without a transcript
  is a failed send instead of a silent skip, so the Share section never says "Sent" for an empty file.
- Rejected: a consent flag checked on `meeting.processed` (two decisions where one button does), hard-coding
  SharePoint in the app (breaks the plugin boundary), an `osascript` dialog from the plugin (modal, minutes late,
  120 s limit).
