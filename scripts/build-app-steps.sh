#!/bin/bash

BUILD_APP_STEPS="${BASH_SOURCE[0]}"
HEAVY_SLOT_POLL_S="${HEAVY_SLOT_POLL_S:-30}"
SEMAPHORE_LOCK=".semaphore.lock"
STALE_SLOT_WITHOUT_PID_S="${STALE_SLOT_WITHOUT_PID_S:-60}"

free_memory_pct() {
  local line
  line="$(memory_pressure 2>/dev/null | tail -1)"
  if [[ "$line" =~ ([0-9]+)% ]]; then echo "${BASH_REMATCH[1]}"; else echo 100; fi
}

process_alive() {
  ps -p "$1" >/dev/null 2>&1
}

seconds_since_modified() {
  echo $(( $(date +%s) - $(stat -f %m "$1" 2>/dev/null || date +%s) ))
}

slot_owner() {
  local slot="$1" pid
  if [[ "$(basename "$slot")" =~ ^slot-.+-([0-9]+)$ ]]; then
    echo "${BASH_REMATCH[1]}"
    return 0
  fi
  pid="$(cat "$slot/pid" 2>/dev/null || true)"
  [[ "$pid" =~ ^[0-9]+$ ]] && echo "$pid"
}

slot_is_stale() {
  local slot="$1" pid
  pid="$(slot_owner "$slot" || true)"
  if [ -n "$pid" ]; then
    ! process_alive "$pid"
  else
    [ "$(seconds_since_modified "$slot")" -ge "$STALE_SLOT_WITHOUT_PID_S" ]
  fi
}

clear_stale_slots() {
  local locks="$1" slot
  for slot in "$locks"/slot-*; do
    [ -d "$slot" ] || continue
    if slot_is_stale "$slot"; then
      rm -rf "$slot"
      echo "semaphore: removed $(basename "$slot") (its process no longer exists)" >&2
    fi
  done
}

held_slots() {
  local locks="$1" slot count=0
  for slot in "$locks"/slot-*; do
    [ -d "$slot" ] && count=$((count + 1))
  done
  echo "$count"
}

try_heavy_slot() {
  local locks="$1" max="$2" owner="${3:-$$}" slot
  clear_stale_slots "$locks"
  [ "$(held_slots "$locks")" -lt "$max" ] || return 1
  slot="$locks/slot-build-$owner"
  mkdir "$slot" 2>/dev/null || return 1
  echo "$slot"
}

try_heavy_slot_locked() {
  local locks="$1" max="$2" owner="$3"
  /usr/bin/lockf -k -t "$HEAVY_SLOT_POLL_S" "$locks/$SEMAPHORE_LOCK" \
    /bin/bash "$BUILD_APP_STEPS" try_heavy_slot "$locks" "$max" "$owner"
}

acquire_heavy_slot() {
  local locks="$1" max="$2" owner="${3:-$$}"
  mkdir -p "$locks"
  until try_heavy_slot_locked "$locks" "$max" "$owner"; do
    echo "Semaphore full ($max slots in $locks); waiting ${HEAVY_SLOT_POLL_S} s..." >&2
    sleep "$HEAVY_SLOT_POLL_S"
  done
}

release_heavy_slot() {
  local slot="$1"
  [ -n "$slot" ] && [ -d "$slot" ] || return 0
  if [ "$(slot_owner "$slot" || true)" = "$$" ]; then rm -rf "$slot"; fi
}

migrate_legacy_config() {
  local python="$1"
  env -u TACITO_CONFIG "$python" -I -m tacito.install_config migrate
}

point_config_at_python() {
  local python="$1" cfg="$2"
  env -u TACITO_CONFIG "$python" -I -m tacito.install_config set-python "$cfg" "$python"
}

wait_for_exit() {
  local name="$1" tries="${2:-20}"
  while (( tries-- > 0 )); do
    pgrep -x "$name" >/dev/null 2>&1 || return 0
    sleep 0.5
  done
  ! pgrep -x "$name" >/dev/null 2>&1
}

swap_app() {
  local staged="$1" dest="$2" previous
  previous="$(dirname "$staged")/previous-$(basename "$dest")"
  mkdir -p "$(dirname "$dest")"
  if [ -e "$dest" ]; then
    mv "$dest" "$previous" || return 1
  fi
  if mv "$staged" "$dest"; then
    rm -rf "$previous"
    return 0
  fi
  if [ -e "$previous" ]; then mv "$previous" "$dest"; fi
  return 1
}

if [ "${BASH_SOURCE[0]}" = "$0" ] && [ "${1:-}" = "try_heavy_slot" ]; then
  shift
  try_heavy_slot "$@"
fi
