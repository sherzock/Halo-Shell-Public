#!/usr/bin/env bash
# Panic key (Super+Escape): everything dark with one key.
#   - mutes every microphone
#   - unplugs the webcam from the USB bus (even if an app is using it; hypr-privacy-helper)
#   - empties the clipboard and its history (cliphist), and the shelf
#   - hides the desktop notes
#   - locks the screen
#   panic.sh [go | clear | status]   clear = "All clear" (privacy menu): mic, camera and notes as before
# State while it lasts: $XDG_RUNTIME_DIR/hypr-panic (JSON with what was muted).
set -uo pipefail
FLAG="${XDG_RUNTIME_DIR:-/tmp}/hypr-panic"
HELPER=/usr/local/bin/hypr-privacy-helper
notify() { notify-send -a "Panic" -h boolean:suppress-sound:true -h string:x-canonical-private-synchronous:panic "$@" || true; }

go() {
    setsid -f "$HOME/.config/hypr/scripts/screen-fx.sh" glitch 380 >/dev/null 2>&1   # glitch while everything goes off
    # Microphones that weren't muted already (to give them back as they were)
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
    # It stays in the notification centre: it's the first thing seen after unlocking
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
