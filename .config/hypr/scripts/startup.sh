#!/usr/bin/env bash
# startup.sh [clip] — lo que depende de Settings al entrar (hyprland.lua autostart, 2026-11-14):
#   portapapeles: wl-paste --watch cliphist con el límite clipboard.max (startup.sh clip = solo eso, para
#                 aplicarlo en vivo desde el panel)
#   zona horaria: region.tz_auto → region.py check (avisa si la de la ubicación es otra; cambiarla pide contraseña)
#   sesión:       startup.restore = always → restaura la anterior sin preguntar
#   bienvenida:   startup.welcome (por defecto sí)
S="$HOME/.config/hypr/settings.json"
get() { jq -r "$1" "$S" 2>/dev/null; }

max="$(get '.clipboard.max // 750')"
pkill -f '^wl-paste --watch cliphist'
setsid -f wl-paste --watch cliphist -max-items "$max" store >/dev/null 2>&1
[[ "${1:-}" == clip ]] && exit 0

[[ "$(get '.region.tz_auto // false')" == true ]] && setsid -f "$HOME/.config/hypr/scripts/region.py" check >/dev/null 2>&1

sleep 2   # la barra ya está puesta y session.py rotate ya pasó la sesión a "previous"
[[ "$(get '.startup.restore // "ask"')" == always ]] && setsid -f sh -c 'sleep 2; ~/.config/hypr/scripts/session.py restore' >/dev/null 2>&1
[[ "$(get '.startup.welcome // true')" != false ]] && exec "$HOME/.config/waybar/scripts/qs-menu.sh" welcome-menu center
exit 0
