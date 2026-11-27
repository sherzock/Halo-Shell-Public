#!/usr/bin/env bash
# Modo de energía según el cargador (se lanza al iniciar Hyprland).
#   Con batería → pantalla a 60 Hz + perfil power-saver
#   Enchufado   → pantalla a 240 Hz + perfil balanced
# Sólo actúa al enchufar/desenchufar: un perfil elegido a mano en el menú de
# batería se respeta hasta el siguiente cambio. El refresco lo decide
# apply_monitor() en hyprland.lua (también en cada recarga del config).
set -uo pipefail
AC="$("$(dirname "$0")/ac.sh" path)"   # the charger's file, whatever its name (2026-11-27; was …/AC/online)
[[ -n "$AC" && -r "$AC" ]] || exit 0
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/power-mode.lock"; flock -n 9 || exit 0   # una sola instancia

notify() { notify-send -a Battery -h "string:x-canonical-private-synchronous:power-mode" "$1" "$2" || true; }

# Al despertar de la suspensión polkit puede denegar el cambio durante un momento (AccessDenied)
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
  # Modo juego (game-mode.sh): se queda en performance; solo se ajusta el refresco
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

# Cada evento de power_supply (también los de carga de la batería): sólo cuenta
# si ha cambiado el estado del cargador
udevadm monitor --udev --subsystem-match=power_supply | while read -r _; do
  now="$(cat "$AC")"
  [[ "$now" == "$last" ]] && continue
  last="$now"
  apply "$now"
done
