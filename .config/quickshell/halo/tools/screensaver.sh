#!/usr/bin/env bash
# screensaver.sh (2026-11-24): the HALO screensaver (screensaver/Saver.qml). Same contract as the old
# hypr/scripts/screensaver.sh, so hypridle only needs the path changed at cut-over:
#   screensaver.sh start     open it (hypridle idle listener)   — not while locked, not in game mode
#   screensaver.sh stop      fade it out and end it (hypridle on-resume)
#   screensaver.sh preview   open it now; any key or mouse move ends it
# Desktop snapshot (2026-11-25): start grabs the desktop per output just before the saver covers it
# ($XDG_RUNTIME_DIR/halo-saver-snap-<output>.jpg, 0600, tmpfs). If the session locks while the saver is up,
# lock.sh uses these for "welcome back." instead of grabbing the screen — which would be the saver, and the
# unlock faded into a picture of it. stop removes them.
set -uo pipefail
RUN="${XDG_RUNTIME_DIR:-/tmp}"
snaps() {
    rm -f "$RUN"/halo-saver-snap-*.jpg
    ( umask 077
      for o in $(hyprctl monitors -j 2>/dev/null | jq -r '.[].name'); do
          timeout 2 grim -o "$o" -t jpeg -q 85 "$RUN/halo-saver-snap-$o.jpg" 2>/dev/null &
      done
      wait )
}
QML="$HOME/.config/quickshell/halo/screensaver/shell.qml"
running() { pgrep -f "^quickshell -n -p $QML" >/dev/null; }
locked() { pidof hyprlock >/dev/null || pgrep -f "^quickshell -n -p $HOME/.config/quickshell/halo/lock/shell.qml" >/dev/null || pgrep -f "^quickshell -n -c lock$" >/dev/null; }

case "${1:-start}" in
  start|preview)
    running && exit 0
    locked && exit 0
    [[ $1 == start && -f "${XDG_RUNTIME_DIR:-/tmp}/game-mode" ]] && exit 0
    [[ $1 == start ]] && snaps
    SAVER_PREVIEW=$([[ $1 == preview ]] && echo 1 || echo 0) setsid -f quickshell -n -p "$QML" >/dev/null 2>&1 ;;
  stop)
    rm -f "$RUN"/halo-saver-snap-*.jpg
    running || exit 0
    quickshell ipc -p "$QML" call saver dismiss >/dev/null 2>&1
    sleep 0.6
    pkill -f "^quickshell -n -p $QML" 2>/dev/null || true ;;
  *) echo "usage: $0 start|stop|preview" >&2; exit 1 ;;
esac
exit 0
