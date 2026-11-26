#!/usr/bin/env bash
# Efectos de pantalla con el screen_shader de Hyprland (se pone y se quita con hyprctl eval, sin reload,
# que despertaría la NVIDIA). Nunca se queda puesto: siempre vuelve a "" al acabar.
#   screen-fx.sh glitch [ms]     glitch corto (modo ghost, tecla de pánico). 420 ms por defecto
#   screen-fx.sh onebit [s]      pantalla de 1 bit con los colores del tema (código Konami del launcher). 30 s
#   screen-fx.sh off             quita cualquier efecto
# Shaders: ~/.config/hypr/shaders/*.frag.in → $XDG_RUNTIME_DIR/hypr-fx/*.frag
# No hace nada en modo juego.
set -uo pipefail
SRC="$HOME/.config/hypr/shaders"
OUT="${XDG_RUNTIME_DIR:-/tmp}/hypr-fx"
LOCK="$OUT/lock"
mkdir -p "$OUT"

[[ -f "${XDG_RUNTIME_DIR:-/tmp}/game-mode" && "${1:-}" != off ]] && exit 0

shader() { hyprctl eval "hl.config({decoration={screen_shader='$1'}})" >/dev/null 2>&1; }

# "#AARRGGBB" o "#RRGGBB" → "vec3(r, g, b)"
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
    # tres "fotogramas" distintos alternados, para que tiemble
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
    sleep "$secs" 9>&- & nap=$!   # en segundo plano + wait: así un kill (TERM) quita el efecto al momento
    wait "$nap"
    shader ""
}

case "${1:-}" in
  glitch|onebit)
    # uno cada vez: si ya hay uno en marcha, este no hace nada (y nunca deja el shader puesto).
    # Los hijos (sleep, notify-send) no heredan el fd 9 del candado.
    exec 9>"$LOCK"
    flock -n 9 || exit 0
    nap=""
    trap '[[ -n $nap ]] && kill "$nap" 2>/dev/null; shader ""' EXIT
    trap 'exit 0' INT TERM
    "$1" "${2:-}" ;;
  off) shader "" ;;
  *) echo "uso: $0 glitch [ms] | onebit [s] | off" >&2; exit 1 ;;
esac
