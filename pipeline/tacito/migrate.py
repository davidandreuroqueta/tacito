from __future__ import annotations

import hashlib
import json
import os
import shutil
import sys
from dataclasses import asdict
from datetime import datetime

from tacito import config, files, index, json_line, storage
from tacito.cli_args import CommandParser, UsageError, glue_values
from tacito.json_types import JsonObject
from tacito.migrate_plan import Change, read_bytes, scan

DEFAULT_BACKUP_ROOT = "~/Library/Application Support/Tacito/backups"


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _inside(path: str, folder: str) -> bool:
    path, folder = os.path.realpath(path), os.path.realpath(folder)
    return path == folder or path.startswith(folder + os.sep)


def _verify_backup(root: str, backup_dir: str, digests: dict[str, str]) -> str | None:
    for source, digest in digests.items():
        if sha256(read_bytes(os.path.join(backup_dir, source))) != digest:
            return f"backup of {source} does not match the original"
        if sha256(read_bytes(os.path.join(root, source))) != digest:
            return f"{source} changed while it was being backed up"
    return None


def _back_up(root: str, backup_dir: str, changes: list[Change]) -> str | None:
    digests = {change.action.path: sha256(change.original) for change in changes}
    manifest = {"created": datetime.now().isoformat(timespec="seconds"), "meetings_dir": root, "files": digests}
    try:
        os.makedirs(backup_dir)
        for change in changes:
            copy = os.path.join(backup_dir, change.action.path)
            os.makedirs(os.path.dirname(copy), exist_ok=True)
            shutil.copy2(os.path.join(root, change.action.path), copy)
        with open(os.path.join(backup_dir, "manifest.json"), "w", encoding="utf-8") as f:
            json.dump(manifest, f, ensure_ascii=False, indent=2, sort_keys=True)
            f.flush()
            os.fsync(f.fileno())
        return _verify_backup(root, backup_dir, digests)
    except OSError as e:
        return f"backup failed: {type(e).__name__}: {e.strerror or e}"


def _apply(root: str, change: Change) -> None:
    folder = os.path.join(root, change.action.meeting)
    path = os.path.join(root, change.action.path)
    if not _inside(os.path.dirname(path), folder) or os.path.islink(folder) or os.path.islink(path):
        raise RuntimeError("the file is no longer inside the meetings folder")
    with storage.meeting_lock(folder):
        if read_bytes(path) != change.original:
            raise RuntimeError("the file changed after the backup")
        files.write_bytes_atomic(path, change.new)


def _apply_all(root: str, changes: list[Change], result: JsonObject) -> JsonObject | None:
    for position, change in enumerate(changes):
        try:
            _apply(root, change)
        except (OSError, RuntimeError) as e:
            pending = {pending_change.action.meeting for pending_change in changes[position:]}
            message = e.strerror if isinstance(e, OSError) and e.strerror else str(e) or type(e).__name__
            source = change.action.path
            return {
                **result,
                "migrated": len({pending_change.action.meeting for pending_change in changes} - pending),
                "failed": {"file": source, "error": json_line.error_text(message)},
                "error": f"stopped at {source}: already rewritten files are valid, run migrate again",
            }
        result["files"] += 1
    return None


def _empty_result(dry_run: bool) -> JsonObject:
    return {
        "ok": False,
        "dry_run": dry_run,
        "meetings": 0,
        "migrated": 0,
        "already": 0,
        "skipped": [],
        "files": 0,
        "backup": None,
        "indexed": None,
    }


def run(meetings_dir: str, backup_dir: str, dry_run: bool) -> JsonObject:
    result = _empty_result(dry_run)
    if not os.path.isdir(meetings_dir):
        return {**result, "error": "the meetings folder does not exist"}
    root = os.path.realpath(meetings_dir)
    backup_dir = os.path.abspath(os.path.expanduser(backup_dir))
    if _inside(backup_dir, root):
        return {**result, "error": "backup dir must be outside the meetings folder"}
    changes, info = scan(root)
    result.update(asdict(info))
    if dry_run:
        return {**result, "ok": True, "files": len(changes), "actions": [asdict(change.action) for change in changes]}
    if changes:
        if os.path.lexists(backup_dir):
            return {**result, "migrated": 0, "error": "backup dir already exists"}
        problem = _back_up(root, backup_dir, changes)
        result["backup"] = backup_dir
        if problem:
            return {**result, "migrated": 0, "error": problem}
    failure = _apply_all(root, changes, result)
    if failure:
        return failure
    try:
        result["indexed"] = index.index_all()
    except Exception as e:
        result["warning"] = f"index not rebuilt ({type(e).__name__}); run `python -m tacito index`"
    return {**result, "ok": True}


USAGE = (
    "usage: python -m tacito migrate [--dry-run] [--json] [--backup-dir DIR]\n"
    "       DIR must not exist yet and must be outside the meetings folder"
)


def _print_human(result: JsonObject) -> None:
    verb = "would be rewritten" if result["dry_run"] else "rewritten"
    for action in result.get("actions", []):
        print(f"rewrite {action['path']}")
    for skipped in result["skipped"]:
        print(f"skipped {skipped['folder']}: {skipped['reason']}")
    print(
        f"{result['meetings']} Tácito meetings: {result['migrated']} "
        f"{'to migrate' if result['dry_run'] else 'migrated'}, {result['already']} already in today's format, "
        f"{len(result['skipped'])} skipped (listed above); {result['files']} files {verb}"
    )
    if result["backup"]:
        print(f"backup of the originals: {result['backup']}")
    if result["indexed"] is not None:
        print(f"{result['indexed']} meetings indexed")
    if result.get("leftovers") and not result["dry_run"]:
        print(f"no longer used, can be deleted by hand: {', '.join(result['leftovers'])}")
    if result.get("warning"):
        print(f"warning: {result['warning']}")
    if result.get("failed"):
        print(f"failed at {result['failed']['file']}: {result['failed']['error']}")
    if result.get("error"):
        print(f"error: {result['error']}")
    if result["dry_run"]:
        print("dry run: nothing was written")


def _parse(argv: list[str]) -> tuple[str | None, bool, bool]:
    parser = CommandParser(USAGE)
    parser.add_argument("--backup-dir")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(glue_values(argv, ("--backup-dir",)))
    return args.backup_dir, args.dry_run, args.json


def main(argv: list[str]) -> int:
    try:
        backup_dir, dry_run, as_json = _parse(argv)
    except UsageError:
        print(USAGE, file=sys.stderr)
        return 2
    backup_dir = backup_dir or os.path.join(
        os.path.expanduser(DEFAULT_BACKUP_ROOT), f"migrate-{datetime.now():%Y%m%d-%H%M%S}"
    )
    result = run(config.meetings_dir(), backup_dir, dry_run=dry_run)
    if as_json:
        print(json.dumps(result, ensure_ascii=False))
    else:
        _print_human(result)
    return 0 if result["ok"] else 1
