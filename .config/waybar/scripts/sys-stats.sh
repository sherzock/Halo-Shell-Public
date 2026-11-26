#!/usr/bin/env bash
# Uso del sistema en JSON para el panel del reloj (~/.config/quickshell/calendar-menu):
# CPU (medida durante 0,3 s), temperatura, RAM, disco de / y tiempo encendido; y el estado de los
# accesos rápidos: no molestar, luz nocturna, modo juego y perfil de energía.
set -uo pipefail

cpu_stat() { awk '/^cpu /{print $2+$3+$4+$5+$6+$7+$8, $5+$6}' /proc/stat; }

cpu_temp() {
  local h
  for h in /sys/class/hwmon/hwmon*; do
    [[ "$(cat "$h/name")" =~ ^(coretemp|k10temp)$ ]] && { echo $(( $(cat "$h/temp1_input") / 1000 )); return; }
  done
  echo $(( $(cat /sys/class/thermal/thermal_zone0/temp) / 1000 ))
}

read -r t1 i1 < <(cpu_stat); sleep 0.3; read -r t2 i2 < <(cpu_stat)
cpu=$(( t2 > t1 ? 100 * ((t2 - t1) - (i2 - i1)) / (t2 - t1) : 0 ))
read -r mt ma < <(awk '/^MemTotal/{t=$2} /^MemAvailable/{a=$2} END{print t, a}' /proc/meminfo)
ram=$(( 100 * (mt - ma) / mt ))
ram_txt="$(awk -v u=$((mt - ma)) -v t="$mt" 'BEGIN{printf "%.1f / %.0f GiB", u/1048576, t/1048576}')"
read -r disk disk_txt < <(df -h --output=pcent,used,size / | awk 'NR==2{gsub("%","",$1); print $1, $2 " / " $3}')

RUN="${XDG_RUNTIME_DIR:-/tmp}"
dnd="$(jq -r '.dnd // false' "$RUN/hypr-notifications.json" 2>/dev/null || echo false)"
[[ "$dnd" == true ]] || dnd=false
night=false; [[ "$(cat "${XDG_STATE_HOME:-$HOME/.local/state}/nightlight" 2>/dev/null)" == on ]] && night=true
game=false; [[ -f "$RUN/game-mode" ]] && game=true
focus=false; [[ -f "$RUN/focus-mode" ]] && focus=true
awake=false; systemctl --user is-active --quiet hypr-awake.service && awake=true
ghost=false; [[ "$(jq -r '.on // false' "$HOME/.local/state/hypr-privacy/ghost.json" 2>/dev/null)" == true ]] && ghost=true
profile="$(powerprofilesctl get 2>/dev/null || echo "")"

jq -cn --argjson dnd "$dnd" --argjson night "$night" --argjson game "$game" --argjson focus "$focus" --argjson awake "$awake" --argjson ghost "$ghost" --arg profile "$profile" \
       --argjson cpu "$cpu" --argjson temp "$(cpu_temp)" --argjson ram "$ram" --arg ramTxt "$ram_txt" \
       --argjson disk "$disk" --arg diskTxt "$disk_txt" --arg up "$(uptime -p | sed 's/^up //')" \
  '{cpu:$cpu, temp:$temp, ram:$ram, ramTxt:$ramTxt, disk:$disk, diskTxt:$diskTxt, uptime:$up,
    dnd:$dnd, night:$night, game:$game, focus:$focus, awake:$awake, ghost:$ghost, profile:$profile}'
