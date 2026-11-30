#!/usr/bin/env bash
# sound.sh NAME          plays ~/.config/hypr/sounds/NAME.wav (HALO, 2026-11-26: quickshell/halo/tools/make-sounds.py build H)
# sound.sh --demo        plays them all, one after another, saying which one plays
# sound.sh udiskie EVENT for udiskie's notify_command (USB plugged / removed)
# Follows settings.json → sounds.enabled / sounds.volume (%), like Theme.sound() in Quickshell.
DIR="$HOME/.config/hypr/sounds"
CFG="$HOME/.config/hypr/settings.json"

if [[ "${1:-}" == udiskie ]]; then
    case "${2:-}" in device_added) set -- device-in ;; device_removed) set -- device-out ;; *) exit 0 ;; esac
fi

# kinds (2026-11-26, the same table as Sys.soundKind in halo/common/Sys.qml): settings.json sounds.<kind> = false
# silences that kind — ui, notify, modes, devices, lock, welcome
kind() {
    case "$1" in
        open|close|click|hover|select) echo ui ;;
        notify|critical|timer-done|privacy-alert) echo notify ;;
        *-on|*-off) echo modes ;;
        device-in|device-out|volume-[0-9]*) echo devices ;;
        lock|unlock) echo lock ;;
        welcome*) echo welcome ;;
    esac
}
k="$(kind "${1:-}")"
read -r enabled kind_on vol < <(jq -r --arg k "${k:-none}" '[(if .sounds.enabled == false then "false" else "true" end),
                                   (if .sounds[$k] == false then "false" else "true" end),
                                   (.sounds.volume // 50)] | @tsv' "$CFG" 2>/dev/null || echo "true true 50")
play() { pw-play --volume "$(awk "BEGIN{print ${vol:-50}/100}")" "$DIR/$1.wav" >/dev/null 2>&1; }

if [[ "${1:-}" == --demo ]]; then
    for f in notify timer-done; do   # the rest was removed (2026-11-03)
        echo "$f"; play "$f"; sleep 0.3
    done
    exit 0
fi

[[ "$enabled" == false || ! -f "$DIR/${1:-}.wav" ]] && exit 0
[[ "$kind_on" == false ]] && exit 0   # this kind is off (Settings → Notifications → Sounds)
# Inside a systemd service (e.g. the timer notice) whatever is left in the
# background dies when the service ends: there the sound goes in its own transient unit
if [[ -n "${INVOCATION_ID:-}" ]]; then
    systemd-run --user --quiet --collect pw-play --volume "$(awk "BEGIN{print ${vol:-50}/100}")" "$DIR/$1.wav" >/dev/null 2>&1
else
    play "$1" &
fi
