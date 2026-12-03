#!/usr/bin/env bash
# screenshot.sh (2026-11-24): SUPER+S with the HALO capture (capture/Frame.qml + capture/Popup.qml). Same flow as
# the old hypr/scripts/screenshot.sh: the selector copies the capture; when it closes, a new image on top of
# the clipboard means a capture happened → shutter sound, a copy in ~/.cache/hypr-shots (last 30 kept),
# capture.autosave → also to capture.dir, and the popup (edit / text / pin / save).
#   screenshot.sh [copy|save|edit] [region|window]
# 2026-12-03: one capture at a time by a lock, not by `pgrep` of the QML — the popup of the last capture runs the
# same file, so Super+S did nothing while it was on screen. A new capture closes that popup (it would be in the
# picture). The pointer is hidden while the screen is frozen (Hyprland draws it in software here, so it was in
# the captures); Frame.qml shows it again to pick the region, this script makes sure it is back at the end.
QML="$HOME/.config/quickshell/halo/capture/shell.qml"
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/halo-shot.lock"
flock -n 9 || exit 0
pkill -f "^quickshell -n -p $QML" 2>/dev/null && sleep 0.2
pointer() { hyprctl eval "hl.config({ cursor = { invisible = $1 } })" >/dev/null 2>&1; }
trap 'pointer false' EXIT
pointer true
before="$(cliphist list 2>/dev/null | head -n1 | cut -f1)"
# 9>&-: only this script holds the lock. The frame's children inherited it before (2026-12-03): wl-copy stays
# alive as the clipboard's owner after the capture, and kept Super+S locked until something else was copied
SHOT_UI=frame SHOT_ACTION="${1:-copy}" SHOT_MODE="${2:-region}" quickshell -n -p "$QML" >/dev/null 2>&1 9>&-
pointer false
sleep 0.3   # cliphist stores the new entry through wl-paste --watch
top="$(cliphist list 2>/dev/null | head -n1)"
if [[ "${top%%$'\t'*}" != "$before" && "$top" == *"binary data"* ]]; then
    "$HOME/.config/hypr/scripts/sound.sh" screenshot 9>&-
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
        SHOT_UI=popup SHOT_FILE="$file" setsid -f quickshell -n -p "$QML" >/dev/null 2>&1 9>&-   # (not holding the lock)
    else
        rm -f "$file"
    fi
fi
