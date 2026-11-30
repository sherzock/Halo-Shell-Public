#!/usr/bin/env bash
# Bluetooth menu logic (Quickshell panel ~/.config/quickshell/bt-menu), on top of bluetoothctl/pactl.
#   state                         → JSON: powered, scanning, devices (connected, paired, new)
#   power on|off | scan | connect MAC | disconnect MAC | pair MAC | trust MAC | untrust MAC
#   forget MAC | sink MAC | profile MAC PROFILE | disconnect-all | manager
# Actions notify the result and refresh the waybar module; they exit 0 if all went well.
set -uo pipefail
# bluetoothctl waits forever for bluetoothd when it isn't running (no adapter, a desktop without Bluetooth, bluez
# not installed): every call gets a deadline (2026-11-30, found on a clean VM); its own --timeout N gets N + 5 s
bluetoothctl() { local t=5; [[ ${1:-} == --timeout ]] && t=$(( ${2:-30} + 5 )); timeout "$t" "$(type -P bluetoothctl)" "$@"; }

APP="Bluetooth"
SIG=9
CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}"
LAST_FILE="$CACHE_DIR/waybar_last_bt"
SCAN_PID_FILE="$CACHE_DIR/waybar_bt_scan.pid"
mkdir -p "$CACHE_DIR"

notify() { notify-send -a "$APP" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:$APP" "$1" "${2:-}" || true; }
refresh_waybar() { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 & }   # the bar (Quickshell) re-reads wifi/bt

bt_powered() { bluetoothctl show 2>/dev/null | grep -q 'Powered: yes'; }
scanning() { [[ -f "$SCAN_PID_FILE" ]] && kill -0 "$(cat "$SCAN_PID_FILE")" 2>/dev/null; }
stop_scan() {
  scanning && kill "$(cat "$SCAN_PID_FILE")" 2>/dev/null
  rm -f "$SCAN_PID_FILE"
  bluetoothctl scan off &>/dev/null
}

# Reads all of a device's info in a single call
# Fills: D_NAME D_ICON D_PAIRED D_TRUSTED D_CONNECTED D_BATT
read_dev() {
  D_NAME="" D_ICON="" D_PAIRED=no D_TRUSTED=no D_CONNECTED=no D_BATT=""
  local k v
  while IFS=: read -r k v; do
    k="${k#"${k%%[![:space:]]*}"}"; v="${v# }"
    case "$k" in
      Name)               D_NAME="$v" ;;
      Alias)              [[ -z "$D_NAME" ]] && D_NAME="$v" ;;
      Icon)               D_ICON="$v" ;;
      Paired)             D_PAIRED="$v" ;;
      Trusted)            D_TRUSTED="$v" ;;
      Connected)          D_CONNECTED="$v" ;;
      "Battery Percentage") D_BATT="$(sed -n 's/.*(\([0-9]*\)).*/\1/p' <<<"$v")" ;;
    esac
  done < <(bluetoothctl info "$1" 2>/dev/null)
}

card_of() { echo "bluez_card.${1//:/_}"; }

# Audio profiles of the device's card: JSON {active, a2dp, hsp} (the best of each kind)
card_profiles() {
  pactl -f json list cards 2>/dev/null | jq -c --arg c "$(card_of "$1")" '
    [.[] | select(.name == $c)
     | (.profiles | to_entries) as $p
     | { active: .active_profile,
         a2dp: ([$p[] | select(.key | startswith("a2dp-sink")) | select(.value.available)] | max_by(.value.priority) | .key // ""),
         hsp:  ([$p[] | select(.key | startswith("headset-head-unit")) | select(.value.available)] | max_by(.value.priority) | .key // "") }]
    | first // null'
}

# Makes the device the default output (waits for the sink to appear)
set_default_sink() {
  local mac="$1" sink t
  for t in {1..10}; do
    sink="$(pactl list short sinks | awk -v m="bluez_output.${mac//:/_}" 'index($2, m)==1 {print $2; exit}')"
    [[ -n "$sink" ]] && { pactl set-default-sink "$sink"; return 0; }
    sleep 0.5
  done
  return 1
}

state() {
  if ! bt_powered; then jq -cn '{powered:false}'; return; fi
  local mac rank devs=() prof
  while read -r _ mac _; do
    [[ "$mac" =~ ^([0-9A-F]{2}:){5}[0-9A-F]{2}$ ]] || continue
    read_dev "$mac"
    # Discovered devices without a name: just noise
    [[ "$D_PAIRED" != yes && ( -z "$D_NAME" || "$D_NAME" == "${mac//:/-}" ) ]] && continue
    prof=null
    [[ "$D_CONNECTED" == yes && "$D_ICON" == audio-* ]] && prof="$(card_profiles "$mac")"
    devs+=("$(jq -cn --arg mac "$mac" --arg name "${D_NAME:-$mac}" --arg icon "$D_ICON" --arg batt "$D_BATT" \
      --argjson paired "$([[ $D_PAIRED == yes ]] && echo true || echo false)" \
      --argjson trusted "$([[ $D_TRUSTED == yes ]] && echo true || echo false)" \
      --argjson connected "$([[ $D_CONNECTED == yes ]] && echo true || echo false)" \
      --argjson profiles "${prof:-null}" \
      '{mac:$mac, name:$name, icon:$icon, paired:$paired, trusted:$trusted, connected:$connected,
        battery:($batt|tonumber? // null), profiles:$profiles}')")
  done < <(bluetoothctl devices 2>/dev/null)
  printf '%s\n' "${devs[@]}" | jq -sc --argjson scanning "$(scanning && echo true || echo false)" '
    map(select(. != null))
    | sort_by([(if .connected then 0 elif .paired then 1 else 2 end), (.name | ascii_downcase)])
    | {powered:true, scanning:$scanning, devices:.}'
}

connect_dev() {
  local mac="$1" out
  read_dev "$mac"; local name="$D_NAME"
  out="$(timeout 25 bluetoothctl connect "$mac" 2>&1)"
  if grep -q "Connection successful" <<<"$out"; then
    echo "$mac" > "$LAST_FILE"
    read_dev "$mac"
    if [[ "$D_ICON" == audio-* ]] && set_default_sink "$mac"; then
      notify "Connected to $name" "Audio output switched${D_BATT:+, battery $D_BATT%}"
    else
      notify "Connected to $name" "${D_BATT:+Battery $D_BATT%}"
    fi
    return 0
  fi
  notify "Couldn't connect to $name" "Make sure it's on and in range. $(grep -m1 -i 'fail' <<<"$out")"
  echo "Couldn't connect. Make sure it's on and in range." >&2
  return 1
}

pair_dev() {
  local mac="$1" out
  read_dev "$mac"; local name="$D_NAME"
  stop_scan
  notify "Pairing with $name…" "Confirm on the device if it asks."
  # the pairing agent lives only for this (hypr/scripts/bt-agent.py; was blueman-applet, always up)
  local agent; python3 "$HOME/.config/hypr/scripts/bt-agent.py" &>/dev/null & agent=$!; sleep 0.4
  out="$(timeout 45 bluetoothctl pair "$mac" 2>&1)"
  kill "$agent" 2>/dev/null
  if grep -qE "Pairing successful|AlreadyExists" <<<"$out"; then
    bluetoothctl trust "$mac" &>/dev/null
    connect_dev "$mac"; return
  fi
  notify "Couldn't pair with $name" "$(grep -m1 -iE 'fail|error' <<<"$out")"
  echo "Couldn't pair. Put the device in pairing mode and try again." >&2
  return 1
}

# PIN / confirmations while pairing: bt-agent.py, started by pair_dev (2026-11-27; blueman-applet before)

cmd="${1:-state}"; shift || true
mac="${1:-}"
case "$cmd" in
  state) state; exit ;;
  power)
    if [[ "$mac" == on ]]; then
      rfkill unblock bluetooth &>/dev/null; bluetoothctl power on &>/dev/null; sleep 0.5
      if bt_powered; then
        notify "Bluetooth on"
        last="$(cat "$LAST_FILE" 2>/dev/null)"
        [[ -n "$last" ]] && timeout 10 bluetoothctl connect "$last" &>/dev/null
      else notify "Couldn't turn Bluetooth on"; fi
    else
      stop_scan; bluetoothctl power off &>/dev/null && notify "Bluetooth off"
    fi ;;
  scan)
    if ! scanning; then
      bluetoothctl --timeout 30 scan on &>/dev/null &
      echo $! > "$SCAN_PID_FILE"; disown
    fi ;;
  connect)    connect_dev "$mac"; rc=$?; refresh_waybar; exit $rc ;;
  pair)       pair_dev "$mac"; rc=$?; refresh_waybar; exit $rc ;;
  disconnect)
    read_dev "$mac"
    if timeout 10 bluetoothctl disconnect "$mac" &>/dev/null; then notify "Disconnected $D_NAME"
    else notify "Couldn't disconnect $D_NAME"; fi ;;
  trust)   read_dev "$mac"; bluetoothctl trust "$mac" &>/dev/null && notify "$D_NAME trusted" ;;
  untrust) read_dev "$mac"; bluetoothctl untrust "$mac" &>/dev/null && notify "$D_NAME untrusted" ;;
  forget)
    read_dev "$mac"
    bluetoothctl disconnect "$mac" &>/dev/null
    if bluetoothctl remove "$mac" &>/dev/null; then
      notify "Forgot $D_NAME"
      [[ "$(cat "$LAST_FILE" 2>/dev/null)" == "$mac" ]] && rm -f "$LAST_FILE"
    fi ;;
  sink) read_dev "$mac"; set_default_sink "$mac" && notify "Audio output: $D_NAME" ;;
  profile)
    read_dev "$mac"; p="${2:?falta el perfil}"
    if pactl set-card-profile "$(card_of "$mac")" "$p"; then
      if [[ "$p" == headset* ]]; then notify "$D_NAME: headset mode" "Microphone on"
      else notify "$D_NAME: hi-fi audio"; fi
      set_default_sink "$mac"
    fi ;;
  disconnect-all)
    while read -r _ m _; do bluetoothctl disconnect "$m" &>/dev/null; done < <(bluetoothctl devices Connected)
    notify "Disconnected all devices" ;;
  manager) if command -v blueman-manager >/dev/null; then blueman-manager &>/dev/null & disown; else notify "Bluetooth" "Everything is in the hub's Bluetooth tab"; fi ;;
  *) echo "uso: $0 state|power|scan|connect|disconnect|pair|trust|untrust|forget|sink|profile|disconnect-all|manager" >&2; exit 1 ;;
esac
refresh_waybar
