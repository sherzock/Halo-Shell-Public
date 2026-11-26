#!/usr/bin/env bash
# rice-video.sh — vídeo de demostración para r/unixporn: recorrido guionizado por todo el rice.
# Empieza con el panel de bienvenida, enseña la letra en el escritorio, la isla dinámica, el
# lanzador, cada panel (en el de música recorre los presets del ecualizador, con audio),
# terminales + Alt+Tab + vista general, y pasa a tema claro para abrir y cerrar terminales.
# Pon música antes (para la letra y la isla). No toques nada mientras graba (~2 min).
# Sale en ~/Vídeos/Rice/AAAA-MM-DD/demo.mp4 (+ demo-small.mp4 para subir, + demo.gif para el README).
# Agenda con eventos de ejemplo (HYPR_DEMO, agenda-backend.py), sin puntero, en un workspace vacío;
# al terminar vuelve al tema y workspace de antes.
set -uo pipefail
export HYPR_DEMO=1

S="$HOME/.config/waybar/scripts"
H="$HOME/.config/hypr"
OUT="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/Rice/$(date +%F)"
mkdir -p "$OUT"

orig_theme=$(cat "$H/.current_theme" 2>/dev/null || echo dark)
mode=${orig_theme#wall-}; wall=""; [[ $orig_theme == wall-* ]] && wall="wall-"
dark_theme="${wall}dark"; light_theme="${wall}light"

disp() { hyprctl dispatch "$1" >/dev/null; }
island() { quickshell ipc -c rice call island demo "$1" >/dev/null 2>&1; }
close_panels() {
    "$HOME/.config/waybar/scripts/close-menus.sh"
    quickshell ipc -c rice call launcher close >/dev/null 2>&1
    sleep 0.7
}
panel() { "$@" >/dev/null 2>&1 & }          # abre un panel sin esperar
type_slow() { wtype -d 70 "$1"; }

orig_ws=$(hyprctl activeworkspace -j | jq .id)
used=$(hyprctl workspaces -j | jq '.[] | select(.windows > 0) | .id')
ws=""; for i in {1..10}; do grep -qx "$i" <<<"$used" || { ws=$i; break; }; done
[[ -n $ws ]] || { echo "No hay ningún workspace vacío (1-10)"; exit 1; }

EQ="$S/eq-backend.sh"
eq_orig=$("$EQ" state | jq -c '{on, preset, gains}')
eq_restore() {   # deja el ecualizador como estaba (preset, o banda a banda si era Custom; y on/off)
    local preset on
    preset=$(jq -r .preset <<<"$eq_orig"); on=$(jq -r .on <<<"$eq_orig")
    if [[ $preset != Custom ]] && "$EQ" state | jq -e --arg p "$preset" '.presets | has($p)' >/dev/null; then
        "$EQ" preset "$preset" >/dev/null
    else
        for i in {0..9}; do "$EQ" band "$i" "$(jq -r ".gains[$i]" <<<"$eq_orig")" >/dev/null; done
    fi
    [[ $on == true ]] || "$EQ" off >/dev/null
}

pids=""; rec=""; restored=false
restore() {   # deja el escritorio como estaba (antes de codificar, que tarda)
    $restored && return; restored=true
    [[ -n ${guard:-} ]] && kill "$guard" 2>/dev/null
    close_panels
    island off
    [[ -n $pids ]] && kill $pids 2>/dev/null
    [[ -n $rec ]] && kill -INT "$rec" 2>/dev/null && wait "$rec" 2>/dev/null
    eq_restore
    zoom 1
    hyprctl eval 'hl.config({cursor={invisible=false}})' >/dev/null
    [[ $(cat "$H/.current_theme" 2>/dev/null) == "$orig_theme" ]] || "$H/scripts/apply-theme.sh" "$orig_theme" >/dev/null 2>&1
    disp "hl.dsp.focus({workspace=$orig_ws})"
}
trap restore EXIT

# Sin puntero; cambiar de tema recarga la config de Hyprland y lo devuelve, así que se repite
# Esconde el scratchpad (Super+X, workspace especial) si está a la vista: no debe salir en el vídeo
hide_special() {
    local sp
    sp=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .specialWorkspace.name')
    [[ -n $sp ]] && disp "hl.dsp.workspace.toggle_special(\"${sp#special:}\")" && sleep 0.6
}
zoom() { hyprctl eval "hl.config({cursor={zoom_factor=$1}})" >/dev/null; }
hide_cursor() { hyprctl eval 'hl.config({cursor={invisible=true}})' >/dev/null; }
set_theme() {   # cambia de tema y espera a que recarguen barra, kitty, gtk...
    [[ $(cat "$H/.current_theme" 2>/dev/null) == "$1" ]] && return
    "$H/scripts/apply-theme.sh" "$1" >/dev/null 2>&1; sleep 3
}
terminals() {
    kitty --class rice-shot >/dev/null 2>&1 & pids+=" $!"; sleep 0.9   # el .zshrc ya saca fastfetch
    kitty --class rice-shot nvim "$H/hyprland.lua" >/dev/null 2>&1 & pids+=" $!"; sleep 0.9
    kitty --class rice-shot btop >/dev/null 2>&1 & pids+=" $!"; sleep 2.5
}
close_terminals() { kill $pids 2>/dev/null; pids=""; sleep 1; }

# --- Preparación (fuera de cámara) ---
close_panels
hide_special
set_theme "$dark_theme"
disp "hl.dsp.focus({workspace=$ws})"
hide_special
hide_cursor
quickshell ipc -c rice call notif clear >/dev/null 2>&1
sleep 1.5

# Vigilante: si algo (p. ej. un aviso de la terminal del scratchpad) lo saca durante la grabación,
# se vuelve a esconder al momento
( while :; do
    sp=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .specialWorkspace.name')
    [[ -n $sp ]] && hyprctl dispatch "hl.dsp.workspace.toggle_special(\"${sp#special:}\")" >/dev/null
    sleep 0.1
  done ) &
guard=$!

gpu-screen-recorder -w screen -f 60 -a default_output -fallback-cpu-encoding yes -o "$OUT/demo.mp4" >/dev/null 2>&1 &
rec=$!; sleep 1.5

# --- 1. Bienvenida: el panel de inicio con la X girando ---
panel "$S/qs-menu.sh" welcome-menu center; sleep 6; close_panels

# --- 2. Escritorio: reloj + letra sincronizada de lo que suena ---
sleep 4

# --- 3. Isla dinámica de la barra: zoom hacia el centro de la barra (el zoom sigue al puntero
#        invisible), si no apenas se ve en el vídeo ---
read -r cx cy < <(hyprctl monitors -j | jq -r '.[] | select(.focused) | "\(.x + (.width / .scale / 2 | floor)) \(.y + 12)"')
disp "hl.dsp.cursor.move({x=$cx, y=$cy})"
zoom 2.4; sleep 1.2
island music;  sleep 4.5
island volume; sleep 2.5
island play;   sleep 2.5
island timer;  sleep 3; island timer      # temporizador junto al reloj (otra vez = quitar)
island rec;    sleep 3; island rec
sleep 0.5; zoom 1; sleep 1.2

# --- 4. Lanzador: apps y calculadora ---
quickshell ipc -c rice call launcher open apps >/dev/null 2>&1; sleep 1.2
type_slow "spot"; sleep 1.5
wtype -M ctrl a -m ctrl -k BackSpace; type_slow "=sqrt(2)*128"; sleep 2.5
close_panels

# --- 5. Paneles ---
panel "$S/music-menu.sh";       sleep 2.5
for p in "Bass Boost" "Treble Boost" Rock Vocal; do "$EQ" preset "$p" >/dev/null; sleep 2.2; done
eq_restore; sleep 1.8; close_panels
panel "$S/calendar-menu.sh";    sleep 4;   close_panels
panel "$S/audio-menu.sh";       sleep 3;   close_panels
panel "$S/battery-menu.sh";     sleep 3;   close_panels
panel "$S/qs-menu.sh" sysmon-menu center; sleep 4; close_panels
panel "$S/settings-menu.sh";    sleep 1.5
for k in 2 3 6 7; do wtype "$k"; sleep 1.3; done; close_panels
panel "$S/qs-menu.sh" keys-menu; sleep 3; close_panels
panel "$S/power-menu.sh";       sleep 2.5; close_panels

# --- 6. Ventanas: mosaico, Alt+Tab y vista general ---
terminals
"$S/window-switcher.sh" >/dev/null 2>&1 & sleep 1.2   # el primero se queda con quickshell: en segundo plano
"$S/window-switcher.sh" >/dev/null 2>&1; sleep 1
"$S/window-switcher.sh" confirm >/dev/null 2>&1; sleep 1.2
panel "$S/qs-menu.sh" overview; sleep 3.5; close_panels
close_terminals

# --- 7. Al tema claro desde el centro de temas (Ctrl+T) ---
panel "$H/scripts/theme-center.sh"; sleep 2.5
wtype -M ctrl t -m ctrl; sleep 1.5
hide_cursor; hide_special; sleep 2.5
close_panels; sleep 1.5

# --- 8. En claro: terminales que se abren y cierran (animaciones) en el workspace vacío ---
disp "hl.dsp.focus({workspace=$ws})"; sleep 1
for n in 1 2 3 4; do kitty --class rice-shot >/dev/null 2>&1 & pids+=" $!"; sleep 1.1; done
sleep 2
for p in $pids; do kill "$p" 2>/dev/null; sleep 0.8; done; pids=""
sleep 1.5

# --- 9. De vuelta a oscuro y fin con el escritorio ---
set_theme "$dark_theme"; hide_cursor; sleep 3

kill -INT "$rec"; wait "$rec" 2>/dev/null; rec=""
restore
echo "Grabado: $OUT/demo.mp4 (codificando versiones ligeras…)"
# Versión para subir (1080p, ~pocos MB/min) y GIF ligero para el README
ffmpeg -loglevel error -y -i "$OUT/demo.mp4" -vf "scale=1728:-2" -c:v libx264 -preset slow -crf 22 -pix_fmt yuv420p -c:a aac -b:a 160k -movflags +faststart "$OUT/demo-small.mp4" \
    && echo "  demo-small.mp4"
ffmpeg -loglevel error -y -i "$OUT/demo.mp4" -t 40 -vf "fps=12,scale=720:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=96[p];[b][p]paletteuse=dither=bayer" "$OUT/demo.gif" \
    && echo "  demo.gif (primeros 40 s)"
