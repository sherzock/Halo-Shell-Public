#!/usr/bin/env bash
# Modo focus (Super+D, "FOCUS" de la barra, accesos rápidos del menú del reloj o el pomodoro).
#   Al entrar: no molestar y, vía hyprland.lua (focus_mode()), las ventanas sin foco se oscurecen.
#   Al salir:  vuelve el no molestar de antes y un aviso con el resumen (tiempo y pomodoros).
# El pomodoro (timer.sh) lo enciende en cada fase de trabajo y lo "aparta" en los descansos
# (sin oscurecer ni no molestar). Si lo encendiste tú a mano, parar el pomodoro no lo apaga.
# Estado en $XDG_RUNTIME_DIR/focus-mode (JSON, no sobrevive a un reinicio):
#   {source: manual|pomodoro, start, work_start, worked, rounds, break, dnd}
#   focus-mode.sh [toggle | on [manual|pomodoro] | off [pomodoro] | break | work | status]
set -uo pipefail
STATE="${XDG_RUNTIME_DIR:-/tmp}/focus-mode"
NOTIF="${XDG_RUNTIME_DIR:-/tmp}/hypr-notifications.json"

now()  { date +%s; }
get()  { jq -r "$1" "$STATE" 2>/dev/null; }
put()  { local tmp="$STATE.tmp"; jq -c "$@" "$STATE" > "$tmp" && mv -f "$tmp" "$STATE"; }
notify() { notify-send -a "Focus" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:focus-mode" "$1" "${2:-}" || true; }
dnd()     { [[ "$(jq -r '.dnd // false' "$NOTIF" 2>/dev/null)" == true ]] && echo 1 || echo 0; }
set_dnd() { [[ "$(dnd)" == "$1" ]] || quickshell ipc -c halo call notif toggleDnd >/dev/null 2>&1; }
apply()   { hyprctl eval 'apply_settings()' >/dev/null 2>&1; }   # sin reload: no despierta la NVIDIA
bar()     { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }
dur() {   # 4500 → "1h 15m"
    local s=$1 h m; h=$((s / 3600)); m=$((s % 3600 / 60))
    if (( h > 0 )); then echo "${h}h ${m}m"; else echo "${m}m"; fi
}

on() {   # on SOURCE
    local src="${1:-manual}"
    if [[ -f "$STATE" ]]; then
        # ya estaba: si es la vuelta del descanso, reanuda
        [[ "$(get .break)" == true ]] && work
        return
    fi
    jq -cn --arg src "$src" --argjson t "$(now)" --argjson dnd "$(dnd)" \
        '{source: $src, start: $t, work_start: $t, worked: 0, rounds: 0, break: false, dnd: $dnd}' > "$STATE"
    apply
    notify "Focus mode on" "Inactive windows dimmed · Do not disturb"
    sleep 0.3; set_dnd 1   # después del aviso, para que se vea
}

off() {   # off [pomodoro]: desde el pomodoro solo apaga si lo encendió él
    [[ -f "$STATE" ]] || return
    [[ "${1:-}" == pomodoro && "$(get .source)" != pomodoro ]] && return
    local worked rounds prev start total
    worked=$(get .worked); rounds=$(get .rounds); prev=$(get .dnd); start=$(get .start)
    [[ "$(get .break)" == false ]] && worked=$(( worked + $(now) - $(get .work_start) ))
    total=$(( $(now) - start ))
    rm -f "$STATE"
    apply
    set_dnd "${prev:-0}"
    local body="$(dur "$worked") focused"
    (( rounds > 0 )) && body+=" · $rounds pomodoro$( (( rounds > 1 )) && echo s)"
    (( total - worked > 60 )) && body+=" · $(dur $(( total - worked ))) on breaks"
    notify "Focus session done" "$body"
}

brk() {   # descanso del pomodoro: cuenta la ronda, quita el oscurecido y el no molestar
    [[ -f "$STATE" && "$(get .break)" == false ]] || return
    put --argjson t "$(now)" '.worked += ($t - .work_start) | .rounds += 1 | .break = true'
    apply
    set_dnd "$(get .dnd)"
}

work() {   # vuelta del descanso
    [[ -f "$STATE" && "$(get .break)" == true ]] || return
    put --argjson t "$(now)" '.work_start = $t | .break = false'
    apply
    set_dnd 1
}

case "${1:-toggle}" in
  toggle) if [[ -f "$STATE" ]]; then off; else on manual; fi; bar ;;
  on)     on "${2:-manual}"; bar ;;
  off)    off "${2:-}"; bar ;;
  break)  brk; bar ;;
  work)   work; bar ;;
  status) if [[ -f "$STATE" ]]; then jq -c '. + {active: true}' "$STATE"; else echo '{"active": false}'; fi ;;
  *) echo "uso: $0 [toggle | on [manual|pomodoro] | off [pomodoro] | break | work | status]" >&2; exit 1 ;;
esac
