from __future__ import annotations

import sys

from tacito import config, config_migration

USAGE = "usage: python -m tacito.install_config migrate | set-python <config.json> <python>"


def _set_python(path: str, python: str) -> int:
    try:
        changed = config.set_python(path, python)
    except (OSError, ValueError) as e:
        print(f"could not update {path}: {type(e).__name__}: {e}", file=sys.stderr)
        return 1
    print(changed)
    return 0


def main(argv: list[str]) -> int:
    match argv:
        case ["migrate"]:
            return 0 if config_migration.migrate_config_dir(config.LEGACY_CONFIG_DIR, config.CONFIG_DIR) else 1
        case ["set-python", path, python]:
            return _set_python(path, python)
    print(USAGE, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
