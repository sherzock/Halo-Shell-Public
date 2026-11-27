#!/usr/bin/env bash
# Brillo por software: gamma de hyprsunset (el mismo demonio que la luz nocturna; el gamma se
# aplica encima de la temperatura y de "identity", así que no se pisan).
# El OMEN 16 (BIOS F.22) no responde a ningún control de retroiluminación: intel_backlight,
# nvidia_0, DPCD y los dos PWM de la gráfica aceptan los valores pero el panel no cambia.
# Así que la retroiluminación sigue al máximo: no ahorra batería.
#   brightness.sh get       → brillo guardado en %
#   brightness.sh set N     → brillo al N% (mínimo MIN, para no dejar la pantalla negra)
#   brightness.sh up|down N → sube/baja N puntos (5 por defecto)
#   brightness.sh apply     → aplica el brillo guardado (al iniciar Hyprland)
#   brightness.sh dim       → atenúa sin guardar (aviso de inactividad de hypridle)
#   brightness.sh restore   → vuelve al brillo guardado (= apply)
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
