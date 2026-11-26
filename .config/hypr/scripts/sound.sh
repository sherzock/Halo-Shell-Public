#!/usr/bin/env bash
# sound.sh NOMBRE        reproduce ~/.config/hypr/sounds/NOMBRE.wav (HALO, 2026-11-26: quickshell/halo/tools/make-sounds.py build H)
# sound.sh --demo        los reproduce todos, uno tras otro, diciendo cuál suena
# sound.sh udiskie EVENT para notify_command de udiskie (USB conectado / quitado)
# Respeta settings.json → sounds.enabled / sounds.volume (%), como Theme.sound() en Quickshell.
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
    for f in notify timer-done; do   # el resto se quitó (2026-11-03)
        echo "$f"; play "$f"; sleep 0.3
    done
    exit 0
fi

[[ "$enabled" == false || ! -f "$DIR/${1:-}.wav" ]] && exit 0
[[ "$kind_on" == false ]] && exit 0   # this kind is off (Settings → Notifications → Sounds)
# Dentro de un servicio de systemd (p. ej. el aviso del temporizador) lo que quede en segundo
# plano muere al acabar el servicio: ahí el sonido va en su propia unidad transitoria
if [[ -n "${INVOCATION_ID:-}" ]]; then
    systemd-run --user --quiet --collect pw-play --volume "$(awk "BEGIN{print ${vol:-50}/100}")" "$DIR/$1.wav" >/dev/null 2>&1
else
    play "$1" &
fi
