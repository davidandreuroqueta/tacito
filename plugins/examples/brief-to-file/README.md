# Brief to file

Writes the daily brief to `brief.txt` in the plugin's data folder, so you can read it, sync it or feed it to another
tool. It is a small example to copy when you write your own `command` hook.

## How it works

On `brief.daily` Tácito runs `hook.py` with the envelope on stdin. The script writes `data.text` to
`${PLUGIN_DATA}/brief.txt` (`~/Library/Application Support/Tacito/plugins/brief-to-file/` by default), replacing the
previous brief, and answers `{"ok": true}`. It needs no network and no extra software.

## What it can see

The `summary` scope only: the text of the daily brief. No transcript, notes or meeting details.

## Setup

Install it from Settings, Plugins in the app, or copy this folder into `~/.config/tacito/plugins/`. Then review and
enable it. It has no settings.
