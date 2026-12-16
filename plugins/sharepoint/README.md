# SharePoint plugin

Writes the raw transcript of each processed meeting into a SharePoint document library that OneDrive syncs to your
Mac. When everyone on a team uses it with the same library, the library holds the team's meetings, one Markdown file
each, ready for an AI agent (Claude Code, Codex and similar) to search and read.

The plugin only writes files into a local folder; the OneDrive app uploads them. It makes no network call itself and
needs no account, key or token.

## Set it up with an AI agent

Paste this into Claude Code, Codex or any coding agent:

```
Read https://raw.githubusercontent.com/davidandreuroqueta/tacito/main/docs/sharepoint-setup.md and follow it to set up the SharePoint plugin of Tácito on this Mac.
```

The steps it follows are in [docs/sharepoint-setup.md](../../docs/sharepoint-setup.md).

## Where the files go

```
<FOLDER>/<PERSON>/<YYYY-MM>/<YYYY-MM-DD HHMM> <title>.md
```

For example `Meetings/alice/2030-01/2030-01-02 1030 Weekly sync.md`. Characters SharePoint rejects in file names
become `-`, and names are cut at 120 characters. A meeting without a start time goes to `undated`.

## What a file holds

```
---
title: "Weekly sync"
start: "2030-01-02T10:30:00+01:00"
app: "Teams"
participants: ["Alice Martin", "alice.martin@globex.example", "Bob Chen"]
recorded_by: "alice"
meeting_id: "2030-01-02_1030_Weekly sync"
---

[00:00:04] Alice Martin: Good morning, shall we start?
[00:00:09] Bob Chen: Yes, first the budget.
```

The turns are the transcript as Tácito keeps it in `transcript.json`: no model rewrites them. Tácito only removes the
echo of your speakers in the microphone and the phrases Whisper repeats in a loop, applies your `corrections`, and
joins the fragments of one speaker into turns. The summary, tasks, notes, email and audio are never written.

## What it can see

The `meeting.meta` and `transcript` scopes: the title, start time, app and participants of the meeting, and its full
transcript.

## Settings

| Key | Required | Meaning |
|---|---|---|
| `FOLDER` | yes | The synced library folder on this Mac, for example `~/Library/CloudStorage/OneDrive-Contoso/Meetings` |
| `PERSON` | yes | The name of your folder inside it |
| `EXCLUDE` | no | A regular expression, case-insensitive, searched in the title. A meeting that matches is never written |

Set each one with `<clone>/pipeline/.venv/bin/python -I -m tacito plugins config sharepoint <KEY>`, reading the value
on standard input, or in Settings, Plugins in the app.

## Behaviour

- One file per meeting. Tácito sends `meeting.processed` once per meeting, and again only with `tacito process
  --force`; a second delivery rewrites the same file.
- The plugin remembers each meeting's path in `files.json` inside its data folder (`${PLUGIN_DATA}`). If the path
  changes when a meeting is processed again (a new title or a new `PERSON`), the file is moved, not copied.
- A meeting whose title matches `EXCLUDE` is not written, and a file written earlier for it is deleted.
- An empty transcript writes nothing.
- The file is written to a temporary name and then renamed, so OneDrive never uploads half a file.
- If `FOLDER` does not exist, the plugin fails and creates nothing: a folder OneDrive does not sync would never
  upload. The `PERSON` and month folders are created when needed.
- Only meetings processed after the plugin is enabled are written. Older meetings are not uploaded.

## Known limitations

- If OneDrive is closed, paused or signed out, files wait on the Mac and Tácito cannot tell.
- When two people record the same meeting, the library holds two transcripts of it, one in each person's folder.
- Deleting or renaming a file in SharePoint does not reach Tácito. Processing the meeting again writes it back.
