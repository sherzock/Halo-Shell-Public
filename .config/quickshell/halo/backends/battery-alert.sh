#!/usr/bin/env bash
# Battery and temperature notices (battery-alert.service, started with Hyprland).
# - Battery: low (20/10/5 % by default; only Settings → Power chooses the thresholds and suspend) while discharging (once per threshold; re-armed when plugged in) and
#   "charged" on reaching 100 % plugged in (this laptop has no charge limit).
# - Temperature: CPU (coretemp, package) and the NVIDIA GPU (only if already awake: nvidia-smi would
#   wake it from D3cold). Warns if it stays over the threshold for HOT_FOR s in a row; re-arms after
#   dropping 10 °C. The notice has a "System monitor" button (quickshell/sysmon-menu).
set -uo pipefail
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/battery-alert.lock"; flock -n 9 || exit 0   # a single instance

BAT="$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1)"
# the NVIDIA GPU, found by vendor + display class (2026-11-26: was this laptop's 0000:02:00.0; desktops, other laptops)
GPU_PCI=""
for d in /sys/bus/pci/devices/*; do
  [[ "$(cat "$d/vendor" 2>/dev/null)" == 0x10de && "$(cat "$d/class" 2>/dev/null)" == 0x03* ]] && { GPU_PCI="$d"; break; }
done
CPU_HOT=95     # Arrow Lake: high/crit = 105 °C; under sustained load it usually runs at 85-90
GPU_HOT=87
# fans to full speed above these (2026-11-27, HP: hypr/scripts/fan-root.sh), back to auto 10 °C under, unless game
# mode wants them on; and from LOG_AT on every reading goes to the journal, so a heat shutdown leaves a trace
CPU_FAN=90; GPU_FAN=83; LOG_AT=80; fan_forced=false
# and if the CPU stays at CPU_CAP or more for CAP_FOR s even so, its top frequency drops to 75 % until it is
# under CPU_UNCAP (2026-11-27: 99-101 °C with the fans at full speed)
CPU_CAP=97; CAP_FOR=20; CPU_UNCAP=80; cap_hot=0; capped=false
fan() { [[ -x /usr/local/bin/halo-fan ]] && sudo -n /usr/local/bin/halo-fan "$1" >/dev/null 2>&1; }
fan cpu-full   # a cap left by a previous run (the service restarted while hot) never outlives it
HOT_FOR=30     # seconds over the threshold before warning (short spikes don't count)
TICK=10
SCRIPTS="$HOME/.config/quickshell/halo/backends"

CORETEMP=""
for h in /sys/class/hwmon/hwmon*; do [[ "$(cat "$h/name" 2>/dev/null)" =~ ^(coretemp|k10temp|zenpower)$ ]] && CORETEMP="$h"; done   # Intel / AMD

notify() {   # notify URGENCY ID TITLE BODY [monitor]
  "$HOME/.config/hypr/scripts/sound.sh" battery-low
  local args=(-a System -u "$1" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:$2" "$3" "$4")
  if [[ -n "${5:-}" ]]; then
    # in the background (--wait waits for the button or for it to close); without inheriting the lock
    ( exec 9>&-
      [[ "$(notify-send "${args[@]}" -A monitor="System monitor" --wait)" == monitor ]] \
        && exec "$SCRIPTS/qs-menu.sh" sysmon-menu center ) &
  else
    notify-send "${args[@]}"
  fi
}

warned=100; full_told=false
cpu_hot=0; gpu_hot=0; cpu_warned=false; gpu_warned=false
tick=0
while true; do
  # --- battery (every 30 s) ---
  if [[ -n "$BAT" ]] && (( tick % 3 == 0 )); then
    cap="$(cat "$BAT/capacity")"; status="$(cat "$BAT/status")"
    # thresholds from Settings → Power → Battery (battery.warn / critical / suspend; suspend 0 = never)
    read -r b_warn b_crit b_susp < <(jq -r '[.battery.warn // 20, .battery.critical // 10, .battery.suspend // 0] | @tsv' "$HOME/.config/hypr/settings.json" 2>/dev/null || echo "20 10 0")
    if [[ "$status" == Discharging ]]; then
      if (( b_susp > 0 && cap <= b_susp && warned > b_susp )); then
        notify critical battery "Battery at $cap%: suspending" "Suspending in 30 s to protect your work. Plug in to cancel."
        warned=$b_susp
        ( exec 9>&-; sleep 30
          [[ "$(cat "$BAT/status")" == Discharging ]] && systemctl suspend ) &
      elif (( cap <= 5 && warned > 5 && b_susp < 5 )); then notify critical battery "Battery critical: $cap%" "Plug in now, the laptop will shut down soon"; warned=5
      elif (( cap <= b_crit && warned > b_crit )); then notify critical battery "Battery very low: $cap%" "Plug in the charger"; warned=$b_crit
      elif (( cap <= b_warn && warned > b_warn )); then notify normal battery "Battery low: $cap%" "Consider plugging in the charger"; warned=$b_warn
      fi
      full_told=false
    else
      warned=100
      if [[ "$full_told" == false ]] && (( cap >= 100 )); then
        notify low battery "Battery fully charged" "You can unplug the charger"; full_told=true
      fi
    fi
  fi

  # --- CPU ---
  if [[ -n "$CORETEMP" ]]; then
    t=$(( $(cat "$CORETEMP/temp1_input") / 1000 ))
    if (( t >= CPU_HOT )); then cpu_hot=$(( cpu_hot + TICK )); else cpu_hot=0; fi
    if [[ "$cpu_warned" == false ]] && (( cpu_hot >= HOT_FOR )); then
      notify critical thermal-cpu "CPU is hot: ${t}°C" "Above ${CPU_HOT}°C for ${HOT_FOR}s, it will throttle. Check what is using it." monitor
      cpu_warned=true
    elif [[ "$cpu_warned" == true ]] && (( t < CPU_HOT - 10 )); then
      cpu_warned=false
    fi
  fi

  # --- NVIDIA (only if already awake) ---
  if [[ "$(cat "$GPU_PCI/power/runtime_status" 2>/dev/null)" == active ]]; then
    g="$(timeout 3 nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1 | cut -d. -f1 | tr -dc 0-9)"   # newer drivers print "46.09" (2026-11-27: read as 4609)
    if [[ -n "$g" ]]; then
      if (( g >= GPU_HOT )); then gpu_hot=$(( gpu_hot + TICK )); else gpu_hot=0; fi
      if [[ "$gpu_warned" == false ]] && (( gpu_hot >= HOT_FOR )); then
        notify critical thermal-gpu "GPU is hot: ${g}°C" "Above ${GPU_HOT}°C for ${HOT_FOR}s. Check the fans and the vents." monitor
        gpu_warned=true
      elif [[ "$gpu_warned" == true ]] && (( g < GPU_HOT - 10 )); then
        gpu_warned=false
      fi
    fi
  else
    gpu_hot=0
  fi

  # --- fans and heat log ---
  ct=${t:-0}; gt=${g:-0}
  (( ct >= LOG_AT || gt >= LOG_AT )) && echo "heat: cpu ${ct}°C gpu ${gt}°C fans_forced=$fan_forced"
  if (( ct >= CPU_FAN || gt >= GPU_FAN )); then
    [[ $fan_forced == false ]] && fan max && { fan_forced=true; echo "heat: fans to full speed"; }
  elif [[ $fan_forced == true ]] && (( ct < CPU_FAN - 10 && gt < GPU_FAN - 10 )); then
    [[ -f ${XDG_RUNTIME_DIR:-/tmp}/game-mode ]] || fan auto
    fan_forced=false; echo "heat: fans back to auto"
  fi
  if (( ct >= CPU_CAP )); then cap_hot=$(( cap_hot + TICK )); else cap_hot=0; fi
  if [[ $capped == false ]] && (( cap_hot >= CAP_FOR )) && fan cpu-cap; then
    capped=true; echo "heat: CPU capped to 75 %"
    notify normal thermal-cap "CPU slowed down to cool off" "It stayed at ${ct}°C with the fans at full speed. Full speed again under ${CPU_UNCAP}°C."
  elif [[ $capped == true ]] && (( ct < CPU_UNCAP )); then
    fan cpu-full; capped=false; echo "heat: CPU back to full speed"
  fi
  g=""

  tick=$(( tick + 1 ))
  sleep "$TICK"
done
