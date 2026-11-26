#!/usr/bin/env bash
# Tecla de pánico (Super+Escape): todo a oscuras con una tecla.
#   - silencia todos los micrófonos
#   - desconecta la webcam del bus USB (aunque una app la esté usando; hypr-privacy-helper)
#   - vacía el portapapeles y su historial (cliphist), y la balda
#   - oculta las notas del escritorio
#   - bloquea la pantalla
#   panic.sh [go | clear | status]   clear = "All clear" (menú de privacidad): micro, cámara y notas como antes
# Estado mientras dura: $XDG_RUNTIME_DIR/hypr-panic (JSON con lo que se silenció).
set -uo pipefail
FLAG="${XDG_RUNTIME_DIR:-/tmp}/hypr-panic"
HELPER=/usr/local/bin/hypr-privacy-helper
notify() { notify-send -a "Panic" -h boolean:suppress-sound:true -h string:x-canonical-private-synchronous:panic "$@" || true; }

go() {
    setsid -f "$HOME/.config/hypr/scripts/screen-fx.sh" glitch 380 >/dev/null 2>&1   # glitch mientras se apaga todo
    # Micrófonos que no estaban ya silenciados (para devolverlos tal cual)
    local muted=() src cam=false
    while read -r src; do
        [[ -z "$src" || "$src" == *.monitor ]] && continue
        [[ "$(pactl get-source-mute "$src" 2>/dev/null)" == *yes ]] && continue
        pactl set-source-mute "$src" 1 && muted+=("$src")
    done < <(pactl list short sources | cut -f2)
    if [[ -x $HELPER ]] && sudo -n "$HELPER" cam off >/dev/null 2>&1; then cam=true; fi
    wl-copy --clear 2>/dev/null; wl-copy --primary --clear 2>/dev/null
    cliphist wipe 2>/dev/null
    quickshell ipc -c halo call shelf clear >/dev/null 2>&1
    quickshell ipc -c halo call desktop hideNotes true >/dev/null 2>&1
    printf '%s\n' "${muted[@]}" | jq -R . | jq -sc --argjson c "$cam" --argjson t "$(date +%s)" \
        '{t: $t, muted: map(select(. != "")), cam: $c}' > "$FLAG"
    quickshell ipc -c halo call bar refresh >/dev/null 2>&1
    # Se queda en el centro de notificaciones: es lo primero que se ve al desbloquear
    notify "PANIC MODE" "Mic muted · camera $($cam && echo unplugged || echo "not touched (needs privacy-root-setup.sh)") · clipboard, history and shelf wiped.
Super+O → All clear"
    "$HOME/.config/hypr/scripts/lock.sh"
}

clear() {
    [[ -f "$FLAG" ]] || return 0
    local src
    while read -r src; do [[ -n "$src" ]] && pactl set-source-mute "$src" 0; done < <(jq -r '.muted[]' "$FLAG")
    [[ "$(jq -r .cam "$FLAG")" == true ]] && sudo -n "$HELPER" cam on >/dev/null 2>&1
    quickshell ipc -c halo call desktop hideNotes false >/dev/null 2>&1
    rm -f "$FLAG"
    quickshell ipc -c halo call bar refresh >/dev/null 2>&1
    notify "All clear" "Mic and camera are back"
}

case "${1:-go}" in
  go)     go ;;
  clear)  clear ;;
  status) jq -c . "$FLAG" 2>/dev/null || echo null ;;
  *) echo "uso: $0 [go | clear | status]" >&2; exit 1 ;;
esac
