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

save_set() {
  local v="$1"
  (( v < MIN )) && v=$MIN
  (( v > 100 )) && v=100
  echo "$v" > "$STATE"
  gamma "$v"
}

mkdir -p "$(dirname "$STATE")"
case "${1:-get}" in
  get)           get ;;
  set)           save_set "${2:?}" ;;
  up)            save_set $(( $(get) + ${2:-5} )) ;;
  down)          save_set $(( $(get) - ${2:-5} )) ;;
  apply|restore) gamma "$(get)" ;;
  dim)           gamma "$DIM" ;;
  *) echo "uso: $0 get | set N | up [N] | down [N] | apply | dim | restore" >&2; exit 1 ;;
esac
