#!/usr/bin/env bash
# Wi-Fi menu logic (Quickshell panel ~/.config/quickshell/wifi-menu), on top of nmcli.
#   state                  → JSON: radio, current network, IP, visible networks (one per SSID), VPNs
#   rescan                 → asks for a scan and waits for it to finish (~3 s)
#   details                → JSON with IP, gateway, DNS, channel and speed of the current network
#   connect SSID [PASS]    → connects (saved profile if there is one; if it fails with PASS, updates it)
#   hidden SSID [PASS]     → connects to a hidden network
#   disconnect | forget SSID | copy-password SSID | radio on|off | vpn UUID up|down | editor [SSID]
# Actions notify the result and refresh the waybar module; they exit 0 if all went well.
set -uo pipefail

APP="Wi-Fi"
SIG=8

notify() { notify-send -a "$APP" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:$APP" "$1" "${2:-}" || true; }
refresh_waybar() { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 & }   # the bar (Quickshell) re-reads wifi/bt
err_text() { sed 's/^Error: //' <<<"$1" | head -n2; }

dev="$(nmcli -t -f DEVICE,TYPE dev status | awk -F: '$2=="wifi"{print $1; exit}')"
radio_on() { [[ "$(nmcli -t -f WIFI g)" == "enabled" ]]; }
current_ip() { nmcli -g IP4.ADDRESS dev show "$dev" 2>/dev/null | head -n1 | cut -d/ -f1; }

# SSID -> UUID of the saved Wi-Fi profiles (a single nmcli call for all)
declare -A SAVED=()
load_saved() {
  local uuid type ssid args=()
  while IFS=: read -r uuid type; do
    [[ "$type" == "802-11-wireless" ]] && args+=(uuid "$uuid")
  done < <(nmcli -t -f UUID,TYPE con show)
  (( ${#args[@]} )) || return 0
  while IFS= read -r uuid && IFS= read -r ssid; do
    [[ -n "$ssid" ]] && SAVED["$ssid"]="$uuid"
    IFS= read -r _
  done < <(nmcli -e no -g connection.uuid,802-11-wireless.ssid con show "${args[@]}" 2>/dev/null)
}

state() {
  if [[ -z "$dev" ]]; then jq -cn '{device:false}'; return; fi
  if ! radio_on; then jq -cn '{device:true, radio:false}'; return; fi
  load_saved
  local saved_json
  saved_json="$(for s in "${!SAVED[@]}"; do printf '%s\n' "$s"; done | jq -R . | jq -sc .)"
  local vpns   # Proton VPN ones go in their own section (vpn-backend.sh)
  vpns="$(nmcli -e no -t -f TYPE,UUID,ACTIVE,NAME con show | awk -F: '($1=="vpn"||$1=="wireguard") && $4 !~ /^ProtonVPN /' \
          | jq -R 'split(":") | {uuid:.[1], active:(.[2]=="yes"), name:(.[3:]|join(":"))}' | jq -sc .)"
  # IN-USE:SIGNAL:SECURITY:SSID (the SSID goes last: it can contain ':')
  nmcli -e no -t -f IN-USE,SIGNAL,SECURITY,SSID dev wifi list ifname "$dev" --rescan no 2>/dev/null \
  | jq -R --argjson saved "$saved_json" --argjson vpns "$vpns" --arg ip "$(current_ip)" -s '
      split("\n") | map(select(length > 0) | split(":")
        | {inuse:(.[0]=="*"), signal:(.[1]|tonumber? // 0), security:.[2], ssid:(.[3:]|join(":"))}
        | select(.ssid != ""))
      | group_by(.ssid) | map(max_by(.signal) + {inuse: any(.[]; .inuse)})
      | map(. + {saved: (.ssid as $s | $saved | index($s) != null),
                 open: (.security == "" or .security == "--"),
                 enterprise: (.security | test("802.1X"))})
      | sort_by([(if .inuse then 0 elif .saved then 1 else 2 end), -.signal]) as $nets
      | {device:true, radio:true, ip:$ip,
         current: ($nets | map(select(.inuse)) | first | .ssid // ""),
         networks:$nets, vpns:$vpns}'
}

details() {
  local info chan rate sig
  info="$(nmcli -e no -t -f IN-USE,CHAN,RATE,SIGNAL dev wifi list ifname "$dev" --rescan no | awk '/^\*:/{print; exit}')"
  IFS=: read -r _ chan rate sig <<<"$info"
  jq -cn --arg ip "$(nmcli -g IP4.ADDRESS dev show "$dev" | head -n1)" \
         --arg gw "$(nmcli -g IP4.GATEWAY dev show "$dev")" \
         --arg dns "$(nmcli -g IP4.DNS dev show "$dev" | sed 's/ | /, /g' | paste -sd, -)" \
         --arg chan "$chan" --arg rate "$rate" --arg sig "$sig" \
    '{ip:$ip, gateway:$gw, dns:$dns, channel:$chan, rate:$rate, signal:$sig}'
}

# Connects to a new network; if it fails, deletes the profile nmcli just created (e.g. wrong password)
connect_new() {  # ssid pass [extra args]
  local ssid="$1" pw="$2" out before; shift 2
  local args=(dev wifi connect "$ssid" ifname "$dev" "$@")
  [[ -n "$pw" ]] && args+=(password "$pw")
  before="$(nmcli -t -f UUID con show | sort)"
  if out="$(nmcli -w 30 "${args[@]}" 2>&1)"; then
    notify "Connected to $ssid" "IP $(current_ip)"; return 0
  fi
  comm -13 <(echo "$before") <(nmcli -t -f UUID con show | sort) | xargs -r -n1 nmcli con delete uuid &>/dev/null
  notify "Couldn't connect to $ssid" "$(err_text "$out")"; echo "$(err_text "$out")" >&2; return 1
}

connect() {  # ssid [pass]
  local ssid="$1" pw="${2:-}" uuid out
  load_saved; uuid="${SAVED[$ssid]:-}"
  if [[ -z "$uuid" ]]; then connect_new "$ssid" "$pw"; return; fi
  [[ -n "$pw" ]] && nmcli con modify uuid "$uuid" wifi-sec.psk "$pw" &>/dev/null
  if out="$(nmcli -w 30 con up uuid "$uuid" 2>&1)"; then
    notify "Connected to $ssid" "IP $(current_ip)"; return 0
  fi
  notify "Couldn't connect to $ssid" "$(err_text "$out")"; echo "$(err_text "$out")" >&2; return 1
}

cmd="${1:-state}"; shift || true
case "$cmd" in
  state)   state ;;
  details) details ;;
  rescan)  nmcli dev wifi rescan ifname "$dev" &>/dev/null; sleep 3 ;;
  connect) connect "$1" "${2:-}"; rc=$?; refresh_waybar; exit $rc ;;
  hidden)  connect_new "$1" "${2:-}" hidden yes; rc=$?; refresh_waybar; exit $rc ;;
  disconnect)
    ssid="$(nmcli -e no -t -f IN-USE,SSID dev wifi list ifname "$dev" --rescan no | awk '/^\*:/{sub(/^\*:/,""); print; exit}')"
    nmcli dev disconnect "$dev" &>/dev/null && notify "Disconnected from $ssid"; refresh_waybar ;;
  forget)   # 2026-11-30: a failure is reported (stderr + exit 1) instead of looking like it worked
    load_saved; uuid="${SAVED[$1]:-}"
    [[ -n $uuid ]] || { echo "$1 is not saved" >&2; exit 1; }
    if out="$(nmcli con delete uuid "$uuid" 2>&1)"; then notify "Forgot $1"; refresh_waybar
    else refresh_waybar; err_text "$out" >&2; exit 1; fi ;;
  copy-password)
    load_saved; psk="$(nmcli -s -g 802-11-wireless-security.psk con show uuid "${SAVED[$1]:-x}" 2>/dev/null)"
    if [[ -n "$psk" ]]; then printf '%s' "$psk" | wl-copy && notify "Password for $1 copied"
    else notify "No password saved for $1"; fi ;;
  radio)
    if [[ "$1" == on ]]; then rfkill unblock wifi &>/dev/null; nmcli radio wifi on && notify "Wi-Fi on"
    else nmcli radio wifi off && notify "Wi-Fi off"; fi
    refresh_waybar ;;
  vpn)
    name="$(nmcli -e no -g connection.id con show uuid "$1" 2>/dev/null)"
    if [[ "$2" == down ]]; then nmcli con down uuid "$1" &>/dev/null && notify "VPN $name disconnected"
    elif out="$(nmcli -w 30 con up uuid "$1" 2>&1)"; then notify "VPN $name connected"
    else notify "VPN $name failed" "$(err_text "$out")"; exit 1; fi ;;
  editor)
    load_saved
    if [[ -n "${1:-}" && -n "${SAVED[$1]:-}" ]]; then nm-connection-editor --edit "${SAVED[$1]}" &>/dev/null & disown
    elif [[ "${1:-}" == new-enterprise ]]; then nm-connection-editor --create --type=802-11-wireless &>/dev/null & disown
    else nm-connection-editor &>/dev/null & disown; fi ;;
  *) echo "uso: $0 state|details|rescan|connect|hidden|disconnect|forget|copy-password|radio|vpn|editor" >&2; exit 1 ;;
esac
