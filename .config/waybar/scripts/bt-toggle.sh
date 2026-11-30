#!/usr/bin/env bash
set -uo pipefail
# bluetoothctl waits forever for bluetoothd when it isn't running (no adapter, a desktop without Bluetooth, bluez
# not installed): every call gets a deadline (2026-11-30, found on a clean VM); its own --timeout N gets N + 5 s
bluetoothctl() { local t=5; [[ ${1:-} == --timeout ]] && t=$(( ${2:-30} + 5 )); timeout "$t" "$(type -P bluetoothctl)" "$@"; }
source "$(dirname "$(readlink -f "$0")")/menu-lib.sh"

if bluetoothctl show 2>/dev/null | grep -q 'Powered: yes'; then
  bluetoothctl power off &>/dev/null && notify "Bluetooth" "Bluetooth off"
  refresh_waybar 9
  exit 0
fi

rfkill unblock bluetooth &>/dev/null
if bluetoothctl power on &>/dev/null; then
  notify "Bluetooth" "Bluetooth on"
  refresh_waybar 9
  # reconectar al último si existe
  mac="$(cat "$HOME/.cache/waybar_last_bt" 2>/dev/null)"
  [[ -n "$mac" ]] && timeout 10 bluetoothctl connect "$mac" &>/dev/null
else
  notify "Bluetooth" "Couldn't turn Bluetooth on"
fi
refresh_waybar 9
