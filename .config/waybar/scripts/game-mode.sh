#!/usr/bin/env bash
# Game mode (Super+G or click "GAME" in the bar): toggles.
#   On:  performance power profile, do-not-disturb and, through hyprland.lua (game_mode()),
#              no animations, blur, shadows or transparency, and the screen at 240 Hz.
#   Off: the previous profile and do-not-disturb come back.
# The state is the file $XDG_RUNTIME_DIR/game-mode (previous profile<TAB>dnd): it doesn't survive a
# reboot. power-mode.sh doesn't change the profile while it exists; the bar watches it to show "GAME".
#   game-mode.sh [toggle|on|off|status]
set -uo pipefail
STATE="${XDG_RUNTIME_DIR:-/tmp}/game-mode"
NOTIF="${XDG_RUNTIME_DIR:-/tmp}/hypr-notifications.json"

# fans at full speed while playing (2026-11-27: an OMEN shut itself off from heat in game mode; the firmware
# curve ramps too late). Needs the one-time root step hypr/scripts/fan-root-setup.sh; silently skipped without.
fan() { [[ -x /usr/local/bin/halo-fan ]] && sudo -n /usr/local/bin/halo-fan "$1" >/dev/null 2>&1 || true; }
notify() { notify-send -a "Game mode" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:game-mode" "$1" "${2:-}" || true; }
dnd()    { [[ "$(jq -r '.dnd // false' "$NOTIF" 2>/dev/null)" == true ]] && echo 1 || echo 0; }
set_dnd() { [[ "$(dnd)" == "$1" ]] || quickshell ipc -c halo call notif toggleDnd >/dev/null 2>&1; }

on() {
  [[ -f "$STATE" ]] && return
  printf '%s\t%s\n' "$(powerprofilesctl get 2>/dev/null || echo balanced)" "$(dnd)" > "$STATE"
  "$HOME/.config/hypr/scripts/sound.sh" game-on
  notify "Game mode on" "Performance · full refresh rate · no effects · Do not disturb"
  powerprofilesctl set performance 2>/dev/null
  fan max
  hyprctl reload >/dev/null
  sleep 0.3; set_dnd 1   # after the notice, so it shows
}

off() {
  [[ -f "$STATE" ]] || return
  local profile prev_dnd
  IFS=$'\t' read -r profile prev_dnd < "$STATE"
  rm -f "$STATE"
  powerprofilesctl set "${profile:-balanced}" 2>/dev/null
  fan auto
  hyprctl reload >/dev/null
  set_dnd "${prev_dnd:-0}"
  "$HOME/.config/hypr/scripts/sound.sh" game-off
  notify "Game mode off" "Profile: ${profile:-balanced}"
}

bar() { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }   # "GAME" in the bar at once

case "${1:-toggle}" in
  toggle) if [[ -f "$STATE" ]]; then off; else on; fi; bar ;;
  on)     on; bar ;;
  off)    off; bar ;;
  status) [[ -f "$STATE" ]] && echo on || echo off ;;
  *) echo "uso: $0 [toggle|on|off|status]" >&2; exit 1 ;;
esac
