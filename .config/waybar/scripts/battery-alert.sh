#!/usr/bin/env bash
# Avisos de batería y temperatura (battery-alert.service, se lanza al iniciar Hyprland).
# - Batería: baja (por defecto 20/10/5 %; los umbrales y suspender solo los elige Settings → Power) mientras descarga (una vez por umbral; al enchufar se rearma) y
#   "cargada" al llegar al 100 % enchufado (no hay límite de carga en este portátil).
# - Temperatura: CPU (coretemp, paquete) y la NVIDIA (solo si ya está despierta: nvidia-smi la
#   despertaría de D3cold). Avisa si pasa del umbral durante HOT_FOR s seguidos; se rearma al
#   bajar 10 °C. El aviso lleva el botón "System monitor" (quickshell/sysmon-menu).
set -uo pipefail
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/battery-alert.lock"; flock -n 9 || exit 0   # una sola instancia

BAT="$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -n1)"
# the NVIDIA GPU, found by vendor + display class (2026-11-26: was this laptop's 0000:02:00.0; desktops, other laptops)
GPU_PCI=""
for d in /sys/bus/pci/devices/*; do
  [[ "$(cat "$d/vendor" 2>/dev/null)" == 0x10de && "$(cat "$d/class" 2>/dev/null)" == 0x03* ]] && { GPU_PCI="$d"; break; }
done
CPU_HOT=95     # Arrow Lake: high/crit = 105 °C; con carga sostenida suele ir a 85-90
GPU_HOT=87
HOT_FOR=30     # segundos por encima del umbral antes de avisar (los picos cortos no cuentan)
TICK=10
SCRIPTS="$HOME/.config/waybar/scripts"

CORETEMP=""
for h in /sys/class/hwmon/hwmon*; do [[ "$(cat "$h/name" 2>/dev/null)" =~ ^(coretemp|k10temp|zenpower)$ ]] && CORETEMP="$h"; done   # Intel / AMD

notify() {   # notify URGENCIA ID TÍTULO CUERPO [monitor]
  "$HOME/.config/hypr/scripts/sound.sh" battery-low
  local args=(-a System -u "$1" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:$2" "$3" "$4")
  if [[ -n "${5:-}" ]]; then
    # en segundo plano (--wait espera al botón o a que se cierre); sin heredar el candado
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
  # --- batería (cada 30 s) ---
  if [[ -n "$BAT" ]] && (( tick % 3 == 0 )); then
    cap="$(cat "$BAT/capacity")"; status="$(cat "$BAT/status")"
    # umbrales de Settings → Power → Battery (battery.warn / critical / suspend; suspend 0 = nunca)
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

  # --- NVIDIA (solo si ya está despierta) ---
  if [[ "$(cat "$GPU_PCI/power/runtime_status" 2>/dev/null)" == active ]]; then
    g="$(timeout 3 nvidia-smi --query-gpu=temperature.gpu --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -dc 0-9)"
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

  tick=$(( tick + 1 ))
  sleep "$TICK"
done
