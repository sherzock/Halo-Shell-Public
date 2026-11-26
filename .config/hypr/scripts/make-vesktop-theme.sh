#!/usr/bin/env bash
# Genera el tema "hypr" de Vesktop (~/.config/vesktop/themes/hypr.theme.css) con la paleta
# del tema activo (~/.config/hypr/theme/vesktop.css). Lo llama apply-theme.sh; Vesktop
# recarga el tema solo al cambiar el fichero.
# Colores: DiscordRecolor (los quiere como "r,g,b": aquí se quita el rgb() de la paleta, que
# lo lleva para que make-wall-theme.py los retiña). Forma: Tamzen en todo, nada redondeado.
set -euo pipefail

palette="$HOME/.config/hypr/theme/vesktop.css"
out="$HOME/.config/vesktop/themes/hypr.theme.css"
[[ -f $palette && -d ${out%/*} ]] || exit 0

{
cat <<'EOF'
/**
 * @name hypr
 * @description Colores del tema activo de Hyprland (generado por ~/.config/hypr/scripts/make-vesktop-theme.sh: no editar aquí)
 * @author halo
 * @version 1.0.0
*/

@import url('https://mwittrien.github.io/BetterDiscordAddons/Themes/DiscordRecolor/DiscordRecolor.css');

EOF
grep -v '^/\*' "$palette" | sed 's/rgb(\([^)]*\))/\1/'
cat <<'EOF'

:root {
  --font: Tamzen;
  --settingsicons: 1;
  --font-primary: Tamzen, monospace;
  --font-display: Tamzen, monospace;
  --font-headline: Tamzen, monospace;
  --font-code: Tamzen, monospace;
}

/* Forma del rice: nada redondeado, sin sombras */
*, *::before, *::after {
  font-family: Tamzen, monospace !important;
  border-radius: 0 !important;
  box-shadow: none !important;
}
/* Los avatares son máscaras SVG redondas: cuadrados como todo lo demás */
foreignObject[mask] { mask: none !important; }
EOF
} > "$out.tmp"
mv -f "$out.tmp" "$out"
