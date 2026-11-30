#!/usr/bin/env bash
# rice-video.sh — demo video for r/unixporn: a scripted tour of the whole rice.
# It starts with the welcome panel, shows the lyrics on the desktop, the dynamic island, the
# launcher, every panel (in the music one it goes through the equaliser presets, with audio),
# terminals + Alt+Tab + overview, and switches to the light theme to open and close terminals.
# Put some music on first (for the lyrics and the island). Don't touch anything while it records (~2 min).
# Output in ~/Videos/Rice/YYYY-MM-DD/demo.mp4 (+ demo-small.mp4 to upload, + demo.gif for the README).
# Agenda with sample events (HYPR_DEMO, agenda-backend.py), no pointer, on an empty workspace;
# at the end it goes back to the previous theme and workspace.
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
panel() { "$@" >/dev/null 2>&1 & }          # opens a panel without waiting
type_slow() { wtype -d 70 "$1"; }

orig_ws=$(hyprctl activeworkspace -j | jq .id)
used=$(hyprctl workspaces -j | jq '.[] | select(.windows > 0) | .id')
ws=""; for i in {1..10}; do grep -qx "$i" <<<"$used" || { ws=$i; break; }; done
[[ -n $ws ]] || { echo "No empty workspace (1-10)"; exit 1; }

EQ="$S/eq-backend.sh"
eq_orig=$("$EQ" state | jq -c '{on, preset, gains}')
eq_restore() {   # leaves the equaliser as it was (preset, or band by band if it was Custom; and on/off)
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
restore() {   # leaves the desktop as it was (before encoding, which takes a while)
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

# No pointer; changing the theme reloads Hyprland's config and brings it back, so it's repeated
# Hides the scratchpad (Super+X, special workspace) if it's showing: it must not be in the video
hide_special() {
    local sp
    sp=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .specialWorkspace.name')
    [[ -n $sp ]] && disp "hl.dsp.workspace.toggle_special(\"${sp#special:}\")" && sleep 0.6
}
zoom() { hyprctl eval "hl.config({cursor={zoom_factor=$1}})" >/dev/null; }
hide_cursor() { hyprctl eval 'hl.config({cursor={invisible=true}})' >/dev/null; }
set_theme() {   # changes the theme and waits for the bar, kitty, gtk... to reload
    [[ $(cat "$H/.current_theme" 2>/dev/null) == "$1" ]] && return
    "$H/scripts/apply-theme.sh" "$1" >/dev/null 2>&1; sleep 3
}
terminals() {
    kitty --class rice-shot >/dev/null 2>&1 & pids+=" $!"; sleep 0.9   # .zshrc already runs fastfetch
    kitty --class rice-shot nvim "$H/hyprland.lua" >/dev/null 2>&1 & pids+=" $!"; sleep 0.9
    kitty --class rice-shot btop >/dev/null 2>&1 & pids+=" $!"; sleep 2.5
}
close_terminals() { kill $pids 2>/dev/null; pids=""; sleep 1; }

# --- Preparation (off camera) ---
close_panels
hide_special
set_theme "$dark_theme"
disp "hl.dsp.focus({workspace=$ws})"
hide_special
hide_cursor
quickshell ipc -c rice call notif clear >/dev/null 2>&1
sleep 1.5

# Watcher: if something (e.g. a notice from the scratchpad terminal) brings it out during the recording,
# it's hidden again at once
( while :; do
    sp=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .specialWorkspace.name')
    [[ -n $sp ]] && hyprctl dispatch "hl.dsp.workspace.toggle_special(\"${sp#special:}\")" >/dev/null
    sleep 0.1
  done ) &
guard=$!

gpu-screen-recorder -w screen -f 60 -a default_output -fallback-cpu-encoding yes -o "$OUT/demo.mp4" >/dev/null 2>&1 &
rec=$!; sleep 1.5

# --- 1. Welcome: the start panel with the spinning X ---
panel "$S/qs-menu.sh" welcome-menu center; sleep 6; close_panels

# --- 2. Desktop: clock + synced lyrics of what's playing ---
sleep 4

# --- 3. The bar's dynamic island: zoom to the centre of the bar (the zoom follows the invisible
#        pointer), otherwise it barely shows in the video ---
read -r cx cy < <(hyprctl monitors -j | jq -r '.[] | select(.focused) | "\(.x + (.width / .scale / 2 | floor)) \(.y + 12)"')
disp "hl.dsp.cursor.move({x=$cx, y=$cy})"
zoom 2.4; sleep 1.2
island music;  sleep 4.5
island volume; sleep 2.5
island play;   sleep 2.5
island timer;  sleep 3; island timer      # timer next to the clock (again = remove)
island rec;    sleep 3; island rec
sleep 0.5; zoom 1; sleep 1.2

# --- 4. Launcher: apps and calculator ---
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

# --- 6. Windows: tiling, Alt+Tab and overview ---
terminals
"$S/window-switcher.sh" >/dev/null 2>&1 & sleep 1.2   # the first one stays with quickshell: in the background
"$S/window-switcher.sh" >/dev/null 2>&1; sleep 1
"$S/window-switcher.sh" confirm >/dev/null 2>&1; sleep 1.2
panel "$S/qs-menu.sh" overview; sleep 3.5; close_panels
close_terminals

# --- 7. To the light theme from the theme centre (Ctrl+T) ---
panel "$H/scripts/theme-center.sh"; sleep 2.5
wtype -M ctrl t -m ctrl; sleep 1.5
hide_cursor; hide_special; sleep 2.5
close_panels; sleep 1.5

# --- 8. In light: terminals opening and closing (animations) on the empty workspace ---
disp "hl.dsp.focus({workspace=$ws})"; sleep 1
for n in 1 2 3 4; do kitty --class rice-shot >/dev/null 2>&1 & pids+=" $!"; sleep 1.1; done
sleep 2
for p in $pids; do kill "$p" 2>/dev/null; sleep 0.8; done; pids=""
sleep 1.5

# --- 9. Back to dark and end on the desktop ---
set_theme "$dark_theme"; hide_cursor; sleep 3

kill -INT "$rec"; wait "$rec" 2>/dev/null; rec=""
restore
echo "Grabado: $OUT/demo.mp4 (codificando versiones ligeras…)"
# Version to upload (1080p, a few MB/min) and a light GIF for the README
ffmpeg -loglevel error -y -i "$OUT/demo.mp4" -vf "scale=1728:-2" -c:v libx264 -preset slow -crf 22 -pix_fmt yuv420p -c:a aac -b:a 160k -movflags +faststart "$OUT/demo-small.mp4" \
    && echo "  demo-small.mp4"
ffmpeg -loglevel error -y -i "$OUT/demo.mp4" -t 40 -vf "fps=12,scale=720:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=96[p];[b][p]paletteuse=dither=bayer" "$OUT/demo.gif" \
    && echo "  demo.gif (primeros 40 s)"
