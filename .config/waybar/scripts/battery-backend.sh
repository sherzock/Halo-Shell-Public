#!/usr/bin/env bash
# Lógica del menú de batería (panel de Quickshell ~/.config/quickshell/battery-menu).
#   state           → JSON: batería (carga, estado, tiempo, salud, ciclos, vatios), brillo,
#                     luz nocturna y perfiles de energía
#   bright N        → brillo al N% (brightness.sh, mínimo 10)
#   night           → alterna la luz nocturna (nightlight.sh)
#   profile PERFIL  → power-saver | balanced | performance
set -uo pipefail
DIR="$(dirname "$(readlink -f "$0")")"

notify() { notify-send -a Battery -h "string:x-canonical-private-synchronous:Battery" "$1" "${2:-}" || true; }

BAT="$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1)"
rd() { cat "$BAT/$1" 2>/dev/null; }

fmt_mins() { local m="$1"; if (( m >= 60 )); then printf '%d h %d min' $((m / 60)) $((m % 60)); else printf '%d min' "$m"; fi; }

battery_json() {
  [[ -z "$BAT" ]] && { echo null; return; }
  local cap status now full design cur volt watts="" tl="" cycles health=""
  cap="$(rd capacity)"; status="$(rd status)"
  # charge_* (µAh) + current_now (µA), o energy_* (µWh) + power_now (µW)
  now="$(rd charge_now || rd energy_now)"
  full="$(rd charge_full || rd energy_full)"
  design="$(rd charge_full_design || rd energy_full_design)"
  cur="$(rd current_now || rd power_now)"; cur="${cur#-}"
  volt="$(rd voltage_now)"
  if [[ -f "$BAT/current_now" && -n "$volt" ]]; then watts="$(awk -v i="$cur" -v v="$volt" 'BEGIN{printf "%.1f", i*v/1e12}')"
  elif [[ -n "$cur" ]]; then watts="$(awk -v p="$cur" 'BEGIN{printf "%.1f", p/1e6}')"; fi
  if [[ -n "$cur" ]] && (( cur > 0 )); then
    case "$status" in
      Discharging) tl="$(fmt_mins $(( now * 60 / cur )))" ;;
      Charging)    tl="$(fmt_mins $(( (full - now) * 60 / cur )))" ;;
    esac
  fi
  [[ -n "$full" && -n "$design" ]] && (( design > 0 )) && health=$(( full * 100 / design ))
  cycles="$(rd cycle_count)"
  jq -cn --arg cap "$cap" --arg status "$status" --arg tl "$tl" --arg health "$health" \
         --arg cycles "$cycles" --arg watts "$watts" \
    '{capacity:($cap|tonumber? // 0), status:$status, timeLeft:$tl, health:($health|tonumber? // null),
      cycles:($cycles|tonumber? // 0), watts:$watts}'
}

state() {
  local night=null prof=null
  if command -v hyprsunset &>/dev/null; then
    night="$([[ "$("$DIR/nightlight.sh" status)" == on ]] && echo true || echo false)"
  fi
  if command -v powerprofilesctl &>/dev/null; then
    prof="$(jq -cn --arg cur "$(powerprofilesctl get)" \
             --argjson list "$(powerprofilesctl list | sed -n 's/^[* ] *\([a-z-]*\):$/\1/p' | tac | jq -R . | jq -sc .)" \
             '{current:$cur, list:$list}')"
  fi
  jq -cn --argjson battery "$(battery_json)" --arg bright "$("$DIR/brightness.sh" get)" \
         --argjson night "$night" --argjson profiles "$prof" \
    '{battery:$battery, brightness:($bright|tonumber? // 0), night:$night, profiles:$profiles}'
}

cmd="${1:-state}"; shift || true
case "$cmd" in
  state)   state ;;
  bright)  "$DIR/brightness.sh" set "${1:?}" ;;
  night)   "$DIR/nightlight.sh" toggle ;;
  profile) powerprofilesctl set "$1" && notify "Power profile: ${1^}" ;;
  *) echo "uso: $0 state|bright N|night|profile PERFIL" >&2; exit 1 ;;
esac
