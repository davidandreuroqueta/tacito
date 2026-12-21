# SharePoint plugin

Writes the raw transcript of the meetings you send into a SharePoint document library that OneDrive syncs to your
computer. When everyone on a team uses it with the same library, the library holds the team's meetings, one Markdown file
each, ready for an AI agent (Claude Code, Codex and similar) to search and read.

The plugin only writes files into a local folder; the OneDrive app uploads them. It makes no network call itself and
needs no account, key or token. It works the same on macOS, Windows and Linux; Linux has no OneDrive app from
Microsoft, so there another program has to sync the folder.

## Set it up with an AI agent

Paste this into Claude Code, Codex or any coding agent:

```
Read https://raw.githubusercontent.com/davidandreuroqueta/tacito/main/docs/sharepoint-setup.md and follow it to set up the SharePoint plugin of Tácito on this computer.
```

The steps it follows are in [docs/sharepoint-setup.md](../../docs/sharepoint-setup.md).

## Sending a meeting

Nothing is uploaded unless you send it, meeting by meeting:

- When a recording ends, the "Recording finished" notification offers **Send to SharePoint**. The meeting is not
  transcribed yet at that moment, so Tácito keeps the request and sends it as soon as processing ends.
- In the meeting, in the floating panel or in the main window, the **Share** section shows whether it was sent and
  offers **Send**, **Send again** or **Retry**. A meeting you did not send from the notification can be sent from
  here at any time.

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
project: "Acme"
recorded_by: "alice"
meeting_id: "2030-01-02_1030_Weekly sync"
---

[00:00:04] Alice Martin: Good morning, shall we start?
[00:00:09] Bob Chen: Yes, first the budget.
```

`project` is the meeting's project in Tácito, or `null` when it has none or you have not chosen one yet. It never
decides whether a meeting is sent.

The turns are the transcript as Tácito keeps it in `transcript.json`: no model rewrites them. Tácito only removes the
echo of your speakers in the microphone and the phrases Whisper repeats in a loop, applies your `corrections`, and
joins the fragments of one speaker into turns. The summary, tasks, notes, email and audio are never written.

## What it can see

The `meeting.meta` and `transcript` scopes, and only for the meetings you send: the title, start time, app,
participants and project of the meeting, and its full transcript.

## Settings

| Key | Required | Meaning |
|---|---|---|
| `FOLDER` | yes | The synced library folder on this computer, for example `~/Library/CloudStorage/OneDrive-Contoso/Meetings` on a Mac or `C:\Users\alice\Contoso\Team - Documents\Meetings` on Windows |
| `PERSON` | yes | The name of your folder inside it |

Set each one in the app, in Settings, Plugins, or with `<python> -I -m tacito plugins config sharepoint <KEY>`, which
reads the value on standard input. `<python>` is the one of Tácito, and
[docs/sharepoint-setup.md](../../docs/sharepoint-setup.md) says where it is on each system.

## Behaviour

- One file per meeting. Sending again rewrites the same file.
- The plugin remembers each meeting's path in `files.json` inside its data folder (`${PLUGIN_DATA}`). If the path
  changes when a meeting is sent again (a new title or a new `PERSON`), the file is moved, not copied.
- A meeting without a transcript is not written, and the send is marked as failed.
- The file is written to a temporary name and then renamed, so OneDrive never uploads half a file.
- If `FOLDER` does not exist, the send fails and nothing is created: a folder OneDrive does not sync would never
  upload. The `PERSON` and month folders are created when needed.

## Known limitations

- If OneDrive is closed, paused or signed out, files wait on the computer and Tácito cannot tell.
- When two people send the same meeting, the library holds two transcripts of it, one in each person's folder.
- Deleting or renaming a file in SharePoint does not reach Tácito. Sending the meeting again writes it back.
