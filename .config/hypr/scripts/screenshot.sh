#!/usr/bin/env bash
# Super+S: shot-frame (selector in the rice's style; captures and copies it). When it closes, a new image in the
# clipboard means the capture was made → shutter sound (scripts/sound.sh screenshot) and
# the small actions window at the bottom right (~/.config/quickshell/shot-popup: Edit / Text (OCR) /
# Pin / Save). The capture is saved in ~/.cache/hypr-shots (the last 30 are kept).
before="$(cliphist list 2>/dev/null | head -n1 | cut -f1)"
SHOT_ACTION=copy quickshell -n -c shot-frame   # ~/.config/quickshell/shot-frame (formerly HyprQuickFrame)
sleep 0.3   # cliphist saves the new entry through wl-paste --watch
top="$(cliphist list 2>/dev/null | head -n1)"
if [[ "${top%%$'\t'*}" != "$before" && "$top" == *"binary data"* ]]; then
    "$HOME/.config/hypr/scripts/sound.sh" screenshot
    dir="${XDG_CACHE_HOME:-$HOME/.cache}/hypr-shots"
    mkdir -p "$dir"
    file="$dir/shot-$(date +%Y-%m-%d_%H-%M-%S).png"
    if wl-paste --type image/png >"$file" 2>/dev/null && [[ -s "$file" ]]; then
        ls -1t "$dir"/shot-*.png | tail -n +31 | xargs -r rm -f --
        # Settings → Apps → Screenshots: always save them in their folder too
        S="$HOME/.config/hypr/settings.json"
        if [[ "$(jq -r '.capture.autosave // false' "$S" 2>/dev/null)" == true ]]; then
            out="$(jq -r '.capture.dir // "~/Pictures/Screenshots"' "$S")"; out="${out/#\~/$HOME}"
            mkdir -p "$out" && cp "$file" "$out/screenshot-$(date +%Y-%m-%d_%H-%M-%S).png"
        fi
        pkill -f '[q]uickshell -n -c shot-popup$'
        SHOT_FILE="$file" setsid -f quickshell -n -c shot-popup >/dev/null 2>&1
    else
        rm -f "$file"
    fi
fi
