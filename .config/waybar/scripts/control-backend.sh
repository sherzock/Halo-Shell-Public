#!/usr/bin/env bash
# Centro de control (~/.config/quickshell/control-menu, Super+N): estado de todo en un JSON.
# Solo junta lo que ya dan los otros backends (rápidos: < 0,6 s en total); las acciones las hace
# el panel llamando directamente a wifi-toggle.sh, bt-toggle.sh, focus-mode.sh, etc.
#   control-backend.sh state
set -uo pipefail
DIR="$(dirname "$(readlink -f "$0")")"

[[ "${1:-state}" == state ]] || { echo "uso: control-backend.sh state" >&2; exit 2; }

wifi=$("$DIR/bar-backend.sh" wifi 2>/dev/null || echo '{}')
bt=$("$DIR/bar-backend.sh" bt 2>/dev/null || echo '{}')
vpn=$(timeout 3 "$DIR/vpn-backend.sh" state 2>/dev/null || echo '{}')
notif=$(cat "${XDG_RUNTIME_DIR:-/run/user/$UID}/hypr-notifications.json" 2>/dev/null || echo '{}')
focus=$("$DIR/focus-mode.sh" status 2>/dev/null || echo '{}')
awake=$("$DIR/awake-mode.sh" status 2>/dev/null || echo '{}')
game=$("$DIR/game-mode.sh" status 2>/dev/null || echo off)
night=$("$DIR/nightlight.sh" status 2>/dev/null || echo off)
bright=$("$DIR/brightness.sh" get 2>/dev/null || echo 100)
radio=$(nmcli -t -f WIFI g 2>/dev/null)
btpow=$(bluetoothctl show 2>/dev/null | grep -q 'Powered: yes' && echo true || echo false)

read -r vol mute < <(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null | awk '{print int($2*100+.5), ($3=="[MUTED]")?"true":"false"}')
sink=$(wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | sed -n 's/.*node.description = "\(.*\)"/\1/p' | head -1)
read -r mic < <(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null | awk '{print ($3=="[MUTED]")?"true":"false"}')

bat=/sys/class/power_supply/BAT0
[[ -d $bat ]] || bat=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1)
cap=$(cat "$bat/capacity" 2>/dev/null || echo null)
bstat=$(cat "$bat/status" 2>/dev/null || echo "")
profile=$(powerprofilesctl get 2>/dev/null || echo "")

IFS=$'\t' read -r pstat ptitle partist < <(playerctl metadata --format $'{{status}}\t{{title}}\t{{artist}}' 2>/dev/null || true)

jq -cn \
  --argjson wifi "$wifi" --argjson bt "$bt" --argjson vpn "$vpn" --argjson notif "$notif" \
  --argjson focus "$focus" --argjson awake "$awake" \
  --arg game "$game" --arg night "$night" --arg radio "$radio" --argjson btpow "$btpow" \
  --argjson bright "${bright:-100}" --argjson vol "${vol:-0}" --argjson mute "${mute:-false}" \
  --argjson mic "${mic:-false}" --arg sink "$sink" \
  --argjson cap "${cap:-null}" --arg bstat "$bstat" --arg profile "$profile" \
  --arg pstat "${pstat:-}" --arg ptitle "${ptitle:-}" --arg partist "${partist:-}" '
  def row(k): ([.rows[]? | select(.k == k) | .v] | first) // "";
  {
    wifi:   { on: ($radio == "enabled"), net: ($wifi | row("Network")) },
    bt:     { on: $btpow, dev: ([$bt.rows[]? | .v | select(. != null and . != "")] | join(", ")) },
    vpn:    { on: ($vpn.connected // false), server: ($vpn.server // ""), city: ($vpn.city // "") },
    dnd:    ($notif.dnd // false),
    dnd_auto: ($notif.auto // ""),
    notifs: ($notif.count // 0),
    focus:  ($focus.active // false),
    awake:  ($awake.active // false),
    game:   ($game == "on"),
    night:  ($night == "on"),
    bright: $bright,
    audio:  { vol: $vol, mute: $mute, sink: $sink, mic_mute: $mic },
    battery: { cap: $cap, status: $bstat },
    profile: $profile,
    player: (if $pstat == "" then null else { playing: ($pstat == "Playing"), title: $ptitle, artist: $partist } end)
  }'
