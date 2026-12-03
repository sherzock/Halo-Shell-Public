#!/usr/bin/env bash
# nightlight-auto.sh — automatic night light (2026-11-14, Settings → Display → Night light → Automatic).
# Every 5 min (nightlight-auto.timer) and when the setting changes. display.night_auto:
#   mode "off" | "schedule" (from / to, hours) | "sunset" (sunset and sunrise at the weather location)
# Only acts on changes (entering / leaving the span): if you turn it on or off by hand, that's respected until the next one.
S="$HOME/.config/hypr/settings.json"
LAST="${XDG_STATE_HOME:-$HOME/.local/state}/nightlight-auto"
NL="$HOME/.config/quickshell/halo/backends/nightlight.sh"
read -r mode from to < <(jq -r '[.display.night_auto.mode // "off", .display.night_auto.from // 21, .display.night_auto.to // 7] | @tsv' "$S" 2>/dev/null)
[[ "${mode:-off}" == off ]] && { rm -f "$LAST"; exit 0; }

now=$(( 10#$(date +%H) * 60 + 10#$(date +%M) ))
if [[ "$mode" == sunset ]]; then
  W="$HOME/.cache/hypr/weather.json"
  [[ -f "$W" ]] && jq -e .sun "$W" >/dev/null 2>&1 || python3 "$HOME/.config/quickshell/halo/backends/weather-backend.py" >/dev/null 2>&1
  rise="$(jq -r '.sun.rise // "07:30"' "$W" 2>/dev/null)"; set="$(jq -r '.sun.set // "18:30"' "$W" 2>/dev/null)"
  start=$(( 10#${set%:*} * 60 + 10#${set#*:} )); end=$(( 10#${rise%:*} * 60 + 10#${rise#*:} ))
else
  start=$(( from * 60 )); end=$(( to * 60 ))
fi
# a span that crosses midnight (21 → 7) or not (13 → 15)
if (( start > end )); then (( now >= start || now < end )) && want=on || want=off
else (( now >= start && now < end )) && want=on || want=off; fi

[[ "$(cat "$LAST" 2>/dev/null)" == "$want" ]] && exit 0
mkdir -p "$(dirname "$LAST")"; echo "$want" > "$LAST"
[[ "$("$NL" status)" != "$want" ]] && "$NL" "$want" >/dev/null
exit 0
