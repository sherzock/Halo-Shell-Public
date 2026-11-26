#!/usr/bin/env bash
# Salvapantallas con la X girando (~/.config/quickshell/screensaver).
#   screensaver.sh start     lo abre (hypridle: listener idle.screensaver, ver settings-backend.sh)
#   screensaver.sh stop      lo cierra con un fundido (hypridle on-resume)
#   screensaver.sh preview   lo abre ya; se cierra al mover el ratón o pulsar una tecla
# No se abre con la pantalla bloqueada ni en modo juego.
set -uo pipefail
running() { pgrep -f '[q]uickshell -n -c screensaver$' >/dev/null; }

case "${1:-start}" in
  start|preview)
    running && exit 0
    pidof hyprlock >/dev/null && exit 0
    [[ "$1" == start && -f "${XDG_RUNTIME_DIR:-/tmp}/game-mode" ]] && exit 0
    setsid -f quickshell -n -c screensaver >/dev/null 2>&1 ;;
  stop)
    running || exit 0
    quickshell ipc -c screensaver call saver dismiss >/dev/null 2>&1
    sleep 0.6
    pkill -f '[q]uickshell -n -c screensaver$' 2>/dev/null || true ;;
  *) echo "uso: $0 start|stop|preview" >&2; exit 1 ;;
esac
exit 0
