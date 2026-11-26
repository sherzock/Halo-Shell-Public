#!/usr/bin/env bash
# screenshot.sh (2026-11-24): SUPER+S with the HALO capture (capture/Frame.qml + capture/Popup.qml). Same flow as
# the old hypr/scripts/screenshot.sh: the selector copies the capture; when it closes, a new image on top of
# the clipboard means a capture happened → shutter sound, a copy in ~/.cache/hypr-shots (last 30 kept),
# capture.autosave → also to capture.dir, and the popup (edit / text / pin / save).
#   screenshot.sh [copy|save|edit] [region|window]
QML="$HOME/.config/quickshell/halo/capture/shell.qml"
pgrep -f "^quickshell -n -p $QML" >/dev/null && exit 0
before="$(cliphist list 2>/dev/null | head -n1 | cut -f1)"
SHOT_UI=frame SHOT_ACTION="${1:-copy}" SHOT_MODE="${2:-region}" quickshell -n -p "$QML" >/dev/null 2>&1
sleep 0.3   # cliphist stores the new entry through wl-paste --watch
top="$(cliphist list 2>/dev/null | head -n1)"
if [[ "${top%%$'\t'*}" != "$before" && "$top" == *"binary data"* ]]; then
    "$HOME/.config/hypr/scripts/sound.sh" screenshot
    dir="${XDG_CACHE_HOME:-$HOME/.cache}/hypr-shots"
    mkdir -p "$dir"
    file="$dir/shot-$(date +%Y-%m-%d_%H-%M-%S).png"
    if wl-paste --type image/png >"$file" 2>/dev/null && [[ -s "$file" ]]; then
        ls -1t "$dir"/shot-*.png | tail -n +31 | xargs -r rm -f --
        S="$HOME/.config/hypr/settings.json"
        if [[ "$(jq -r '.capture.autosave // false' "$S" 2>/dev/null)" == true ]]; then
            out="$(jq -r '.capture.dir // "~/Pictures/Screenshots"' "$S")"; out="${out/#\~/$HOME}"
            mkdir -p "$out" && cp "$file" "$out/screenshot-$(date +%Y-%m-%d_%H-%M-%S).png"
        fi
        pkill -f "^quickshell -n -p $QML" 2>/dev/null
        SHOT_UI=popup SHOT_FILE="$file" setsid -f quickshell -n -p "$QML" >/dev/null 2>&1
    else
        rm -f "$file"
    fi
fi
