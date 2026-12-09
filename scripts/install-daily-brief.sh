#!/bin/bash
set -euo pipefail
LABEL="local.tacito.daily-brief"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE="$ROOT/scripts/launchd/$LABEL.plist"
DEST="$HOME/Library/LaunchAgents/$LABEL.plist"
PYTHON="$ROOT/pipeline/.venv/bin/python"
[ -x "$PYTHON" ] || { echo "Missing pipeline environment: uv sync --project pipeline" >&2; exit 1; }
LOG="$HOME/Library/Logs/tacito-daily-brief.log"
PATH_VALUE="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
TMP="$(mktemp "${TMPDIR:-/tmp}/$LABEL.XXXXXX")"
trap 'rm -f "$TMP"' EXIT
sed -e "s|__PYTHON__|$PYTHON|g" -e "s|__LOG__|$LOG|g" -e "s|__PATH__|$PATH_VALUE|g" "$SOURCE" > "$TMP"
plutil -lint "$TMP" || { echo "The generated plist is invalid; nothing was installed." >&2; exit 1; }
mv "$TMP" "$DEST"
launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$DEST"
echo "Installed $LABEL: 'brief day --send' through your \`brief.daily\` plugins at 8:00 on weekdays."
echo "Try without sending: $PYTHON -I -m tacito brief day"
echo "Uninstall: launchctl bootout gui/$(id -u)/$LABEL && rm $DEST"
