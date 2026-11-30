#!/usr/bin/env bash
# Software brightness: hyprsunset gamma (the same daemon as the night light; the gamma is
# applied on top of the temperature and of "identity", so they don't clash).
# The OMEN 16 (BIOS F.22) doesn't respond to any backlight control: intel_backlight,
# nvidia_0, DPCD and both of the GPU's PWMs accept the values but the panel doesn't change.
# So the backlight stays at maximum: it doesn't save battery.
#   brightness.sh get       → saved brightness in %
#   brightness.sh set N     → brightness at N% (minimum MIN, so the screen isn't left black)
#   brightness.sh up|down N → up/down N points (5 by default)
#   brightness.sh apply     → applies the saved brightness (when Hyprland starts)
#   brightness.sh dim       → dims without saving (hypridle's idle warning)
#   brightness.sh restore   → back to the saved brightness (= apply)
# Monitors (2026-11-26, as caelestia / DMS): external screens are dimmed for real over DDC/CI (ddcutil, VCP 10)
# instead of with gamma. settings.json → display.brightness: "auto" (default: DDC on a desktop — no backlight in
# /sys/class/backlight — when ddcutil finds a monitor; gamma otherwise), "software" (gamma, as before) or
# "monitor" (DDC). ddcutil is slow (≈0.1–0.5 s a call): one background worker applies the latest level and
# skips the steps in between. Needs the i2c-dev module and access to /dev/i2c-* (README, optional root steps).
# dim / restore (hypridle) stay on gamma: instant, and nothing is written to the monitor.
set -uo pipefail
MIN=10
DIM=10
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/brightness"

get() { local v; v="$(cat "$STATE" 2>/dev/null)"; [[ "$v" =~ ^[0-9]+$ ]] && echo "$v" || echo 100; }

ensure_daemon() {
  hyprctl hyprsunset gamma &>/dev/null && return
  pgrep -x hyprsunset >/dev/null || setsid -f hyprsunset -i >/dev/null 2>&1
  for _ in 1 2 3 4 5 6 7 8 9 10; do sleep 0.2; hyprctl hyprsunset gamma &>/dev/null && return; done
}
gamma() { ensure_daemon; hyprctl hyprsunset gamma "$1" >/dev/null; }

RUN="${XDG_RUNTIME_DIR:-/tmp}"
method() {
  local m; m="$(jq -r '.display.brightness // "auto"' "$HOME/.config/hypr/settings.json" 2>/dev/null)"
  case "$m" in
    software) echo software ;;
    monitor)  command -v ddcutil >/dev/null && echo monitor || echo software ;;
    *) if command -v ddcutil >/dev/null && ! ls /sys/class/backlight/* >/dev/null 2>&1 && [[ -n "$(ddc_displays)" ]]
       then echo monitor; else echo software; fi ;;
  esac
}
ddc_displays() {   # display numbers, cached for the session (detect takes a second or two)
  local c="$RUN/halo-ddc-displays"
  [[ -f "$c" ]] || ddcutil detect --brief 2>/dev/null | awk '/^Display [0-9]+/{print $2}' > "$c"
  cat "$c"
}
ddc_set() {   # latest level wins; one worker at a time
  echo "$1" > "$RUN/halo-ddc-target"
  (
    flock -n 9 || exit 0
    while :; do
      t="$(cat "$RUN/halo-ddc-target")"
      for d in $(ddc_displays); do ddcutil --noverify --sleep-multiplier 0.4 -d "$d" setvcp 10 "$t" >/dev/null 2>&1; done
      [[ "$(cat "$RUN/halo-ddc-target")" == "$t" ]] && break
    done
  ) 9>"$RUN/halo-ddc.lock" &
}
level() {   # set the saved level the right way
  if [[ "$(method)" == monitor ]]; then gamma 100; ddc_set "$1"; else gamma "$1"; fi
}

save_set() {
  local v="$1"
  (( v < MIN )) && v=$MIN
  (( v > 100 )) && v=100
  echo "$v" > "$STATE"
  level "$v"
}

mkdir -p "$(dirname "$STATE")"
case "${1:-get}" in
  get)           get ;;
  set)           save_set "${2:?}" ;;
  up)            save_set $(( $(get) + ${2:-5} )) ;;
  down)          save_set $(( $(get) - ${2:-5} )) ;;
  apply)         level "$(get)" ;;
  restore)       if [[ "$(method)" == monitor ]]; then gamma 100; else gamma "$(get)"; fi ;;
  dim)           gamma "$DIM" ;;
  *) echo "uso: $0 get | set N | up [N] | down [N] | apply | dim | restore" >&2; exit 1 ;;
esac
