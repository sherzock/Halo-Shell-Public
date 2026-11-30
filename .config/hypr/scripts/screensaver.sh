#!/usr/bin/env bash
# Screensaver with the spinning X (~/.config/quickshell/screensaver).
#   screensaver.sh start     opens it (hypridle: the idle.screensaver listener, see settings-backend.sh)
#   screensaver.sh stop      closes it with a fade (hypridle on-resume)
#   screensaver.sh preview   opens it now; closes on mouse move or a key press
# Doesn't open with the screen locked or in game mode.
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
