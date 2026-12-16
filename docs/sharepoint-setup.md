# Set up the SharePoint plugin with an AI agent

This page is written for a coding agent (Claude Code, Codex, Cursor and similar) that sets up the bundled
`sharepoint` plugin of Tácito on the user's Mac. The plugin writes the raw transcript of each processed meeting into a
SharePoint document library that OneDrive syncs to the Mac. What it writes and how it behaves is in the
[plugin's README](../plugins/sharepoint/README.md).

To start, the user pastes this into their agent:

```
Read https://raw.githubusercontent.com/davidandreuroqueta/tacito/main/docs/sharepoint-setup.md and follow it to set up the SharePoint plugin of Tácito on this Mac.
```

## Rules for the agent

- Work step by step and tell the user what each step does before it runs.
- Never enable the plugin until the user has read what it sends and said yes (step 5).
- Do not upload meetings recorded before the setup: the plugin only writes meetings processed after it is enabled.
  Never run the hook over older meetings, except the single test of step 6, which the user agrees to first.
- Do not create the library folder yourself: a folder OneDrive does not sync never reaches SharePoint.
- If a step fails, show the error, fix the cause and run the step again. Do not skip a step silently.
- Answer in the user's language.

## 1. Find Tácito

Tácito must already be installed ([install.md](install.md)). Find the repository folder (`<clone>`): it is the folder
that holds `pipeline/.venv/bin/python`. Ask the user if it is not in `~/code/tacito`. Every command below runs with
that interpreter:

```
<clone>/pipeline/.venv/bin/python -I -m tacito plugins catalog --json
```

The output must list `sharepoint`. If it does not, the clone is older than the plugin: run `git -C <clone> pull` and
`scripts/build-app.sh` as in [install.md](install.md), then continue.

## 2. Find the synced library

List the folders OneDrive syncs:

```
ls ~/Library/CloudStorage
```

SharePoint libraries appear as folders named after the organisation, such as `OneDrive-Contoso` (shortcuts added to
My files) or `Contoso` (libraries synced with Sync). Ask the user which library the team uses for meetings, and show
them the candidates you found, with their subfolders.

If the library is not there, the user syncs it first. Explain both ways and wait:

- In SharePoint on the web, open the library and choose **Add shortcut to My files**. It appears inside the
  `OneDrive-<organisation>` folder.
- Or choose **Sync**, which opens the OneDrive app and adds a folder named after the organisation.

The OneDrive app must be installed and signed in with the work account. Then list `~/Library/CloudStorage` again.

Agree with the user on the folder inside the library that holds the meetings, such as `Meetings`. If it does not
exist, ask the user to create it in SharePoint on the web or in Finder inside the synced folder, and wait until it
appears. This absolute path is `FOLDER`.

## 3. Choose the settings

- `PERSON`: the name of the user's folder inside `FOLDER`. Suggest their first name or their email name in lower
  case, such as `alice`, and check that the team uses the same style: look at the folders already in `FOLDER`.
- `EXCLUDE` (optional): meetings that must never reach the shared library, such as one-to-ones, HR or personal calls.
  Ask the user which ones, and write a case-insensitive regular expression over the title, such as
  `1:1|one-to-one|hr|personal`. Show it to the user with two or three titles it would skip.

## 4. Install and configure

```
<clone>/pipeline/.venv/bin/python -I -m tacito plugins install sharepoint
printf '%s' '<FOLDER>' | <clone>/pipeline/.venv/bin/python -I -m tacito plugins config sharepoint FOLDER
printf '%s' '<PERSON>' | <clone>/pipeline/.venv/bin/python -I -m tacito plugins config sharepoint PERSON
printf '%s' '<EXCLUDE>' | <clone>/pipeline/.venv/bin/python -I -m tacito plugins config sharepoint EXCLUDE
```

Skip the last line when there is no `EXCLUDE`. If `install` says the plugin is already installed, this is a
reconfiguration: keep going with `config`.

## 5. Show what it sends, then enable

```
<clone>/pipeline/.venv/bin/python -I -m tacito plugins list --json
```

Tell the user, in plain words:

- From now on, after each meeting is processed, its full transcript, title, start time, app and participants are
  written into `FOLDER`, and OneDrive uploads them to SharePoint. Everyone with access to that library can read them.
- The summary, tasks, notes, email and audio are not sent.
- Meetings whose title matches `EXCLUDE` are skipped.
- Older meetings are not uploaded.
- The plugin runs as the user, with no sandbox; its code is `plugins/sharepoint/sharepoint_hook.py`.

Only when the user says yes, enable it with the `hash` that `plugins list` shows for `sharepoint`:

```
<clone>/pipeline/.venv/bin/python -I -m tacito plugins enable sharepoint --hash <hash>
```

The user can also review and enable it in the app, under Settings, Plugins.

## 6. Test it

A test writes one real file into the shared library. Ask the user whether to run it, and with which recent meeting
(its folder is in the meetings folder, `~/Documents/Tacito` by default; pick one that does not match `EXCLUDE`). If
they agree:

```
<clone>/pipeline/.venv/bin/python -I -m tacito plugins test sharepoint meeting.processed --meeting <meeting folder>
```

The output must say `"ok": true`, and the card's `subtitle` is the path of the new file inside `FOLDER`. Check that
the file exists, show the user its first lines, and tell them it is now in the shared library. Offer to delete it; if
they want it gone, delete that one file.

If the user does not want a test, the first meeting they record will be the test: tell them to check `FOLDER` after
it is processed.

## 7. Use the library from an agent

Anyone who syncs the same library can point their agent at the folder, for example in Claude Code:

```
cd "<FOLDER>" && claude
```

and ask about the team's meetings. Each file starts with its title, date, app, participants and who recorded it.

## 8. Finish

Give the user a short summary: `FOLDER`, `PERSON`, `EXCLUDE`, whether the plugin is enabled and whether the test
ran, and remind them that OneDrive must stay open and signed in for the files to upload.
