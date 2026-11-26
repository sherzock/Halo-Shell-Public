#!/usr/bin/env bash
# Luz nocturna con hyprsunset. El estado se guarda (hyprsunset no lo dice tras "identity").
#   nightlight.sh toggle   → enciende/apaga
#   nightlight.sh apply    → aplica el estado guardado (al iniciar Hyprland)
#   nightlight.sh status   → imprime on/off
#   nightlight.sh on|off   → fijarla (la automática, nightlight-auto.sh)
set -uo pipefail
# Temperatura: la del panel de configuración (~/.config/hypr/settings.json), 4000 K por defecto
TEMP="$(jq -r '.display.nightlight_temp // 4000' "$HOME/.config/hypr/settings.json" 2>/dev/null || echo 4000)"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/nightlight"
state() { [[ "$(cat "$STATE" 2>/dev/null)" == on ]] && echo on || echo off; }

ensure_daemon() {
  pgrep -x hyprsunset >/dev/null && return
  setsid -f hyprsunset -i >/dev/null 2>&1
  for _ in 1 2 3 4 5 6 7 8 9 10; do sleep 0.2; hyprctl hyprsunset gamma &>/dev/null && return; done
}
set_on()  { hyprctl hyprsunset temperature "$TEMP" >/dev/null; }
set_off() { hyprctl hyprsunset identity >/dev/null; }

mkdir -p "$(dirname "$STATE")"
case "${1:-status}" in
  toggle)
    ensure_daemon
    if [[ "$(state)" == on ]]; then set_off; echo off > "$STATE"; else set_on; echo on > "$STATE"; fi ;;
  apply)
    ensure_daemon
    [[ "$(state)" == on ]] && set_on || set_off ;;
  on)  ensure_daemon; set_on; echo on > "$STATE" ;;
  off) ensure_daemon; set_off; echo off > "$STATE" ;;
  status) state ;;
esac
