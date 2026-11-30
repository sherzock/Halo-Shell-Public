#!/usr/bin/env bash
# Screen effects with Hyprland's screen_shader (set and removed with hyprctl eval, no reload,
# which would wake the NVIDIA GPU). It never stays on: it always goes back to "" at the end.
#   screen-fx.sh glitch [ms]     short glitch (ghost mode, panic key). 420 ms by default
#   screen-fx.sh onebit [s]      1-bit screen in the theme's colours (the launcher's Konami code). 30 s
#   screen-fx.sh off             removes any effect
# Shaders: ~/.config/hypr/shaders/*.frag.in → $XDG_RUNTIME_DIR/hypr-fx/*.frag
# Does nothing in game mode.
set -uo pipefail
SRC="$HOME/.config/hypr/shaders"
OUT="${XDG_RUNTIME_DIR:-/tmp}/hypr-fx"
LOCK="$OUT/lock"
mkdir -p "$OUT"

[[ -f "${XDG_RUNTIME_DIR:-/tmp}/game-mode" && "${1:-}" != off ]] && exit 0

shader() { hyprctl eval "hl.config({decoration={screen_shader='$1'}})" >/dev/null 2>&1; }

# "#AARRGGBB" or "#RRGGBB" → "vec3(r, g, b)"
vec3() {
    local h="${1#\#}"; [[ ${#h} -eq 8 ]] && h="${h:2}"
    awk -v r=$((16#${h:0:2})) -v g=$((16#${h:2:2})) -v b=$((16#${h:4:2})) 'BEGIN{printf "vec3(%.4f, %.4f, %.4f)", r/255, g/255, b/255}'
}
lum() { local h="${1#\#}"; [[ ${#h} -eq 8 ]] && h="${h:2}"; echo $(( 299*16#${h:0:2} + 587*16#${h:2:2} + 114*16#${h:4:2} )); }

glitch() {
    local ms="${1:-420}" i
    for i in 1 2 3; do
        sed "s/@SEED@/$i.0/" "$SRC/glitch.frag.in" > "$OUT/glitch$i.frag"
    done
    # three different "frames" alternated, so it shakes
    local step; step=$(awk -v m="$ms" 'BEGIN{printf "%.3f", m/6000}')
    for i in 1 2 3 2 1 3; do shader "$OUT/glitch$i.frag"; sleep "$step" 9>&-; done
    shader ""
}

onebit() {
    local secs="${1:-30}" pal="$HOME/.config/hypr/theme/quickshell.json" bg fg ink paper
    bg=$(jq -r '.bg // "#111A25"' "$pal" 2>/dev/null); fg=$(jq -r '.fg // "#D3E0EE"' "$pal" 2>/dev/null)
    if (( $(lum "$bg") < $(lum "$fg") )); then ink=$bg; paper=$fg; else ink=$fg; paper=$bg; fi
    sed -e "s/@INK@/$(vec3 "$ink")/" -e "s/@PAPER@/$(vec3 "$paper")/" "$SRC/onebit.frag.in" > "$OUT/onebit.frag"
    shader "$OUT/onebit.frag"
    notify-send -a "1-bit" -h boolean:suppress-sound:true -t 3000 "1-BIT MODE" "$secs seconds of 1984" 9>&- 2>/dev/null || true
    sleep "$secs" 9>&- & nap=$!   # in the background + wait: that way a kill (TERM) removes the effect at once
    wait "$nap"
    shader ""
}

case "${1:-}" in
  glitch|onebit)
    # one at a time: if one is already running, this one does nothing (and never leaves the shader on).
    # Children (sleep, notify-send) don't inherit the lock's fd 9.
    exec 9>"$LOCK"
    flock -n 9 || exit 0
    nap=""
    trap '[[ -n $nap ]] && kill "$nap" 2>/dev/null; shader ""' EXIT
    trap 'exit 0' INT TERM
    "$1" "${2:-}" ;;
  off) shader "" ;;
  *) echo "uso: $0 glitch [ms] | onebit [s] | off" >&2; exit 1 ;;
esac
