#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
B="$ROOT/Resources/brand"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
SET="$TMP/AppIcon.iconset"
mkdir -p "$SET"
for n in 16 32 128 256 512; do
  src="$B/tacito-app-icon.svg"
  [ "$n" -le 32 ] && src="$B/tacito-app-icon-small.svg"
  rsvg-convert -w "$n" -h "$n" "$src" -o "$SET/icon_${n}x${n}.png"
  src2="$B/tacito-app-icon.svg"
  [ "$n" -eq 16 ] && src2="$B/tacito-app-icon-small.svg"
  rsvg-convert -w $((n * 2)) -h $((n * 2)) "$src2" -o "$SET/icon_${n}x${n}@2x.png"
done
iconutil -c icns "$SET" -o "$ROOT/Resources/AppIcon.icns"
rsvg-convert -w 1024 -h 1024 "$B/tacito-app-icon.svg" -o "$B/tacito-app-icon-1024.png"
rsvg-convert -w 18 -h 18 "$B/tacito-glyph.svg" -o "$ROOT/Resources/menubar-glyph.png"
rsvg-convert -w 36 -h 36 "$B/tacito-glyph.svg" -o "$ROOT/Resources/menubar-glyph@2x.png"
python3 "$ROOT/scripts/strip-image-metadata.py" --icns "$ROOT/Resources/AppIcon.icns"
python3 "$ROOT/scripts/strip-image-metadata.py" --png "$B/tacito-app-icon-1024.png" \
  "$ROOT/Resources/menubar-glyph.png" "$ROOT/Resources/menubar-glyph@2x.png"
echo "--> icons regenerated in $ROOT/Resources"
