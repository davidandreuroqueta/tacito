# Linear plugin

Sends a meeting's tasks to Linear as issues, one `save_issue` call per task, through Linear's hosted MCP server
(`https://mcp.linear.app/mcp`).

## What it can see

The `meeting.meta` and `tasks` scopes: the meeting title, date, app and participants, and the tasks you choose to
send. Not the summary, your notes or the transcript. It only runs when you send tasks (`task.send`), never on its own.

## Setup

The simplest way is Settings, Plugins in the app: install Linear, set the API key and team, then enable it. By hand:

Pipeline commands run with the interpreter of the pipeline's own environment,
`<clone>/pipeline/.venv/bin/python -I -m tacito`, where `<clone>` is the folder of your clone. The system `python3`
cannot import `tacito`.

1. Create a personal API key in Linear (Settings, Security & access, Personal API keys).
2. Copy this folder into `~/.config/tacito/plugins/` (`plugins.dir`; see [docs/plugins.md](../../docs/plugins.md)).
3. `<clone>/pipeline/.venv/bin/python -I -m tacito plugins config linear LINEAR_API_KEY` (value on stdin; it goes
   to the Keychain).
4. `<clone>/pipeline/.venv/bin/python -I -m tacito plugins config linear TEAM` with the team name or key
   for new issues.
5. Review and enable: `<clone>/pipeline/.venv/bin/python -I -m tacito plugins list --json`, then
   `<clone>/pipeline/.venv/bin/python -I -m tacito plugins enable linear --hash <hash>`.
6. Send: `<clone>/pipeline/.venv/bin/python -I -m tacito tasks send <meeting folder> --plugin linear [--ids 1,2]`.
   Tasks already sent are skipped.

## What it sends

Per task: title, team, due date and a description with the meeting title and date. Nothing else leaves your Mac.
Tácito stores the returned `identifier` and `url` in `summary.json` under `links.linear`.

## Known limitations

- The plugin maps the `identifier` and `url` of Linear's `save_issue` answer to the task reference and its link. If
  the service answers with other keys, the send reports `result mapping gave no ref (response keys: ...)` and records
  nothing. Adjust `result` in `plugin.json` (its hash changes, so approve it again).
- When the mapping fails the issue has still been created in Linear: only the link back is missing. Try the plugin
  with a single task first (`--ids 1`). Sending that task again after a failed mapping creates a duplicate issue.
