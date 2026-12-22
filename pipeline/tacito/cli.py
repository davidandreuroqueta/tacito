from __future__ import annotations

import os
import sys
from collections.abc import Callable

from tacito import cli_meetings, config, config_migration, doctor, json_line, live
from tacito.cli_after import AFTER_COMMANDS, main_after
from tacito.cli_args import UsageError
from tacito.cli_connections import CONNECTIONS_COMMANDS
from tacito.cli_llm import LLM_COMMANDS
from tacito.cli_renames import renamed_hint
from tacito.cli_settings import SETTINGS_COMMANDS
from tacito.messages import message

USAGE = """\
Tácito pipeline: from the tracks of a meeting to transcript, archive and a searchable index.

Standard library only (the `mcp` dependency belongs to the plugins and the MCP server). The menu-bar app launches it
when each recording ends.

  python -m tacito process <folder> [--force]   transcribes me.wav and others.wav, writes transcript.md /
                                      transcript.json, compresses the audio to m4a, optional short summary, and indexes
  python -m tacito pending [--json]       meetings whose processing did not end (the app goes on with them on launch)
  python -m tacito index [folder]         rebuilds the index (index.sqlite + INDEX.md), or only that meeting's entry
  python -m tacito search <text> [--json] [-n N]   full-text search (title, participants, summary, transcript)
  python -m tacito list [-n N] [--json]   latest meetings
  python -m tacito import <audio> --title T --project P [--start ISO8601] [--participants "a,b"] [--process]
                                      in-person meeting from a loose audio file (webm/opus, m4a, mp4, wav): single
                                      "room" track; or <meeting.tacito>, sent by the phone app, without title or project
  python -m tacito notes <folder>         after editing notes.md: rewrites transcript.md (if present) and reindexes
  python -m tacito name-voices <folder> '{"Speaker 2": "Dan"}'   names voices ("" removes the name): rebuilds the
                                      transcript and index and learns the voice to recognise it in later meetings
  python -m tacito doctor                 checks tools, models and configuration (transcribes nothing)
  python -m tacito live <folder> --transcribe     while recording: brings the live transcription up to date (live/)
  python -m tacito live <folder> --mode summary|minute|five|questions|free [--question "text" or -]
                                      "what have we covered?": short model answer; one JSON line on stdout
  python -m tacito live <folder> --mode panel     passive panel (decisions, tasks, questions), incremental in
                                      live/panel.json
  python -m tacito live <folder> --segments [--since SEC]   segments already transcribed (transcribes nothing)
  python -m tacito live <folder> --cards          plugin cards (live.segments) for the new segments
  python -m tacito after <folder>         summary.json by template (client, internal, one-on-one, committee):
                                      sections, tasks
  python -m tacito task <folder> <id> --done true|false [--text T]     marks a task of summary.json
  python -m tacito email <folder>         draft of the follow-up email (email.md); sends nothing
  python -m tacito tasks send <folder> --plugin NAME [--hook N] [--ids 1,2]
                                      tasks to a plugin (task.send) without duplicates
  python -m tacito send <folder> --plugin NAME [--hook N]   the meeting to a plugin (meeting.send), once processed
  python -m tacito plugins list [--json] | catalog [--json] | install <name> | uninstall <name>
  python -m tacito plugins enable <name> [--hash H] | disable <name>
  python -m tacito plugins config <name> <KEY> [--unset]   (value: one line on stdin)
  python -m tacito plugins test <name> <event> [--meeting <folder>]   tries an enabled plugin with a sample envelope
  python -m tacito brief event --title T --start ISO [--end ISO] [--participants "a,b"] [--folder F] [--index FILE]
  python -m tacito brief day [--send] [--date YYYY-MM-DD]
  python -m tacito ask <question or -> [--folder F] [--history JSON] [--session ID] | ask --end-session ID
                                      answers a question about the meetings (or one meeting); one JSON line
                                      {ok, answer, sources}; history: JSON list of {question, answer}
  python -m tacito glossary list | add <term> | remove <term>
                                      the user's dictionary (extra_glossary in config.json); {ok, terms, base}
  python -m tacito settings get | set <key> <json-value> | secret <provider> [--unset] | test-llm
                                      what the app's Settings shows and changes; {ok, settings}
  python -m tacito usage [--days N]       model calls, tokens and cost by role and provider (usage.jsonl)
  python -m tacito models [--provider P] [--base-url URL]   models a provider offers; {ok, models, suggested, error}
  python -m tacito mcp                    MCP server over stdio
  python -m tacito connections            AI tools with the MCP server configured or connected; {ok, clients, unknown}
  python -m tacito migrate [--dry-run] [--json] [--backup-dir DIR]
                                      rewrites the JSON of meetings recorded before version 3 with today's keys, after
                                      a verified backup outside the meetings folder; renames and deletes nothing
                                      (DIR must not exist yet; default: a dated folder under
                                      backups in the data folder of Tácito)

Configuration: ~/.config/tacito/config.json (shared with the app; see config.example.json).
Each meeting folder: <meetings dir>/<YYYY-MM-DD_HHMM>_<Title>/ with meta.json (the contract with the app).
"""

Command = Callable[[list[str]], int]


def _usage_error() -> int:
    print(USAGE)
    return 2


def run_plugins(args: list[str]) -> int:
    from tacito.plugins import cli as plugin_cli

    return plugin_cli.main_plugins(args)


def run_tasks(args: list[str]) -> int:
    from tacito.plugins import cli as plugin_cli

    return plugin_cli.main_tasks(args)


def run_send(args: list[str]) -> int:
    from tacito.plugins import send_cli

    return send_cli.main(args)


def run_brief(args: list[str]) -> int:
    from tacito import brief

    return brief.main(args)


def run_ask(args: list[str]) -> int:
    from tacito import ask

    return ask.main(args)


def run_glossary(args: list[str]) -> int:
    from tacito import glossary

    return glossary.main(args)


def run_mcp(args: list[str]) -> int:
    from tacito import mcp_server

    return mcp_server.main()


def run_migrate(args: list[str]) -> int:
    from tacito import migrate

    return migrate.main(args)


def _after_command(name: str) -> Command:
    return lambda args: main_after(name, args)


COMMANDS: dict[str, Command] = {
    "process": cli_meetings.run_process,
    "pending": cli_meetings.run_pending,
    "index": cli_meetings.run_index,
    "search": cli_meetings.run_search,
    "list": cli_meetings.run_list,
    "import": cli_meetings.run_import,
    "notes": cli_meetings.run_notes,
    "name-voices": cli_meetings.run_name_voices,
    "doctor": lambda args: doctor.doctor(),
    "live": live.main_live,
    "plugins": run_plugins,
    "tasks": run_tasks,
    "send": run_send,
    "brief": run_brief,
    "ask": run_ask,
    "glossary": run_glossary,
    "mcp": run_mcp,
    "migrate": run_migrate,
    **LLM_COMMANDS,
    **SETTINGS_COMMANDS,
    **CONNECTIONS_COMMANDS,
    **{name: _after_command(name) for name in AFTER_COMMANDS},
}


def adopt_legacy_config() -> None:
    if os.environ.get("TACITO_CONFIG"):
        return
    if config_migration.migrate_config_dir(config.LEGACY_CONFIG_DIR, config.CONFIG_DIR):
        config.reset()


def _config_is_valid() -> bool:
    try:
        config.current()
    except config.ConfigError as e:
        problem = config.ConfigError(message("invalid_config", reason=e))
        print(problem, file=sys.stderr)
        json_line.write(json_line.failure(problem))
        return False
    return True


def main(argv: list[str]) -> int:
    if not argv:
        print(USAGE)
        return 0
    hint = renamed_hint(argv)
    if hint:
        print(hint, file=sys.stderr)
        return 2
    command = COMMANDS.get(argv[0])
    if command is None:
        return _usage_error()
    adopt_legacy_config()
    if argv[0] != "doctor" and not _config_is_valid():
        return 2
    try:
        return command(argv[1:])
    except UsageError:
        return _usage_error()
