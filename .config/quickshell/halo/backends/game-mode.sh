#!/usr/bin/env bash
# Game mode (Super+G, "GAME" in the bar, or on its own when a game opens: activity/Activity.qml).
#   On:  the governor (below), do-not-disturb and, through hyprland.lua (apply_settings), no animations, blur,
#        shadows or transparency.
#   Off: the previous profile, fans and do-not-disturb come back.
# 2026-12-20: the profile, the fans and the CPU's top speed follow the game while it runs — game-governor.py
# (started here, stopped at off): light game → power saver and quiet fans, heavy → more power and fans at full
# speed, and never over the temperature limits and the CPU ceiling in Settings → Power → GAMES.
# Three styles (settings.json power.game_style, per game power.games[class].style):
#   auto  the profile follows the game's demand; vsync
#   cool  one step lower than auto (2026-12-17: light games heated the OMEN as much as heavy ones); vsync
#   full  performance profile while it's cool enough; tearing allowed (the "game-tearing" rule: less latency)
# 2026-12-20, rethought after Cookie Clicker went black: applied live (hyprctl eval 'apply_settings()'), never
# with a config reload, and the refresh rate is left alone — the reload and the 60 ↔ 240 Hz switch landed while
# the game was starting. A reload also woke the NVIDIA GPU.
# The state is the file $XDG_RUNTIME_DIR/game-mode: previous profile<TAB>dnd<TAB>style<TAB>how<TAB>game, gone
# at reboot. how: "auto" when Activity turned it on (it turns it off when the last game closes) or "manual"
# (only you turn it off). power-mode.sh leaves the profile alone while it exists; the bar shows "GAME".
#   game-mode.sh [toggle|on|off|status]
#   game-mode.sh auto-on "Game name" [auto|cool|full]      game-mode.sh auto-off
set -uo pipefail
STATE="${XDG_RUNTIME_DIR:-/tmp}/game-mode"
NOTIF="${XDG_RUNTIME_DIR:-/tmp}/hypr-notifications.json"

# fans at full speed while playing (2026-11-27: an OMEN shut itself off from heat in game mode; the firmware
# curve ramps too late). Needs the one-time root step hypr/scripts/fan-root-setup.sh; silently skipped without.
fan() { if [[ -n ${HALO_FAN:-} ]]; then "$HALO_FAN" "$1" >/dev/null 2>&1; elif [[ -x /usr/local/bin/halo-fan ]]; then sudo -n /usr/local/bin/halo-fan "$1" >/dev/null 2>&1; fi; true; }   # HALO_FAN: tests
notify() { notify-send -a "Game mode" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:game-mode" "$1" "${2:-}" || true; }
dnd()    { [[ "$(jq -r '.dnd // false' "$NOTIF" 2>/dev/null)" == true ]] && echo 1 || echo 0; }
set_dnd() { [[ "$(dnd)" == "$1" ]] || quickshell ipc -c halo call notif toggleDnd >/dev/null 2>&1; }
apply()  { hyprctl eval 'apply_settings()' >/dev/null 2>&1; }   # live: no reload, no modeset
bar()    { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }   # "GAME" in the bar at once

GOV_PID="${XDG_RUNTIME_DIR:-/tmp}/game-governor.pid"
GOV_LOG="${XDG_RUNTIME_DIR:-/tmp}/game-governor.log"

style() {
  local s; s="$(jq -r '.power.game_style // "auto"' "$HOME/.config/hypr/settings.json" 2>/dev/null)"
  [[ $s == cool || $s == full ]] && echo "$s" || echo auto
}

gov_start() {
  gov_stop
  setsid python3 "$(dirname "$(readlink -f "$0")")/game-governor.py" >>"$GOV_LOG" 2>&1 < /dev/null &
  echo $! > "$GOV_PID"
}
gov_stop() {   # it puts the fans and the CPU speed back itself (SIGTERM)
  local pid; pid="$(cat "$GOV_PID" 2>/dev/null)"; rm -f "$GOV_PID"
  [[ -n $pid ]] && grep -q game-governor "/proc/$pid/cmdline" 2>/dev/null || return 0
  kill "$pid" 2>/dev/null
  for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$pid" 2>/dev/null || return 0; sleep 0.2; done
  kill -9 "$pid" 2>/dev/null; fan auto; fan cpu-full
}

on() {   # on HOW [game] [style]
  [[ -f "$STATE" ]] && return
  local how="${1:-manual}" game="${2:-}" st="${3:-}"
  [[ $st == auto || $st == full || $st == cool ]] || st="$(style)"
  printf '%s\t%s\t%s\t%s\t%s\n' "$(powerprofilesctl get 2>/dev/null || echo balanced)" "$(dnd)" "$st" "$how" "$game" > "$STATE"
  "$HOME/.config/hypr/scripts/sound.sh" game-on
  local what lim
  case $st in
    cool) what="cool: adapts, a step lower" ;;
    full) what="full power while it's cool enough" ;;
    *)    what="adapts to the game" ;;
  esac
  lim="$(jq -r '.power | "CPU \(.game_cpu_temp // 90) °C · GPU \(.game_gpu_temp // 83) °C"' "$HOME/.config/hypr/settings.json" 2>/dev/null)"
  gov_start
  # the game's CPU scheduler (2026-12-24, CachyOS's gaming profile): scx_lavd while it lasts, when installed
  [[ "$(jq -r '.power.game_sched // "lavd"' "$HOME/.config/hypr/settings.json" 2>/dev/null)" == off ]] || fan sched-game
  apply
  notify "Game mode${game:+ · $game}" "$what · fans as needed · limits ${lim:-CPU 90 °C · GPU 83 °C} · do not disturb${game:+ · off when it closes}"
  sleep 0.3; set_dnd 1   # after the notice, so it shows
}

off() {
  [[ -f "$STATE" ]] || return
  local profile prev_dnd _style _how _game
  IFS=$'\t' read -r profile prev_dnd _style _how _game < "$STATE"
  rm -f "$STATE"
  gov_stop
  fan sched-off
  powerprofilesctl set "${profile:-balanced}" 2>/dev/null
  fan auto
  apply
  set_dnd "${prev_dnd:-0}"
  "$HOME/.config/hypr/scripts/sound.sh" game-off
  notify "Game mode off" "Profile: ${profile:-balanced}"
}

case "${1:-toggle}" in
  toggle)   if [[ -f "$STATE" ]]; then off; else on manual; fi; bar ;;
  on)       on manual; bar ;;
  off)      off; bar ;;
  auto-on)  on auto "${2:-}" "${3:-}"; bar ;;
  auto-off) [[ "$(cut -f4 "$STATE" 2>/dev/null)" == auto ]] && { off; bar; } ;;   # never one you turned on
  status)   [[ -f "$STATE" ]] && { [[ "$(cut -f3 "$STATE")" == cool ]] && echo cool || echo on; } || echo off ;;
  governor) cat "${XDG_RUNTIME_DIR:-/tmp}/game-governor.json" 2>/dev/null || echo '{}' ;;   # live state (JSON)
  *) echo "usage: $0 [toggle|on|off|status|governor|auto-on NAME [STYLE]|auto-off]" >&2; exit 1 ;;
esac
