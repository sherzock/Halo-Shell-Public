#!/usr/bin/env bash
# Lógica del menú Wi-Fi (panel de Quickshell ~/.config/quickshell/wifi-menu), sobre nmcli.
#   state                  → JSON: radio, red actual, IP, redes visibles (una por SSID), VPNs
#   rescan                 → pide un escaneo y espera a que termine (~3 s)
#   details                → JSON con IP, puerta de enlace, DNS, canal y velocidad de la red actual
#   connect SSID [PASS]    → conecta (perfil guardado si existe; si falla con PASS, la actualiza)
#   hidden SSID [PASS]     → conecta a una red oculta
#   disconnect | forget SSID | copy-password SSID | radio on|off | vpn UUID up|down | editor [SSID]
# Las acciones notifican el resultado y refrescan el módulo de waybar; salen con 0 si todo fue bien.
set -uo pipefail

APP="Wi-Fi"
SIG=8

notify() { notify-send -a "$APP" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:$APP" "$1" "${2:-}" || true; }
refresh_waybar() { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 & }   # la barra (Quickshell) relee wifi/bt
err_text() { sed 's/^Error: //' <<<"$1" | head -n2; }

dev="$(nmcli -t -f DEVICE,TYPE dev status | awk -F: '$2=="wifi"{print $1; exit}')"
radio_on() { [[ "$(nmcli -t -f WIFI g)" == "enabled" ]]; }
current_ip() { nmcli -g IP4.ADDRESS dev show "$dev" 2>/dev/null | head -n1 | cut -d/ -f1; }

# SSID -> UUID de los perfiles Wi-Fi guardados (una sola llamada a nmcli para todos)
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
  local vpns   # las de Proton VPN van en su propia sección (vpn-backend.sh)
  vpns="$(nmcli -e no -t -f TYPE,UUID,ACTIVE,NAME con show | awk -F: '($1=="vpn"||$1=="wireguard") && $4 !~ /^ProtonVPN /' \
          | jq -R 'split(":") | {uuid:.[1], active:(.[2]=="yes"), name:(.[3:]|join(":"))}' | jq -sc .)"
  # IN-USE:SIGNAL:SECURITY:SSID (el SSID va último: puede contener ':')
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

# Conecta a una red nueva; si falla, borra el perfil que nmcli acaba de crear (p.ej. contraseña mala)
connect_new() {  # ssid pass [args extra]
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
  forget)
    load_saved; [[ -n "${SAVED[$1]:-}" ]] && nmcli con delete uuid "${SAVED[$1]}" &>/dev/null && notify "Forgot $1"; refresh_waybar ;;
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
