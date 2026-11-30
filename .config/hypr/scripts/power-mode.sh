#!/usr/bin/env bash
# Power mode by charger (started with Hyprland).
#   On battery → screen at 60 Hz + power-saver profile
#   Plugged in → screen at 240 Hz + balanced profile
# Only acts on plug/unplug: a profile chosen by hand in the battery
# menu is respected until the next change. The refresh rate is decided by
# apply_monitor() in hyprland.lua (also on every config reload).
set -uo pipefail
AC="$("$(dirname "$0")/ac.sh" path)"   # the charger's file, whatever its name (2026-11-27; was …/AC/online)
[[ -n "$AC" && -r "$AC" ]] || exit 0
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/power-mode.lock"; flock -n 9 || exit 0   # a single instance

notify() { notify-send -a Battery -h "string:x-canonical-private-synchronous:power-mode" "$1" "$2" || true; }

# On resume from suspend polkit can deny the change for a moment (AccessDenied)
set_profile() {
  local i
  for i in {1..10}; do
    powerprofilesctl set "$1" 2>/dev/null && return 0
    sleep "${RETRY_DELAY:-3}"
  done
  echo "Couldn't set the $1 profile" >&2
  return 1
}

apply() {
  # Game mode (game-mode.sh): stays in performance; only the refresh rate is adjusted
  if [[ -f "${XDG_RUNTIME_DIR:-/tmp}/game-mode" ]]; then
    hyprctl eval 'apply_monitor()' >/dev/null
    return
  fi
  if [[ "$1" == 1 ]]; then
    set_profile balanced
    hyprctl eval 'apply_monitor()' >/dev/null
    [[ "${2:-}" == quiet ]] || notify "Charger connected" "Full refresh rate · Balanced profile"
  else
    set_profile power-saver
    hyprctl eval 'apply_monitor()' >/dev/null
    [[ "${2:-}" == quiet ]] || notify "On battery" "60 Hz · Power saver profile"
  fi
}

last="$(cat "$AC")"
apply "$last" quiet

# Every power_supply event (battery charge ones too): it only counts
# if the charger's state changed
udevadm monitor --udev --subsystem-match=power_supply | while read -r _; do
  now="$(cat "$AC")"
  [[ "$now" == "$last" ]] && continue
  last="$now"
  apply "$now"
done
