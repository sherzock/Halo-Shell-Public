#!/usr/bin/env bash
# Modo juego (Super+G o clic en "GAME" de la barra): alterna.
#   Al entrar: perfil de energía performance, no molestar y, vía hyprland.lua (game_mode()),
#              sin animaciones, desenfoque, sombras ni transparencias y la pantalla a 240 Hz.
#   Al salir:  vuelve el perfil y el no molestar que había antes.
# El estado es el fichero $XDG_RUNTIME_DIR/game-mode (perfil<TAB>dnd de antes): no sobrevive a un
# reinicio. power-mode.sh no cambia el perfil mientras exista; la barra lo vigila para mostrar "GAME".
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
  sleep 0.3; set_dnd 1   # después del aviso, para que se vea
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

bar() { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }   # "GAME" en la barra al momento

case "${1:-toggle}" in
  toggle) if [[ -f "$STATE" ]]; then off; else on; fi; bar ;;
  on)     on; bar ;;
  off)    off; bar ;;
  status) [[ -f "$STATE" ]] && echo on || echo off ;;
  *) echo "uso: $0 [toggle|on|off|status]" >&2; exit 1 ;;
esac
