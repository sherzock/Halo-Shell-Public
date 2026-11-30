#!/usr/bin/env bash
set -uo pipefail
source "$(dirname "$(readlink -f "$0")")/menu-lib.sh"

# NetworkManager reconnects to the saved network by itself when turned on
if [[ "$(nmcli -t -f WIFI g)" == "enabled" ]]; then
  nmcli radio wifi off && notify "Wi-Fi" "Wi-Fi off"
else
  rfkill unblock wifi &>/dev/null
  nmcli radio wifi on && notify "Wi-Fi" "Wi-Fi on"
fi
refresh_waybar 8
