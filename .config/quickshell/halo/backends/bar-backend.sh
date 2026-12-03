#!/usr/bin/env bash
# bar-backend.sh wifi|bt|power — state of the WiFi / BT / GPU and GAME modules of the Quickshell bar
# (~/.config/quickshell/bar), as JSON without markup: the bar draws the tooltip.
#   {"text": "WIFI", "class": "on|off|disconnected", "title": "WI-FI", "status": "connected",
#    "rows": [{"k": "Network", "v": "..."}, {"k": "Signal", "level": 71}, {"sep": true}, ...]}
# 2026-11-14: the bar no longer has WIFI/BT/GPU; control-backend.sh uses wifi and bt, the bar's modes use power.
set -uo pipefail
# bluetoothctl waits forever for bluetoothd when it isn't running (no adapter, a desktop without Bluetooth, bluez
# not installed): every call gets a deadline (2026-11-30, found on a clean VM); its own --timeout N gets N + 5 s
bluetoothctl() { local t=5; [[ ${1:-} == --timeout ]] && t=$(( ${2:-30} + 5 )); timeout "$t" "$(type -P bluetoothctl)" "$@"; }

emit() {   # emit TEXTO CLASE TITULO ESTADO [FILAS_JSON]
  jq -cn --arg t "$1" --arg c "$2" --arg ti "$3" --arg s "$4" --argjson r "${5:-[]}" \
    '{text: $t, class: $c, title: $ti, status: $s, rows: $r}'
}
row()   { jq -cn --arg k "$1" --arg v "$2" '{k: $k, v: $v}'; }
level() { jq -cn --arg k "$1" --argjson l "$2" '{k: $k, level: $l}'; }
rows()  { jq -cs '.'; }

wifi() {
  if [[ "$(nmcli -t -f WIFI g)" != "enabled" ]]; then emit "WIFI OFF" off WI-FI off; return; fi
  local wdev sig ssid ip
  wdev="$(nmcli -t -f DEVICE,TYPE dev status | awk -F: '$2=="wifi"{print $1; exit}')"
  if [[ -z "$wdev" ]]; then emit "WIFI NO-DEV" off WI-FI "no device"; return; fi
  # IN-USE doesn't depend on the language (unlike ACTIVE: yes/sí)
  IFS=: read -r _ sig ssid < <(nmcli -e no -t -f IN-USE,SIGNAL,SSID dev wifi list ifname "$wdev" --rescan no | grep -m1 '^\*:')
  if [[ -n "${ssid:-}" ]]; then
    ip="$(nmcli -g IP4.ADDRESS dev show "$wdev" | head -n1 | cut -d/ -f1)"
    emit WIFI on WI-FI connected "$({ row Network "$ssid"; level Signal "${sig:-0}"; row IP "${ip:--}"; } | rows)"
  else
    emit WIFI disconnected WI-FI "not connected"
  fi
}

bt() {
  if ! bluetoothctl show 2>/dev/null | grep -q 'Powered: yes'; then emit "BT OFF" off BLUETOOTH off; return; fi
  local n=0 out="" mac info name batt
  while read -r _ mac _; do
    [[ -z "$mac" ]] && continue
    info="$(bluetoothctl info "$mac" 2>/dev/null)"
    name="$(awk -F': ' '/^\s*Name:/{print $2; exit}' <<<"$info")"
    batt="$(sed -n 's/.*Battery Percentage:.*(\([0-9]*\)).*/\1/p' <<<"$info")"
    (( n > 0 )) && out+='{"sep":true}'$'\n'
    out+="$(row "" "${name:-$mac}")"$'\n'
    [[ -n "$batt" ]] && out+="$(level Battery "$batt")"$'\n'
    n=$((n + 1))
  done < <(bluetoothctl devices Connected 2>/dev/null)
  case $n in
    0) emit BT disconnected BLUETOOTH "no devices" ;;
    1) emit BT on BLUETOOTH connected "$(printf '%s' "$out" | rows)" ;;
    *) emit BT on BLUETOOTH "$n connected" "$(printf '%s' "$out" | rows)" ;;
  esac
}

# NVIDIA GPU and game mode: {"gpu": true|false, "procs": [...], "game": true|false}
# The NVIDIA GPU should be asleep (D3cold) unless something uses it; the processes that have it open
# come from /proc (nvidia-smi would wake it). They're only checked if it's awake.
GPU_PCI=""   # the NVIDIA GPU, by vendor + display class (2026-11-27: was 0000:02:00.0)
for d in /sys/bus/pci/devices/*; do
  [[ "$(cat "$d/vendor" 2>/dev/null)" == 0x10de && "$(cat "$d/class" 2>/dev/null)" == 0x03* ]] && { GPU_PCI="$d"; break; }
done
power() {
  local gpu=false procs="[]" game=false
  [[ "$(cat "$GPU_PCI/power/runtime_status" 2>/dev/null)" == active ]] && gpu=true
  if [[ "$gpu" == true ]]; then
    procs="$(for p in /proc/[0-9]*; do
               for fd in "$p"/fd/*; do   # any open /dev/nvidiaN (was ls | grep)
                 [[ $(readlink "$fd" 2>/dev/null) == /dev/nvidia[0-9]* ]] && { cat "$p/comm" 2>/dev/null; break; }
               done
             done | sort -u | jq -R . | jq -cs .)"
  fi
  [[ -f "${XDG_RUNTIME_DIR:-/tmp}/game-mode" ]] && game=true
  # focus mode (focus-mode.sh: null if off) and awake mode (awake-mode.sh)
  local focus awake
  focus="$(jq -c . "${XDG_RUNTIME_DIR:-/tmp}/focus-mode" 2>/dev/null || echo null)"; [[ -n "$focus" ]] || focus=null
  awake="$("$(dirname "$0")/awake-mode.sh" status 2>/dev/null || echo '{"active":false}')"
  # ghost mode (hypr/scripts/ghost-mode.sh) and the panic key (hypr/scripts/panic.sh)
  local ghost=false panic=false
  [[ "$(jq -r '.on // false' "$HOME/.local/state/hypr-privacy/ghost.json" 2>/dev/null)" == true ]] && ghost=true
  [[ -f "${XDG_RUNTIME_DIR:-/tmp}/hypr-panic" ]] && panic=true
  # lofi mode (lofi-mode.sh: null if off) and Proton VPN (for the island's latency pulse)
  local lofi vpn=false
  lofi="$(jq -c . "${XDG_RUNTIME_DIR:-/tmp}/lofi-mode" 2>/dev/null || echo null)"; [[ -n "$lofi" ]] || lofi=null
  nmcli -e no -t -f NAME,TYPE con show --active 2>/dev/null | grep -q '^ProtonVPN .*:wireguard$' && vpn=true
  jq -cn --argjson g "$gpu" --argjson p "$procs" --argjson m "$game" --argjson f "$focus" --argjson a "$awake" \
    --argjson gh "$ghost" --argjson pa "$panic" --argjson lo "$lofi" --argjson v "$vpn" \
    '{gpu: $g, procs: $p, game: $m, focus: $f, awake: $a, ghost: $gh, panic: $pa, lofi: $lo, vpn: $v}'
}

case "${1:-}" in
  wifi)  wifi ;;
  bt)    bt ;;
  power) power ;;
  *)     echo "uso: bar-backend.sh wifi|bt|power" >&2; exit 1 ;;
esac
