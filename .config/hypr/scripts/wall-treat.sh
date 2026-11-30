#!/usr/bin/env bash
# wall-treat.sh FILE → prints the path of the "treated" wallpaper drawn on the desktop (2026-11-12):
#   - the top 40 % darkened (the bar reads over near-black, not over blown-out highlights)
#   - a soft vignette in the corners and slightly denser mid-tones
#   - fine grain, like a printed photo
# Optional: settings.json → wallpaper.mono: true = also in greyscale (off by default),
# so any wallpaper matches the monochrome interface.
# Only in dark mode (in light it returns FILE as it is) and if settings.json → wallpaper.treat
# isn't false. Cached by path + date + recipe in ~/.cache/wallpaper-treated; the original
# is still the one saved and the one colours, lock and SDDM come from (scripts/wallpaper.sh).
set -uo pipefail
src="${1:?uso: wall-treat.sh FILE}"
BASE="$HOME/.config/hypr"
RECIPE=1   # bump it when the recipe changes, to rebuild the cache

t="$(cat "$BASE/.current_theme" 2>/dev/null || echo dark)"
[[ "$t" == *light ]] && { echo "$src"; exit 0; }
[[ "$(jq -r '.wallpaper.treat // true' "$BASE/settings.json" 2>/dev/null)" == false ]] && { echo "$src"; exit 0; }

mono="$(jq -r '.wallpaper.mono // false' "$BASE/settings.json" 2>/dev/null)"
gray=(); [[ "$mono" == true ]] && gray=(-colorspace gray -colorspace sRGB)

dir="${XDG_CACHE_HOME:-$HOME/.cache}/wallpaper-treated"
mkdir -p "$dir"
key="$(printf '%s %s %s' "$(readlink -f "$src")" "$(stat -c %Y "$src" 2>/dev/null)" "$RECIPE$mono" | md5sum | cut -c1-16)"
out="$dir/$key.jpg"
[[ -s "$out" ]] && { echo "$out"; exit 0; }

read -r w h < <(magick identify -format "%w %h\n" "${src}[0]" 2>/dev/null) || { echo "$src"; exit 0; }
tmp="$out.tmp.jpg"
if magick "${src}[0]" -colorspace sRGB "${gray[@]}" \
     \( -size "${w}x$((h * 40 / 100))" gradient:'rgba(0,0,0,0.62)-rgba(0,0,0,0)' -background none -extent "${w}x${h}" \) -composite \
     \( -size "${w}x${h}" radial-gradient:'rgba(0,0,0,0)-rgba(0,0,0,0.45)' \) -composite \
     -level 0%,100%,0.92 \
     \( -size "${w}x${h}" xc:gray50 +noise Gaussian -colorspace gray -blur 0x0.6 -evaluate multiply 0.5 -evaluate add 25% \) \
     -compose overlay -define compose:args=12 -composite \
     -quality 94 "$tmp" 2>/dev/null && mv "$tmp" "$out"; then
  # bounded cache: the 12 most recent
  ls -1t "$dir"/*.jpg 2>/dev/null | tail -n +13 | xargs -r rm -f
  echo "$out"
else
  rm -f "$tmp"; echo "$src"
fi
