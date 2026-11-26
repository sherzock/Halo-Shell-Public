#!/usr/bin/env bash
# nightlight-auto.sh — luz nocturna automática (2026-11-14, Settings → Display → Night light → Automatic).
# Cada 5 min (nightlight-auto.timer) y al cambiar el ajuste. display.night_auto:
#   mode "off" | "schedule" (from / to, horas) | "sunset" (puesta y salida del sol de la ubicación del tiempo)
# Solo actúa en los cambios (entra / sale del tramo): si la enciendes o apagas a mano, se respeta hasta el siguiente.
S="$HOME/.config/hypr/settings.json"
LAST="${XDG_STATE_HOME:-$HOME/.local/state}/nightlight-auto"
NL="$HOME/.config/waybar/scripts/nightlight.sh"
read -r mode from to < <(jq -r '[.display.night_auto.mode // "off", .display.night_auto.from // 21, .display.night_auto.to // 7] | @tsv' "$S" 2>/dev/null)
[[ "${mode:-off}" == off ]] && { rm -f "$LAST"; exit 0; }

now=$(( 10#$(date +%H) * 60 + 10#$(date +%M) ))
if [[ "$mode" == sunset ]]; then
  W="$HOME/.cache/hypr/weather.json"
  [[ -f "$W" ]] && jq -e .sun "$W" >/dev/null 2>&1 || python3 "$HOME/.config/waybar/scripts/weather-backend.py" >/dev/null 2>&1
  rise="$(jq -r '.sun.rise // "07:30"' "$W" 2>/dev/null)"; set="$(jq -r '.sun.set // "18:30"' "$W" 2>/dev/null)"
  start=$(( 10#${set%:*} * 60 + 10#${set#*:} )); end=$(( 10#${rise%:*} * 60 + 10#${rise#*:} ))
else
  start=$(( from * 60 )); end=$(( to * 60 ))
fi
# tramo que cruza la medianoche (21 → 7) o no (13 → 15)
if (( start > end )); then (( now >= start || now < end )) && want=on || want=off
else (( now >= start && now < end )) && want=on || want=off; fi

[[ "$(cat "$LAST" 2>/dev/null)" == "$want" ]] && exit 0
mkdir -p "$(dirname "$LAST")"; echo "$want" > "$LAST"
[[ "$("$NL" status)" != "$want" ]] && "$NL" "$want" >/dev/null
exit 0
