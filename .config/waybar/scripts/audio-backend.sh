#!/usr/bin/env bash
# Lógica del menú de audio (panel de Quickshell ~/.config/quickshell/audio-menu), sobre pactl.
#   state                      → JSON: salida y entrada por defecto, dispositivos y apps que suenan
#   vol out|in N  | mute out|in
#   sink NOMBRE (salida por defecto + mueve lo que suena) | source NOMBRE
#   app-vol IDS N | app-mute IDS 0|1 | app-move IDS SINK   (IDS = índices separados por comas)
#   mixer
set -uo pipefail

APP="Audio"
notify() { notify-send -a "$APP" -h "string:x-canonical-private-synchronous:$APP" "$1" "${2:-}" || true; }

# Nombre corto: "Speaker" en vez de "800 Series Chipset Family ... Speaker"
JQ_DEFS='
def pct: (.volume | to_entries[0].value.value_percent | rtrimstr("%") | tonumber);
def short: (.properties["device.profile.description"] // .description) | sub(" Output$"; "");
def kind:
  if .properties["device.bus"] == "bluetooth" then "bluetooth"
  elif (.properties["device.icon_name"] // "") == "video-display" then "display"
  elif (.name | test("^alsa_input")) then "mic"
  else "speaker" end;
def unplugged: ((.ports | length) > 0 and all(.ports[]; .availability == "not available"));
# hypr_eq_input = ecualizador (eq-backend.sh): se mete solo delante de la salida, no se lista
def devs: map(select(.name | endswith(".monitor") | not) | select(.name != "hypr_eq_input") | select(unplugged | not)
              | {name, label: short, kind: kind, vol: pct, mute, index});
'

state() {
  jq -cn "$JQ_DEFS"'
    ($sinks | devs) as $s | ($sources | devs) as $i
    | ($sinks | map(select(.name == "hypr_eq_input") | .index) | first) as $eq
    | ($sinks | map(select(.name == $defsink) | .index) | first) as $defidx
    | { sink: $defsink, source: $defsrc, sinks: $s, sources: $i,
        apps: ($inputs | map(select(.properties["node.name"] != "hypr_eq_output")
                             | if .sink == $eq then .sink = $defidx else . end)
               | group_by(.properties["application.name"] // "Unknown")
               | map({ app: (.[0].properties["application.name"] // "Unknown"),
                       ids: (map(.index | tostring) | join(",")),
                       vol: (.[0] | pct),
                       mute: all(.[]; .mute),
                       sink: .[0].sink })) }' \
    --argjson sinks "$(pactl -f json list sinks)" \
    --argjson sources "$(pactl -f json list sources)" \
    --argjson inputs "$(pactl -f json list sink-inputs)" \
    --arg defsink "$(pactl get-default-sink)" --arg defsrc "$(pactl get-default-source)"
}

label_of() { pactl -f json list "$1" | jq -r --arg n "$2" "$JQ_DEFS"'.[] | select(.name == $n) | short'; }

cmd="${1:-state}"; shift || true
case "$cmd" in
  state) state ;;
  vol)
    if [[ "$1" == out ]]; then pactl set-sink-volume @DEFAULT_SINK@ "$2%"
    else pactl set-source-volume @DEFAULT_SOURCE@ "$2%"; fi ;;
  mute)
    if [[ "$1" == out ]]; then pactl set-sink-mute @DEFAULT_SINK@ toggle
    else
      pactl set-source-mute @DEFAULT_SOURCE@ toggle
      if [[ "$(pactl get-source-mute @DEFAULT_SOURCE@)" == *yes ]]; then notify "Microphone muted"; else notify "Microphone on"; fi
    fi ;;
  sink)
    pactl set-default-sink "$1" || exit 1
    # Mover también lo que ya está sonando
    for id in $(pactl list short sink-inputs | cut -f1); do pactl move-sink-input "$id" "$1" &>/dev/null; done
    notify "Output: $(label_of sinks "$1")" ;;
  source) pactl set-default-source "$1" && notify "Input: $(label_of sources "$1")" ;;
  app-vol)  IFS=, read -ra ids <<<"$1"; for id in "${ids[@]}"; do pactl set-sink-input-volume "$id" "$2%"; done ;;
  app-mute) IFS=, read -ra ids <<<"$1"; for id in "${ids[@]}"; do pactl set-sink-input-mute "$id" "$2"; done ;;
  app-move) IFS=, read -ra ids <<<"$1"; for id in "${ids[@]}"; do pactl move-sink-input "$id" "$2"; done ;;
  mixer) pwvucontrol &>/dev/null & disown ;;
  *) echo "uso: $0 state|vol|mute|sink|source|app-vol|app-mute|app-move|mixer" >&2; exit 1 ;;
esac
