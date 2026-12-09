#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$(dirname "$0")/build-app-steps.sh"
command -v uv >/dev/null 2>&1 || { echo "uv is missing: without the pipeline environment there is no pipeline (brew install uv)." >&2; exit 1; }
APP="$HOME/Applications/Tacito.app"
HEAVY_LOCKS="$HOME/Library/Caches/Tacito/locks"
HEAVY_MAX=3
MIN_FREE_MEMORY_PCT=25
SLOT=""
STAGE_ROOT=""
WAS_RUNNING=0

reopen_if_stopped() {
  [ "$WAS_RUNNING" = 1 ] || return 0
  wait_for_exit Tacito 10 || true
  if [ -d "$APP" ] && open -g "$APP"; then
    echo "--> was running: reopened"
  else
    echo "WARNING: could not reopen it. Open it by hand: open \"$APP\"  (while closed it does not detect meetings)" >&2
  fi
}

on_exit() {
  release_heavy_slot "$SLOT"
  [ -z "$STAGE_ROOT" ] || rm -rf "$STAGE_ROOT"
  reopen_if_stopped
}
trap on_exit EXIT

free="$(free_memory_pct)"
if [ "$free" -lt "$MIN_FREE_MEMORY_PCT" ]; then echo "Free memory $free% (< $MIN_FREE_MEMORY_PCT%): wait and retry."; exit 1; fi
SLOT="$(acquire_heavy_slot "$HEAVY_LOCKS" "$HEAVY_MAX")"

cd "$ROOT"
swift build -c release 2>&1 | tail -3
BIN="$(swift build -c release --show-bin-path)/Tacito"
release_heavy_slot "$SLOT"
SLOT=""

RESOURCE_BUNDLE="$(dirname "$BIN")/Tacito_TacitoCore.bundle"
[ -d "$RESOURCE_BUNDLE" ] || { echo "ERROR: $RESOURCE_BUNDLE is missing (the interface texts would not load). Not installing." >&2; exit 1; }
if [ -z "$(command find "$RESOURCE_BUNDLE" -path '*/es.lproj/Localizable.strings' -print -quit)" ]; then
  echo "ERROR: the String Catalog was not compiled into $RESOURCE_BUNDLE (build with full Xcode, not only the Command Line Tools). Not installing." >&2
  exit 1
fi

mkdir -p "$(dirname "$APP")"
STAGE_ROOT="$(mktemp -d "$(dirname "$APP")/.Tacito-build.XXXXXX")"
STAGED="$STAGE_ROOT/Tacito.app"
mkdir -p "$STAGED/Contents/MacOS" "$STAGED/Contents/Resources/es.lproj"
cp "$BIN" "$STAGED/Contents/MacOS/Tacito"
cp Resources/Info.plist "$STAGED/Contents/Info.plist"
read -r VERSION BUILD < <("$ROOT/scripts/version.sh")
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$STAGED/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$STAGED/Contents/Info.plist"
echo "--> version $VERSION (build $BUILD)"
cp Resources/AppIcon.icns Resources/menubar-glyph.png Resources/menubar-glyph@2x.png "$STAGED/Contents/Resources/"
cp -R "$RESOURCE_BUNDLE" "$STAGED/Contents/Resources/"
cp Resources/es.lproj/InfoPlist.strings "$STAGED/Contents/Resources/es.lproj/"

has_cert() { grep -q "Tacito Local" <<<"$(security find-identity -v -p codesigning 2>/dev/null)"; }
if ! has_cert; then
  echo "--> the \"Tacito Local\" certificate is missing: creating it"
  "$ROOT/scripts/create-signing-cert.sh" || true
fi
if ! has_cert; then
  echo "ERROR: the \"Tacito Local\" certificate is still missing. Create it with scripts/create-signing-cert.sh" >&2
  exit 1
fi
if ! codesign --force --sign "Tacito Local" --identifier io.github.davidandreuroqueta.tacito "$STAGED"; then
  echo "ERROR: codesign failed (keychain locked, or key access not allowed?). Not installing." >&2
  exit 1
fi
REQ="$(codesign -d -r- "$STAGED" 2>&1 | grep designated || true)"
case "$REQ" in
  *'certificate leaf'*) echo "--> signed with the \"Tacito Local\" certificate (permissions are kept)" ;;
  *) echo "ERROR: the signature is not the certificate one ($REQ). Not installing." >&2; exit 1 ;;
esac

CFG="$HOME/.config/tacito/config.json"
LEGACY_CFG="$HOME/.config/reuniones/config.json"
VENV_PY="$ROOT/pipeline/.venv/bin/python"
uv sync --project "$ROOT/pipeline" --locked
if [ ! -f "$CFG" ] && [ -f "$LEGACY_CFG" ]; then
  if migrate_legacy_config "$VENV_PY"; then
    echo "--> config migrated from $LEGACY_CFG to $CFG (the old one is left untouched)"
  else
    echo "ERROR: migrating $LEGACY_CFG to $CFG failed (reason above)." >&2
  fi
fi
if [ -f "$CFG" ]; then
  if CHANGED="$(point_config_at_python "$VENV_PY" "$CFG")"; then
    [ "$CHANGED" = "True" ] && echo "--> \"python\" in $CFG now points at $VENV_PY (previous file: $CFG.bak)"
  else
    echo "WARNING: could not update $CFG; set its \"python\" key by hand to: $VENV_PY" >&2
  fi
elif [ -f "$LEGACY_CFG" ]; then
  echo "WARNING: $LEGACY_CFG could not be migrated to $CFG; the app keeps reading the old one." >&2
  echo "         Set its \"python\" key by hand to: $VENV_PY" >&2
else
  mkdir -p "$(dirname "$CFG")"
  sed -e "s|__PYTHON__|$VENV_PY|" "$ROOT/config.example.json" > "$CFG"
  echo "--> config created at $CFG"
fi

if pgrep -x Tacito >/dev/null 2>&1; then
  WAS_RUNNING=1
  pkill -x Tacito 2>/dev/null || true
  wait_for_exit Tacito 20 || { echo "ERROR: Tacito did not quit; the installed app is untouched." >&2; exit 1; }
fi
swap_app "$STAGED" "$APP" || { echo "ERROR: could not move the new build into $APP; the previous app is kept." >&2; exit 1; }
touch "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" || true
echo "--> $APP"
if [ "$WAS_RUNNING" = 0 ]; then
  echo "Open it with: open \"$APP\"   (and in its menu: \"Open at login\")"
fi
