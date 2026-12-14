# Issue keys

Shows a card in the live panel when someone says an issue key such as `ACME-12` during a meeting. It is a small
example of an `mcp_tool` hook with a `match` pattern, to copy when you want live cards from your own tracker.

## How it works

On `live.segments` Tácito looks for issue keys (`\b[A-Z][A-Z0-9]{1,9}-\d{1,6}\b`) in each new segment. For every
key it finds, it calls the `card_for_key` tool of the bundled MCP server (`server.py`, started with `uv run --script`),
which answers one card with the key and who said it. The example server does not look the key up anywhere: replace
it with a call to your tracker to show the issue title and state.

## What it can see

The `segments` scope: the live transcript segments, with their speaker. It gets nothing once the meeting ends.

## Setup

Install it from Settings, Plugins in the app, or copy this folder into `~/.config/tacito/plugins/`. Then review and
enable it. It needs `uv` and the `mcp` package, which `uv run --script` installs on first use. It has no settings.
