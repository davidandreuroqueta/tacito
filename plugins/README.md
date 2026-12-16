# Plugins in this repository

- [`apple-notes/`](apple-notes/README.md): creates one Apple Notes note per meeting with its summary, tasks and
  your notes.
- [`linear/`](linear/README.md): sends a meeting's tasks to Linear as issues.
- [`sharepoint/`](sharepoint/README.md): writes the raw transcript of the meetings you send into a SharePoint
  library that OneDrive syncs, by person and month, for AI agents to read. An agent can set it up for you:
  [docs/sharepoint-setup.md](../docs/sharepoint-setup.md).
- [`examples/`](examples): small plugins to copy from. `brief-to-file` writes the daily brief to a file;
  `issue-keys` shows a card in the live panel when someone mentions an issue key such as ACME-12.

The simplest way to install one is from the app: Settings, Plugins shows these plugins with their summary and README;
install one, review what it can see and enable it.

From the command line, with the pipeline's interpreter (`<clone>` is the folder of your clone; the system `python3`
cannot import `tacito`):

```
<clone>/pipeline/.venv/bin/python -I -m tacito plugins catalog --json
<clone>/pipeline/.venv/bin/python -I -m tacito plugins install <name>
<clone>/pipeline/.venv/bin/python -I -m tacito plugins list --json
<clone>/pipeline/.venv/bin/python -I -m tacito plugins enable <name> --hash <hash from list>
```

`install` copies the folder into `~/.config/tacito/plugins/` (copying it by hand works too) and leaves it disabled
until you approve it. Each plugin's `plugin.json` carries its gallery name, summary, symbol and tint (see "Display
fields" in [docs/plugins.md](../docs/plugins.md)).

Nothing runs until you approve it, and a plugin runs as your user with no sandbox. The format, events, scopes and
security model are in [docs/plugins.md](../docs/plugins.md).
