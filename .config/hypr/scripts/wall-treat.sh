#!/usr/bin/env bash
# wall-treat.sh FILE → imprime la ruta del fondo "tratado" que se pinta en el escritorio (2026-11-12):
#   - el 40 % de arriba oscurecido (la barra se lee sobre casi negro, no sobre focos quemados)
#   - viñeta suave en las esquinas y medios tonos un poco más densos
#   - grano fino, como una foto impresa
# Opcional: settings.json → wallpaper.mono: true = además en escala de grises (desactivado por defecto),
# para que cualquier fondo case con la interfaz monocroma.
# Solo en modo oscuro (en el claro devuelve FILE tal cual) y si settings.json → wallpaper.treat
# no es false. Se cachea por ruta + fecha + receta en ~/.cache/wallpaper-treated; el original
# sigue siendo el que se guarda y del que salen colores, bloqueo y SDDM (scripts/wallpaper.sh).
set -uo pipefail
src="${1:?uso: wall-treat.sh FILE}"
BASE="$HOME/.config/hypr"
RECIPE=1   # súbelo al cambiar la receta para regenerar la caché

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
  # caché acotada: los 12 más recientes
  ls -1t "$dir"/*.jpg 2>/dev/null | tail -n +13 | xargs -r rm -f
  echo "$out"
else
  rm -f "$tmp"; echo "$src"
fi
