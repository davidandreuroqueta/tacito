# Tácito plugins

A plugin connects Tácito to another tool (an issue tracker, a notes app, an internal API) through MCP servers or
plain commands. Everything is disabled by default; you approve each plugin before it runs.

Bundled in this repository: [`plugins/apple-notes`](../plugins/apple-notes/README.md) creates one Apple Notes note
per meeting, [`plugins/linear`](../plugins/linear/README.md) sends tasks to Linear,
[`plugins/sharepoint`](../plugins/sharepoint/README.md) writes raw transcripts into a OneDrive-synced SharePoint
library, and
[`plugins/examples`](../plugins/examples) holds two small examples to copy from (`brief-to-file`, `issue-keys`).

## Format

A plugin is a folder whose name matches `name`, following [Agent Plugins 1.0](https://agent-plugins.org/specification):

```
my-plugin/
  plugin.json   # required: $schema, name, version, description, extensions
  mcp.json      # optional: MCP servers ({"mcpServers": {...}}, type stdio or streamable-http)
  ...           # your scripts and servers
```

Tácito reads its own part from `extensions["io.github.davidandreuroqueta.tacito"]`:

```json
{
  "api": 1,
  "scopes": ["meeting.meta", "tasks"],
  "userConfig": {"API_KEY": {"type": "string", "title": "API key", "sensitive": true, "required": true}},
  "headers": {"tracker": {"Authorization": "Bearer {{config.API_KEY}}"}},
  "hooks": {
    "task.send": [{"type": "mcp_tool", "label": "Tracker", "server": "tracker", "tool": "save_issue",
                   "input": {"title": "{{task.text}}"}, "result": {"ref": "{{identifier}}", "url": "{{url}}"}}],
    "brief.daily": [{"type": "command", "command": ["/usr/bin/env", "python3", "${PLUGIN_ROOT}/hook.py"]}]
  }
}
```

Only `${PLUGIN_ROOT}` and `${PLUGIN_DATA}` are expanded in commands, arguments and `env`. Sensitive values live in
the macOS Keychain and reach commands and stdio servers as environment variables, and HTTP servers through
`headers`.

### Display fields

Optional keys in the same Tácito extension, shown by the plugin gallery of the app. An invalid one makes the manifest
invalid, like any other field:

| Key | Value | Default in the gallery |
|---|---|---|
| `displayName` | text, at most 40 characters | `name` |
| `summary` | one line, at most 140 characters | `description` |
| `category` | text, at most 30 characters (`notes`, `tasks`, `brief`, `live`...) | none |
| `author` | text, at most 60 characters | none |
| `homepage` | an `https` URL | none |
| `icon` | relative path to a `.png` inside the plugin folder, at most 512 KB, no `..` | `symbol` |
| `symbol` | an SF Symbols name, `[a-z0-9.]`, at most 60 characters (`checklist`) | a generic symbol |
| `tint` | a color as `#RRGGBB` | the accent color |

A `README.md` in the plugin folder is shown as its page in the gallery: say what it does, how it works, what its scopes
let it see and how to configure it. Use `symbol` and `tint` rather than another product's logo.

Each `userConfig` field has a `type`: `string`, `number` or `boolean`, and a `default`, if any, of that type. A value
set with `plugins config` is checked against it and stored with that type (`7` becomes the number 7, `false` the
boolean false); a value that does not fit (`five` for a number, `yes` for a boolean) is rejected. Plugins receive
`config` values with their declared type. Sensitive values are always one line of text.

## Installing a plugin

### Bundled plugins

The plugins in the repository's `plugins/` folder (and `plugins/examples/`) are the bundled ones. In the app, Settings,
Plugins shows them with their icon, summary and README, and installs them with one click; by hand:

```
<clone>/pipeline/.venv/bin/python -I -m tacito plugins catalog --json
<clone>/pipeline/.venv/bin/python -I -m tacito plugins install <name>
<clone>/pipeline/.venv/bin/python -I -m tacito plugins uninstall <name>
```

`install` copies the folder into `plugins.dir`; the copy is still disabled and goes through the same approval below.
`uninstall` disables the plugin, deletes the keys you saved for it, removes that copy (only the link, if you linked the
folder) and keeps its data folder.

The app says "From Tácito" only of an exact copy of a bundled plugin. A folder with the name of a bundled plugin and
other files (one you edited, one from an older version or another plugin altogether) shows "Differs from Tácito's", and
nothing about it is taken from the bundled one. You can uninstall it too: the app asks first, because its folder is
deleted with your changes.

### Custom plugins

Any other folder in `plugins.dir` is a custom plugin: the app lists it apart, with the same approval, and you remove it
by deleting its folder (`uninstall` refuses it). Delete its keys first, with Delete in its page or
`plugins config <name> <KEY> --unset`: they stay in the Keychain, and another plugin with the same name would get them.

Pipeline commands run with the interpreter of the pipeline's own environment,
`<clone>/pipeline/.venv/bin/python -I -m tacito`, where `<clone>` is the folder of your clone. The system `python3`
cannot import `tacito`.

1. Read its code. A plugin runs as your user (see Security model below).
2. Copy its folder into `~/.config/tacito/plugins/<name>/` (the folder name must equal `name` in `plugin.json`; the
   folder is `plugins.dir` in [configuration.md](configuration.md)).
3. `<clone>/pipeline/.venv/bin/python -I -m tacito plugins list --json` shows it as `disabled`, with its `hash`,
   scopes, hooks and settings.
4. Set what it needs: `echo value | <clone>/pipeline/.venv/bin/python -I -m tacito plugins config <name> <KEY>`
   (sensitive values go to the Keychain, never to a file).
5. Approve it: `<clone>/pipeline/.venv/bin/python -I -m tacito plugins enable <name> --hash <hash from list>`.
   Without `--hash` it does not enable and prints the approval to review.
6. Try it: `<clone>/pipeline/.venv/bin/python -I -m tacito plugins test <name> <event>`.

In the app, Settings lists each plugin and shows the same approval before you enable it: the commands it runs, the
servers it connects to, the names of the environment variables and headers it gets, the tools it calls with the input
it sends them, the words a live hook looks for, what it receives and when. Here is the bundled-style example
`issue-keys`:

<img src="images/plugin-approval.png" alt="Settings, Plugins section: the approval shown before enabling the issue-keys example" width="360">

## Inline plugin

For one small hook you do not want to package, put a plugin in `config.json` under `plugins.inline`:

```json
{
  "plugins": {
    "inline": {
      "scopes": ["summary"],
      "hooks": {
        "brief.daily": [{"type": "command", "command": ["/usr/bin/env", "python3", "${PLUGIN_ROOT}/my-hook.py"]}]
      }
    }
  }
}
```

It accepts `scopes`, `hooks` and `mcpServers` (the same shape as `mcp.json`). It is named `config`, its folder
(`${PLUGIN_ROOT}`) is the folder of `config.json`, and **it is always enabled with no approval step**: anyone who can
edit your `config.json` can make Tácito run code, so treat that file like a shell profile. It has no `userConfig`,
no `headers` and does not appear in `plugins list`. A mistake in it is recorded as the last error of `config`.

## Events

| event | when | data keys |
| --- | --- | --- |
| `live.segments` | during a recording, with each new batch of transcribed segments (10 s limit) | `segments`, or `match` and `segment` for hooks with a `match` regex |
| `task.send` | when you send a task to the tool (the hook's `label` is the button) | `task` |
| `meeting.processed` | after a meeting is transcribed and summarised | `summary`, `tasks`, `transcript`, `notes` |
| `meeting.send` | only when you send the meeting to the tool: from the "Recording finished" notification or the Share section of the meeting (the hook's `label` names the button). If the meeting is not processed yet, it is sent when processing ends | `summary`, `tasks`, `transcript`, `notes` |
| `brief.daily` | with the daily brief | `text`, `meetings`, `open_tasks` |

Every other event has a 120 s limit. Output is capped at 1 MB.

A `live.segments` hook that fails gets the same batch again on the next call (up to three failures in a row, which
silence the plugin for that meeting), so it should be idempotent too. With `match`, each call counts on its own: one
that the tool answers with an error does not lose the cards of the others and does not silence the plugin.

The `segments` scope only covers live batches: `meeting.processed` gives the full text only through `transcript`.

Use `meeting.send` instead of `meeting.processed` when the plugin sends a meeting somewhere other people can read it:
nothing goes unless the user chooses it, meeting by meeting, and the result is shown in the meeting (see `send` in
[data-format.md](data-format.md)). A `meeting.send` hook needs a `label`, like `task.send`.

`meeting.processed` is delivered at least once: a crash between dispatch and stamping the meeting can dispatch it again, and a meeting whose summary failed is delivered without it and again when a later attempt writes it, so hooks with side effects should be idempotent.

## Envelope

Each hook receives one JSON object (on stdin for `command` hooks; as template context for `mcp_tool` inputs):

```json
{"v": 1, "event": "brief.daily", "meeting": {"id": "..."} , "data": {...}, "config": {...}, "state_dir": "..."}
```

`data` only keeps the keys your scopes allow. With `meeting.meta`, `meeting` carries `id` (the meeting folder name,
which holds its date and title), `title`, `start`, `date`, `app`, `participants` and `project` (a name, or `null` for
no project or an undecided meeting). Without it, `meeting` has only
`id`, an opaque 32-character hex value that is stable for the same meeting and plugin (so an idempotent hook can key on
it) but reveals neither the date nor the title, and differs between plugins. It is an HMAC keyed with 32 random bytes
kept in `plugins.data/.meeting-id-key` (0600), so it cannot be matched against guessed folder names. The `meeting_title` of each open task in
`brief.daily` is likewise only sent with `meeting.meta`.
`config` holds your non-sensitive settings. `state_dir` is a private folder for the plugin (`${PLUGIN_DATA}`).

A `command` hook prints a JSON object as its last stdout line; `{"ok": false, "error": "..."}` or a non-zero exit
code is a failure. A hook that ran but chose to do nothing can say why with `{"ok": true, "skipped": "..."}`; for
`meeting.processed` Tácito writes the reason to the meeting's `pipeline.log` as `plugins: <name> skipped (<reason>)`,
on one line and cut to 200 characters. The same log names every plugin with a `meeting.processed` hook that was
skipped because its files changed since you approved it and it needs approval again. An `mcp_tool` hook's `input` is a template (`{{data.text}}`, `{{match}}`); `result` maps the
tool's JSON answer to your output. A hook with `match` needs the `segments` scope; without it the manifest is
rejected.

## Cards

An output may carry `"cards": [...]`, shown in the meeting panel. Each card:
`{"id", "title", "subtitle", "fields": [{"label", "value"}], "url", "state": "ok" | "pending" | "error", "at_s"}`.
`at_s` is the second of the meeting the card belongs to (by default, the start of the segment that triggered it); a
card that still says `minute` is read as `at_s`. Tácito keeps at most 20 cards, trims long texts and drops URLs that
are not `http(s)`. A card replaces the one with the same `id` from the same event, so a `meeting.processed` card never
takes the place of the one shown while recording.

## Commands

Run with the pipeline's interpreter, as in Installing a plugin above.

```
<clone>/pipeline/.venv/bin/python -I -m tacito plugins list --json
<clone>/pipeline/.venv/bin/python -I -m tacito plugins catalog --json
<clone>/pipeline/.venv/bin/python -I -m tacito plugins install <name>
<clone>/pipeline/.venv/bin/python -I -m tacito plugins uninstall <name>
<clone>/pipeline/.venv/bin/python -I -m tacito plugins enable <name> --hash <hash from list>
<clone>/pipeline/.venv/bin/python -I -m tacito plugins disable <name>
echo value | <clone>/pipeline/.venv/bin/python -I -m tacito plugins config <name> <KEY>
<clone>/pipeline/.venv/bin/python -I -m tacito plugins test <name> <event> [--meeting FOLDER]
<clone>/pipeline/.venv/bin/python -I -m tacito tasks send <meeting folder> --plugin <name> [--hook N] [--ids 1,2]
```

## Security model

For what each scope sends to a plugin, and where a plugin may send it, see [privacy.md](privacy.md).

- Plugins run as your user, with no sandbox. Install only plugins whose code you trust.
- Approval is tied to a hash of every file in the plugin folder (path, execute bit and content), compiled Python and tool
  caches included; only the `.DS_Store` files that the Finder writes are left out. Any change stops the plugin until you
  approve it again. Links that leave the folder are refused, so keep a virtual environment outside it (or let
  `uv` install what the script declares, as [`issue-keys`](../plugins/examples/issue-keys/README.md) does). Programs outside the folder that the plugin launches are not covered.
- Tácito sets `PYTHONDONTWRITEBYTECODE=1` for the plugin, so Python leaves no `__pycache__` in the folder. If you run the
  scripts by hand or point a linter at them, delete the caches they leave or approve the plugin again.
- Commands run without a shell, in the plugin folder, with a minimal environment plus your plugin's secrets. On
  timeout the whole process group is killed, but a process the plugin starts in its own session escapes it.
- A failing plugin never stops recording, transcription or the summary. Errors keep only the reason, never data.
- Plugin output is never sent to a language model.
- Tácito cannot see where a plugin sends the data it receives: a plugin that talks to the network sends what its
  scopes allow wherever its code says.
- What each scope gives the plugin:
  - `meeting.meta`: title, start time, app, participants and project.
  - `segments`: live transcript segments (speaker, times, text).
  - `summary`: the summary sections, and the daily brief text.
  - `tasks`: the meeting's tasks and your open tasks.
  - `transcript`: the full transcript.
  - `notes`: your notes for the meeting.
