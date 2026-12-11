# Plugins in this repository

- [`apple-notes/`](apple-notes/README.md): creates one Apple Notes note per meeting with its summary, tasks and
  your notes.
- [`linear/`](linear/README.md): sends a meeting's tasks to Linear as issues.
- [`examples/`](examples): small plugins to copy from. `brief-to-file` writes the daily brief to a file;
  `issue-keys` shows a card in the live panel when someone mentions an issue key such as ACME-12.

To install one, copy its folder into `~/.config/tacito/plugins/`, then review and approve it with the
pipeline's interpreter (`<clone>` is the folder of your clone; the system `python3` cannot import `tacito`):

```
<clone>/pipeline/.venv/bin/python -I -m tacito plugins list --json
<clone>/pipeline/.venv/bin/python -I -m tacito plugins enable <name> --hash <hash from list>
```

Nothing runs until you approve it, and a plugin runs as your user with no sandbox. The format, events, scopes and
security model are in [docs/plugins.md](../docs/plugins.md).
