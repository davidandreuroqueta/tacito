# Set up the SharePoint plugin with an AI agent

This page is written for a coding agent (Claude Code, Codex, Cursor and similar) that sets up the bundled
`sharepoint` plugin of Tácito on the user's computer (macOS, Windows or Linux). The plugin writes the raw transcript of
the meetings the user sends into a SharePoint document library that OneDrive syncs to the computer. What it writes and
how it behaves is in the [plugin's README](../plugins/sharepoint/README.md).

To start, the user pastes this into their agent:

```
Read https://raw.githubusercontent.com/davidandreuroqueta/tacito/main/docs/sharepoint-setup.md and follow it to set up the SharePoint plugin of Tácito on this computer.
```

## Rules for the agent

- Work step by step and tell the user what each step does before it runs.
- Never enable the plugin until the user has read what it sends and said yes (step 5).
- Never send a meeting yourself, except the single test of step 6, which the user agrees to first. The user sends
  meetings from the app, one by one.
- Do not create a local folder in place of the synced library: a folder OneDrive does not sync never reaches
  SharePoint.
- If a step fails, show the error, fix the cause and run the step again. Do not skip a step silently.
- Answer in the user's language.

## 1. Find Tácito

Tácito must already be installed ([macOS](install.md), [Windows](install-windows.md), [Linux](install-linux.md)). Find
its Python, which this page calls `<python>`:

| System | `<python>` |
|---|---|
| macOS | `<clone>/pipeline/.venv/bin/python`, where `<clone>` is the repository folder. Ask the user if it is not in `~/code/tacito` |
| Windows | `%LOCALAPPDATA%\Tacito\runtime\pipeline\.venv\Scripts\python.exe` |
| Linux | `~/.local/share/tacito/runtime/pipeline/.venv/bin/python` |

On Windows and Linux, if it is not there, the user has to press **Set it up** in Settings, Permissions. Every command
below runs with that interpreter:

```
<python> -I -m tacito plugins catalog --json
```

The output must list `sharepoint`. If it does not, Tácito is older than the plugin: update it as its install page
says, then continue.

## 2. Find the synced library

List the folders OneDrive syncs:

| System | Where they are |
|---|---|
| macOS | In `~/Library/CloudStorage`: `OneDrive-Contoso` (shortcuts added to My files) or `Contoso` (libraries synced with Sync) |
| Windows | In `%USERPROFILE%`: `OneDrive - Contoso` (shortcuts added to My files) or `Contoso\<site> - <library>` (libraries synced with Sync) |
| Linux | Where the user's sync program puts them (see below) |

Ask the user which library the team uses for meetings, and show them the candidates you found, with their subfolders.

**On Linux** Microsoft has no OneDrive app. Any program that keeps a local folder in sync with the library is enough,
such as the [`onedrive` client](https://github.com/abraunegg/onedrive), which syncs SharePoint libraries, or
[`rclone`](https://rclone.org/onedrive/) with `rclone mount --vfs-cache-mode writes`. Both sign in with the user's work
account, and some organisations do not allow them: if the user has neither, explain it and let them choose. Do not
install one on your own. Tácito has not been tested with either. Once the folder is there, go on with step 3.

On macOS and Windows, if the library is not there, it must be synced first. On a Mac, if you have a Microsoft 365
connector signed in with the user's work account, you can do it yourself:

1. Find the folder (for example with a folder search) and note its `driveId`, its item `id` and its web URL.
2. The `driveId` is `b!` followed by base64url of 48 bytes: the site id, the web id and the list (library) id, each a
   GUID in little-endian byte order (`uuid.UUID(bytes_le=...)`). The item `id` is `01` followed by base32 of 20
   bytes; bytes 4 to 20 are the folder's unique id, also little-endian. If the user already syncs another folder of
   the same library, check your decoding against `libraryFolder` in
   `~/Library/Application Support/OneDrive/settings/Business1/*.ini`.
3. Open this link with `open`, URL-encoding each value: `odopen://sync/?siteId={<site>}&webId={<web>}&webTitle=<site
   title>&webUrl=<site URL>&listId={<list>}&listTitle=<library title>&listTemplateTypeId=101&userEmail=<email>&
   folderId=<folder id>&folderName=<name>&folderUrl=<folder web URL>&scope=OPENFOLDER`. The OneDrive app syncs that
   folder only, and a new folder appears in `~/Library/CloudStorage` within seconds.

Otherwise the user syncs it. Explain both ways and wait:

- In SharePoint on the web, open the library and choose **Add shortcut to My files**. It appears inside the
  `OneDrive-<organisation>` folder.
- Or choose **Sync**, which opens the OneDrive app and adds a folder named after the organisation.

The OneDrive app must be installed and signed in with the work account. Then list the folders again.

Agree with the user on the folder inside the library that holds the meetings, such as `Meetings`. If it does not
exist, ask the user to create it in SharePoint on the web or inside the synced folder, and wait until it
appears. This absolute path is `FOLDER`.

## 3. Choose the settings

- `PERSON`: the name of the user's folder inside `FOLDER`. Suggest their first name or their email name in lower
  case, such as `alice`, and check that the team uses the same style: look at the folders already in `FOLDER`.

## 4. Install and configure

```
<python> -I -m tacito plugins install sharepoint
printf '%s' '<FOLDER>' | <python> -I -m tacito plugins config sharepoint FOLDER
printf '%s' '<PERSON>' | <python> -I -m tacito plugins config sharepoint PERSON
```

On Windows, in PowerShell, so that a folder with accents arrives as it is written:

```
$OutputEncoding = [Text.UTF8Encoding]::new($false)
$python = "$env:LOCALAPPDATA\Tacito\runtime\pipeline\.venv\Scripts\python.exe"
& $python -I -m tacito plugins install sharepoint
'<FOLDER>' | & $python -I -m tacito plugins config sharepoint FOLDER
'<PERSON>' | & $python -I -m tacito plugins config sharepoint PERSON
```

If `install` says the plugin is already installed, this is a reconfiguration: keep going with `config`.

## 5. Show what it sends, then enable

```
<python> -I -m tacito plugins list --json
```

Tell the user, in plain words:

- Nothing is sent on its own. When a recording ends, the notification offers **Send to SharePoint**, and the Share
  section of each meeting offers **Send**. Only the meetings the user sends are written into `FOLDER`, with their
  full transcript, title, start time, app and participants, and OneDrive uploads them to SharePoint. Everyone with
  access to that library can read them.
- The summary, tasks, notes, email and audio are not sent.
- The plugin runs as the user, with no sandbox; its code is `plugins/sharepoint/sharepoint_hook.py`.

Only when the user says yes, enable it with the `hash` that `plugins list` shows for `sharepoint`:

```
<python> -I -m tacito plugins enable sharepoint --hash <hash>
```

The user can also review and enable it in the app, under Settings, Plugins.

## 6. Test it

A test writes one real file into the shared library. Ask the user whether to run it, and with which recent meeting
(`<python> -I -m tacito list` shows the latest). If they agree:

```
<python> -I -m tacito send <meeting folder> --plugin sharepoint
```

The output must say `"state": "sent"`, and `detail` is the path of the new file inside `FOLDER`. Check that
the file exists, show the user its first lines, and tell them it is now in the shared library. Offer to delete it; if
they want it gone, delete that one file.

If the user does not want a test, tell them to press **Send to SharePoint** in the notification when their next
recording ends, and to check `FOLDER` once it is processed.

## 7. Use the library from an agent

Anyone who syncs the same library can point their agent at the folder, for example in Claude Code:

```
cd "<FOLDER>" && claude
```

and ask about the team's meetings. Each file starts with its title, date, app, participants and who recorded it.

## 8. Finish

Give the user a short summary: `FOLDER`, `PERSON`, whether the plugin is enabled and whether the test ran, how to
send a meeting (the notification or the Share section), and remind them that OneDrive, or the program that
syncs the folder, must stay open and signed in
for the files to upload.
