# Apple Notes plugin

Creates one note in Apple Notes for each processed meeting, in a folder of your default account (iCloud if you use
it, so the note reaches your iPhone too). It runs on `meeting.processed` through `osascript` and needs no network or
extra software.

## What the note holds

- The meeting title, date and app.
- The summary sections.
- The tasks, with owner and due date, ticked when done.
- Your notes from the meeting.

The transcript is never sent: the plugin does not ask for the `transcript` scope.

## What it can see

The `meeting.meta`, `summary`, `tasks` and `notes` scopes: the meeting title, date, app and participants, the summary,
the tasks and your notes. Not the transcript and not the audio.

## Setup

The simplest way is Settings, Plugins in the app: install Apple Notes, review what it can see and enable it. By hand:

Pipeline commands run with the interpreter of the pipeline's own environment,
`<clone>/pipeline/.venv/bin/python -I -m tacito`, where `<clone>` is the folder of your clone. The system `python3`
cannot import `tacito`.

1. Copy this folder into `~/.config/tacito/plugins/` (`plugins.dir`; see [docs/plugins.md](../../docs/plugins.md)).
2. Optional settings, each with `<clone>/pipeline/.venv/bin/python -I -m tacito plugins config apple-notes <KEY>`:
   - `FOLDER`: the Notes folder, `Tacito` by default. It is created when missing.
   - `TASKS_HEADING` and `NOTES_HEADING`: the headings of the task list and of your notes, `Tasks` and `Notes` by
     default, so you can write them in your language.
3. Review and enable: `<clone>/pipeline/.venv/bin/python -I -m tacito plugins list --json`, then
   `<clone>/pipeline/.venv/bin/python -I -m tacito plugins enable apple-notes --hash <hash>`.
4. The first note makes macOS ask whether Tacito may control Notes (System Settings, Privacy & Security,
   Automation). Allow it; if you deny it, the plugin reports `Not authorized to send Apple events to Notes`.

## Behaviour

- One note per meeting, never more. The plugin remembers which meetings already have a note in `notes.json` inside
  its data folder (`${PLUGIN_DATA}`).
- Tacito sends `meeting.processed` once per meeting, when it is processed. `tacito after` regenerates the summary
  without sending it again; only `tacito process --force` does.
- A note is never rewritten. Processing a meeting again with `tacito process --force` leaves the existing note as it
  is, with any edit you made in Notes. To get a fresh note, delete it in Notes, remove the meeting's line from
  `notes.json` and process the meeting again.
- A meeting with no summary, tasks or notes when it is processed gets no note. Processing it again once it has them
  creates the note.

## Known limitations

- It only writes from Tacito to Notes: changes you make in Notes never come back to Tacito.
- Tasks are a plain list with check marks, not a Notes checklist: AppleScript cannot create checklists.
- The audio and the screen recording are not attached.
