#!/usr/bin/env bash
# Focus mode (Super+D, the bar's "FOCUS", the clock menu's shortcuts or the pomodoro).
#   On:  do-not-disturb and, through hyprland.lua (focus_mode()), unfocused windows are dimmed.
#   Off: do-not-disturb goes back to what it was, and a notice with the summary (time and pomodoros).
# The pomodoro (timer.sh) turns it on for each work phase and "sets it aside" during breaks
# (no dimming, no do-not-disturb). If you turned it on by hand, stopping the pomodoro doesn't turn it off.
# State in $XDG_RUNTIME_DIR/focus-mode (JSON, doesn't survive a reboot):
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
apply()   { hyprctl eval 'apply_settings()' >/dev/null 2>&1; }   # no reload: doesn't wake the NVIDIA GPU
bar()     { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }
dur() {   # 4500 → "1h 15m"
    local s=$1 h m; h=$((s / 3600)); m=$((s % 3600 / 60))
    if (( h > 0 )); then echo "${h}h ${m}m"; else echo "${m}m"; fi
}

on() {   # on SOURCE
    local src="${1:-manual}"
    if [[ -f "$STATE" ]]; then
        # already on: if it's the return from a break, resumes
        [[ "$(get .break)" == true ]] && work
        return
    fi
    jq -cn --arg src "$src" --argjson t "$(now)" --argjson dnd "$(dnd)" \
        '{source: $src, start: $t, work_start: $t, worked: 0, rounds: 0, break: false, dnd: $dnd}' > "$STATE"
    apply
    notify "Focus mode on" "Inactive windows dimmed · Do not disturb"
    sleep 0.3; set_dnd 1   # after the notice, so it shows
}

off() {   # off [pomodoro]: from the pomodoro it only turns off if the pomodoro turned it on
    [[ -f "$STATE" ]] || return
    [[ "${1:-}" == pomodoro && "$(get .source)" != pomodoro ]] && return
    local worked rounds prev start total
    worked=$(get .worked); rounds=$(get .rounds); prev=$(get .dnd); start=$(get .start)
    [[ "$(get .break)" == false ]] && worked=$(( worked + $(now) - $(get .work_start) ))
    total=$(( $(now) - start ))
    rm -f "$STATE"
    apply
    set_dnd "${prev:-0}"
    local body
    body="$(dur "$worked") focused"
    (( rounds > 0 )) && body+=" · $rounds pomodoro$( (( rounds > 1 )) && echo s)"
    (( total - worked > 60 )) && body+=" · $(dur $(( total - worked ))) on breaks"
    notify "Focus session done" "$body"
}

brk() {   # pomodoro break: counts the round, removes the dimming and do-not-disturb
    [[ -f "$STATE" && "$(get .break)" == false ]] || return
    put --argjson t "$(now)" '.worked += ($t - .work_start) | .rounds += 1 | .break = true'
    apply
    set_dnd "$(get .dnd)"
}

work() {   # return from the break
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
