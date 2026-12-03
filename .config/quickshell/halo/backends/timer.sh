#!/usr/bin/env bash
# Timer and pomodoro of the clock menu (~/.config/quickshell/calendar-menu); the bar
# shows what's left while it runs. It keeps going with the menu closed: the notice comes from a
# transient systemd timer (hypr-timer), by wall-clock time (fires on resume from suspend).
#   timer.sh start SECONDS [LABEL]       countdown
#   timer.sh pomodoro                    25 min work / 5 rest (15 every 4), in a loop
#   timer.sh pause | resume | stop | add SECONDS
#   timer.sh status                      JSON: {active, paused, end, left, total, label, mode, round}
#   timer.sh done                        (called by the systemd timer)
# State in $XDG_RUNTIME_DIR/hypr-timer.json (doesn't survive a reboot).
set -uo pipefail
STATE="${XDG_RUNTIME_DIR:-/tmp}/hypr-timer.json"
UNIT=hypr-timer
SELF="$(readlink -f "$0")"
WORK=1500; BREAK=300; LONG=900

now() { date +%s; }
get() { jq -r "$1" "$STATE" 2>/dev/null; }
write() { local tmp="$STATE.tmp"; jq -cn "$@" > "$tmp" && mv -f "$tmp" "$STATE"; }
# Focus mode (focus-mode.sh): turns on with the pomodoro, steps aside during breaks and turns off when
# it's stopped (if you had turned it on by hand before, it stays).
focus() { "$HOME/.config/quickshell/halo/backends/focus-mode.sh" "$@" >/dev/null 2>&1 || true; }
was_pomodoro() { [[ "$(get .mode)" == pomodoro ]]; }
refresh_bar() { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }
notify() { notify-send -a "Timer" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:hypr-timer" "$@" || true; }
# Each phase uses its own unit (hypr-timer-EPOCH): "done" schedules the next one from inside the
# previous one's service, and with the same name it would stop itself (no sound, no new phase).
# Only pending .timer units are stopped, never the service that is notifying.
unschedule() {   # separately: if one doesn't exist, systemctl stops none
    systemctl --user stop "$UNIT-*.timer" >/dev/null 2>&1 || true
    systemctl --user stop "$UNIT.timer" >/dev/null 2>&1 || true   # nombre antiguo
}
schedule() {   # schedule EPOCH
    unschedule
    systemd-run --user --quiet --unit="$UNIT-$1" --collect --timer-property=AccuracySec=1s \
        --on-calendar="$(date -d "@$1" '+%Y-%m-%d %H:%M:%S')" "$SELF" "done"
}
# start_phase SECONDS LABEL MODE ROUND
start_phase() {
    local end=$(( $(now) + $1 ))
    write --argjson end "$end" --argjson total "$1" --arg label "$2" --arg mode "$3" --argjson round "$4" \
        '{end: $end, total: $total, label: $label, mode: $mode, round: $round, paused: null}'
    schedule "$end"
    refresh_bar
}

case "${1:-status}" in
  start)
    secs="${2:?segundos}"; (( secs > 0 )) || exit 1
    was_pomodoro && focus off pomodoro
    start_phase "$secs" "${3:-Timer}" timer 0 ;;
  pomodoro)
    start_phase $WORK "Focus" pomodoro 1
    focus on pomodoro ;;
  add)
    [[ -f "$STATE" ]] || exit 1
    if [[ "$(get '.paused')" != null ]]; then
        write --argjson s "$2" --slurpfile st "$STATE" '$st[0] | .paused += $s | .total += $s'
    else
        end=$(( $(get .end) + $2 )); (( end > $(now) )) || exit 1
        write --argjson s "$2" --slurpfile st "$STATE" '$st[0] | .end += $s | .total += $s'
        schedule "$end"
    fi
    refresh_bar ;;
  pause)
    [[ -f "$STATE" && "$(get '.paused')" == null ]] || exit 0
    unschedule
    left=$(( $(get .end) - $(now) )); (( left < 0 )) && left=0
    write --argjson left "$left" --slurpfile st "$STATE" '$st[0] | .paused = $left'
    refresh_bar ;;
  resume)
    [[ -f "$STATE" && "$(get '.paused')" != null ]] || exit 0
    end=$(( $(now) + $(get .paused) ))
    write --argjson end "$end" --slurpfile st "$STATE" '$st[0] | .end = $end | .paused = null'
    schedule "$end"
    refresh_bar ;;
  stop)
    was_pomodoro && focus off pomodoro
    unschedule; rm -f "$STATE"; refresh_bar ;;
  done)
    [[ -f "$STATE" ]] || exit 0
    mode="$(get .mode)"; label="$(get .label)"; round="$(get .round)"
    # Y2K sound (scripts/sound.sh): end of work / end of break / plain timer
    if [[ "$mode" == pomodoro ]]; then [[ "$label" == Focus ]] && s=focus-done || s=break-done; else s=timer-done; fi
    "$HOME/.config/hypr/scripts/sound.sh" "$s"
    if [[ "$mode" == pomodoro ]]; then
        if [[ "$label" == Focus ]]; then
            if (( round % 4 == 0 )); then next=$LONG; else next=$BREAK; fi
            focus break   # before the notice: without do-not-disturb, so it shows
            notify -u critical "Break time" "Round $round done · $((next / 60)) min break"
            start_phase $next "Break" pomodoro "$round"
        else
            notify -u critical "Back to focus" "Round $((round + 1)) · 25 min"
            start_phase $WORK "Focus" pomodoro $((round + 1))
            sleep 0.3; focus work
        fi
    else
        notify -u critical "$label" "Time's up"
        rm -f "$STATE"; refresh_bar
    fi ;;
  status)
    if [[ -f "$STATE" ]]; then
        jq -c --argjson now "$(now)" '{active: true, paused: (.paused != null), end, total, label, mode, round,
            left: (if .paused != null then .paused else ([.end - $now, 0] | max) end)}' "$STATE"
    else
        echo '{"active": false}'
    fi ;;
  *) echo "uso: timer.sh start S [ETIQUETA] | pomodoro | pause | resume | stop | add S | status" >&2; exit 1 ;;
esac
