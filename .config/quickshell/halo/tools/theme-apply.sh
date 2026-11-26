#!/usr/bin/env bash
# theme-apply.sh (2026-11-24): the theme centre's APPLY (theme/Themes.qml), in a safe order.
#   theme-apply.sh MODE SRC WALL PALETTE_JSON
#     MODE  dark | light          SRC  halo | wall (accent from the wallpaper)
#     WALL  horizon | /path/img    PALETTE_JSON  {"accent":"#…","glow":"#…"} (used when SRC=wall)
# 1. the image (wallpaper.sh set → awww; it remembers one per mode) — skipped for the HALO horizon
# 2. the apps: tools/apply-theme.sh (phase 8, 2026-11-24) — HALO's palettes for kitty, btop, GTK, Qt, Zen,
#    spicetify, vesktop, mpv, Code …, the accent from the wallpaper when SRC=wall.
# 3. HALO's own state (~/.local/state/halo: theme, palette.json + colours, wallpaper) — every part follows live.
# Prints "step N" lines so the UI can light the apps row as it goes.
set -uo pipefail
mode="${1:?mode}"; src="${2:?src}"; wall="${3:?wall}"; empty="{}"; pal="${4:-$empty}"
H="$HOME/.config/hypr/scripts"; S="$HOME/.local/state/halo"; mkdir -p "$S"
[[ $wall == horizon ]] && src_eff=halo || src_eff="$src"
# the plain mode first: with "wall-*" there, wallpaper.sh set would start the OLD apply-theme in the background,
# and it could re-point ~/.config/hypr/theme at the old wall palette after ours
echo "$mode" > "$HOME/.config/hypr/.current_theme"
echo "step 1"
if [[ $wall != horizon && -f $wall ]]; then bash "$H/wallpaper.sh" set "$wall" >/dev/null 2>&1; fi
echo "step 2"
bash "$(dirname "$(readlink -f "$0")")/apply-theme.sh" "$mode" "$src_eff" "$pal" >/dev/null 2>&1
echo "step 3"
printf %s "$pal" > "$S/palette.json.tmp" && mv "$S/palette.json.tmp" "$S/palette.json"
printf %s "$([[ $src == wall && $wall != horizon ]] && echo wall || echo halo)" > "$S/colours"
printf %s "$mode" > "$S/theme"
printf %s "$wall" > "$S/wallpaper"
echo "done"
