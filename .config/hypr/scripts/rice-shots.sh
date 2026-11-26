#!/usr/bin/env bash
# rice-shots.sh — capturas para el README y r/unixporn, sin montar la escena a mano.
#   rice-shots.sh                 tema actual
#   rice-shots.sh dark light      cada tema que se pase (al final vuelve al que había)
#   rice-shots.sh --video [temas] además graba demo.mp4 + demo.gif de todo el recorrido
# Por tema: escritorio vacío (widget), terminales (fastfetch + nvim + btop) y cada panel.
# Sale en ~/Pictures/rice/AAAA-MM-DD/<tema>-<escena>.png. Usa un workspace vacío y al
# terminar vuelve al workspace y al tema de antes. No toques nada mientras corre (~1 min/tema).
set -uo pipefail
export HYPR_DEMO=1   # agenda con eventos de ejemplo (agenda-backend.py)

S="$HOME/.config/waybar/scripts"
H="$HOME/.config/hypr"
OUT="$HOME/Pictures/rice/$(date +%F)"
mkdir -p "$OUT"

video=false
[[ ${1:-} == --video ]] && { video=true; shift; }
orig_theme=$(cat "$H/.current_theme" 2>/dev/null || echo dark)
themes=("$@"); (( ${#themes[@]} )) || themes=("$orig_theme")

disp() { hyprctl dispatch "$1" >/dev/null; }
shot() { sleep "${2:-1.2}"; grim "$OUT/$theme-$1.png" && echo "  $theme-$1.png"; }
close_panels() {
    "$HOME/.config/waybar/scripts/close-menus.sh"
    quickshell ipc -c rice call launcher close >/dev/null 2>&1
    sleep 0.6
}

orig_ws=$(hyprctl activeworkspace -j | jq .id)
used=$(hyprctl workspaces -j | jq '.[] | select(.windows > 0) | .id')
ws=""; for i in {1..10}; do grep -qx "$i" <<<"$used" || { ws=$i; break; }; done
[[ -n $ws ]] || { echo "No hay ningún workspace vacío (1-10)"; exit 1; }

cleanup() {
    close_panels
    hyprctl eval 'hl.config({cursor={invisible=false}})' >/dev/null
    [[ -n ${pids:-} ]] && kill $pids 2>/dev/null
    [[ -n ${rec:-} ]] && kill -INT "$rec" 2>/dev/null && wait "$rec" 2>/dev/null
    [[ $(cat "$H/.current_theme" 2>/dev/null) == "$orig_theme" ]] || "$H/scripts/apply-theme.sh" "$orig_theme" >/dev/null 2>&1
    disp "hl.dsp.focus({workspace=$orig_ws})"
}
trap cleanup EXIT

disp "hl.dsp.focus({workspace=$ws})"
# Sin el scratchpad (Super+X) encima: la terminal desde la que se lanza suele estar ahí
sp=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .specialWorkspace.name')
[[ -n $sp ]] && disp "hl.dsp.workspace.toggle_special(\"${sp#special:}\")"
hyprctl eval 'hl.config({cursor={invisible=true}})' >/dev/null   # sin puntero en las capturas
quickshell ipc -c rice call notif clear >/dev/null 2>&1   # ni avisos de antes
sleep 0.8
if $video; then
    gpu-screen-recorder -w screen -f 60 -o "$OUT/demo.mp4" >/dev/null 2>&1 &
    rec=$!; sleep 1.5
fi

for theme in "${themes[@]}"; do
    echo "== $theme"
    if [[ $(cat "$H/.current_theme" 2>/dev/null) != "$theme" ]]; then
        "$H/scripts/apply-theme.sh" "$theme" >/dev/null 2>&1 || { echo "  tema '$theme' no válido"; continue; }
        sleep 3   # que terminen de recargar barra, kitty, gtk...
    fi

    shot clean 1.5

    # Paneles (los mismos scripts que los clics de la barra)
    for m in music-menu calendar-menu wifi-menu audio-menu battery-menu power-menu; do
        "$S/$m.sh" >/dev/null 2>&1 & shot "$m"; close_panels
    done
    "$S/qs-menu.sh" sysmon-menu center >/dev/null 2>&1 & shot sysmon 2; close_panels
    "$H/scripts/theme-center.sh" >/dev/null 2>&1 & shot theme-center 1.5; close_panels
    quickshell ipc -c rice call launcher open apps >/dev/null 2>&1; shot launcher; close_panels
    "$S/qs-menu.sh" welcome-menu center >/dev/null 2>&1 & shot welcome 3.5; close_panels   # tras el giro de la X
    "$S/settings-menu.sh" >/dev/null 2>&1 & shot settings 1.5; close_panels
    "$S/qs-menu.sh" keys-menu >/dev/null 2>&1 & shot keys 1.5; close_panels

    # Escena "ocupada": tres terminales en mosaico
    pids=""
    kitty --class rice-shot >/dev/null 2>&1 & pids+=" $!"; sleep 0.8   # el .zshrc ya saca fastfetch
    kitty --class rice-shot nvim "$H/hyprland.lua" >/dev/null 2>&1 & pids+=" $!"; sleep 0.8
    kitty --class rice-shot btop >/dev/null 2>&1 & pids+=" $!"
    shot busy 3
    "$S/qs-menu.sh" overview >/dev/null 2>&1 & shot overview 1.5; close_panels
    kill $pids 2>/dev/null; pids=""; sleep 1

    # Al final, para que el aviso no salga en las demás capturas
    notify-send -a rice "Rice" "Notifications follow the theme too" >/dev/null; shot notification 1
    quickshell ipc -c rice call notif clear >/dev/null 2>&1
done

if $video; then
    kill -INT "$rec"; wait "$rec" 2>/dev/null; rec=""
    # GIF ligero para el README (720 px, 15 fps, paleta propia)
    ffmpeg -loglevel error -y -i "$OUT/demo.mp4" -vf "fps=15,scale=720:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=128[p];[b][p]paletteuse=dither=bayer" "$OUT/demo.gif" \
        && echo "  demo.mp4 + demo.gif"
fi
echo "Listo: $OUT"
