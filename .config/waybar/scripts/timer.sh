#!/usr/bin/env bash
# Temporizador y pomodoro del menú del reloj (~/.config/quickshell/calendar-menu); la barra
# muestra lo que queda mientras corre. Sigue aunque el menú esté cerrado: el aviso lo lanza un
# temporizador transitorio de systemd (hypr-timer), por hora de reloj (salta al volver de suspender).
#   timer.sh start SEGUNDOS [ETIQUETA]   cuenta atrás
#   timer.sh pomodoro                    25 min de trabajo / 5 de descanso (15 cada 4), en bucle
#   timer.sh pause | resume | stop | add SEGUNDOS
#   timer.sh status                      JSON: {active, paused, end, left, total, label, mode, round}
#   timer.sh done                        (lo llama el temporizador de systemd)
# Estado en $XDG_RUNTIME_DIR/hypr-timer.json (no sobrevive a un reinicio).
set -uo pipefail
STATE="${XDG_RUNTIME_DIR:-/tmp}/hypr-timer.json"
UNIT=hypr-timer
SELF="$(readlink -f "$0")"
WORK=1500; BREAK=300; LONG=900

now() { date +%s; }
get() { jq -r "$1" "$STATE" 2>/dev/null; }
write() { local tmp="$STATE.tmp"; jq -cn "$@" > "$tmp" && mv -f "$tmp" "$STATE"; }
# Modo focus (focus-mode.sh): se enciende con el pomodoro, se aparta en los descansos y se apaga al
# pararlo (si lo encendiste a mano antes, se queda).
focus() { "$HOME/.config/waybar/scripts/focus-mode.sh" "$@" >/dev/null 2>&1 || true; }
was_pomodoro() { [[ "$(get .mode)" == pomodoro ]]; }
refresh_bar() { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }
notify() { notify-send -a "Timer" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:hypr-timer" "$@" || true; }
# Cada fase usa su propia unidad (hypr-timer-EPOCH): "done" programa la siguiente desde dentro del
# servicio de la anterior, y si se llamaran igual se pararía a sí mismo (sin sonido ni fase nueva).
# Solo se paran los .timer pendientes, nunca el servicio que está avisando.
unschedule() {   # por separado: si una no existe, systemctl no para ninguna
    systemctl --user stop "$UNIT-*.timer" >/dev/null 2>&1 || true
    systemctl --user stop "$UNIT.timer" >/dev/null 2>&1 || true   # nombre antiguo
}
schedule() {   # schedule EPOCH
    unschedule
    systemd-run --user --quiet --unit="$UNIT-$1" --collect --timer-property=AccuracySec=1s \
        --on-calendar="$(date -d "@$1" '+%Y-%m-%d %H:%M:%S')" "$SELF" done
}
# start_phase SEGUNDOS ETIQUETA MODO RONDA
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
    # Sonido Y2K (scripts/sound.sh): fin del trabajo / fin del descanso / temporizador normal
    if [[ "$mode" == pomodoro ]]; then [[ "$label" == Focus ]] && s=focus-done || s=break-done; else s=timer-done; fi
    "$HOME/.config/hypr/scripts/sound.sh" "$s"
    if [[ "$mode" == pomodoro ]]; then
        if [[ "$label" == Focus ]]; then
            if (( round % 4 == 0 )); then next=$LONG; else next=$BREAK; fi
            focus break   # antes del aviso: sin no molestar, para que se vea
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
