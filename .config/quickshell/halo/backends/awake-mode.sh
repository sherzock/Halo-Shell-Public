#!/usr/bin/env bash
# Awake mode (Super+A, the bar's "AWAKE" or the clock menu's shortcuts): the screen doesn't
# dim, turn off, lock or suspend when idle. Closing the lid does suspend.
# It's a logind "idle" inhibitor (hypridle respects it) inside the transient unit hypr-awake.
#   awake-mode.sh [toggle | on [MINUTES] | off | status]
#   status → JSON {active, until}   (until = end epoch, 0 = indefinite)
set -uo pipefail
UNIT=hypr-awake
UNTIL="${XDG_RUNTIME_DIR:-/tmp}/awake-until"

active() { systemctl --user is-active --quiet "$UNIT.service"; }
notify() { notify-send -a "Awake" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:awake-mode" "$1" "${2:-}" || true; }
bar()    { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }

on() {   # on [MINUTES]
    local mins="${1:-0}" len=infinity
    active && systemctl --user stop "$UNIT.service" 2>/dev/null
    if (( mins > 0 )); then len=$(( mins * 60 )); echo $(( $(date +%s) + len )) > "$UNTIL"; else echo 0 > "$UNTIL"; fi
    # ExecStopPost (2026-11-27): awake-until goes when the unit ends any way (timeout too): the bar reads its presence
    systemd-run --user --quiet --unit="$UNIT" --collect --property=ExecStopPost="/bin/rm -f $UNTIL" \
        systemd-inhibit --what=idle --who="Awake mode" --why="Keep the screen on" --mode=block sleep "$len"
    if (( mins > 0 )); then notify "Awake mode on" "Screen stays on for $mins min"
    else notify "Awake mode on" "Screen won't dim, lock or turn off"; fi
}

off() {
    active || { rm -f "$UNTIL"; return; }
    systemctl --user stop "$UNIT.service" 2>/dev/null
    rm -f "$UNTIL"
    notify "Awake mode off" "Idle timers are back"
}

case "${1:-toggle}" in
  toggle) if active; then off; else on 0; fi; bar ;;
  on)     on "${2:-0}"; bar ;;
  off)    off; bar ;;
  status) if active; then jq -cn --argjson u "$(cat "$UNTIL" 2>/dev/null || echo 0)" '{active: true, until: $u}'
          else echo '{"active": false}'; fi ;;
  *) echo "uso: $0 [toggle | on [MINUTES] | off | status]" >&2; exit 1 ;;
esac
