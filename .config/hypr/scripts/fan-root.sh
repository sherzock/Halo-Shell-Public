#!/bin/sh
# fan-root.sh max|auto|cpu-cap|cpu-full (2026-11-27) — installed as /usr/local/bin/halo-fan (root, sudo
# NOPASSWD) by fan-root-setup.sh. Called by game mode and the heat alarm (waybar/scripts/battery-alert.sh).
#   max | auto   HP OMEN / Victus: hp-wmi's pwm1_enable, 0 = fans at full speed, 2 = the firmware's curve. On
#                Linux that curve ramps late: the laptop hit its thermal cut-off at ~14 min of DOOM.
#   cpu-cap      every CPU's top frequency to 75 % of its maximum (cpufreq, Intel and AMD): with the fans
#                already at full speed the CPU still sat at 99-101 °C (2026-11-27), next to its 105 °C limit
#   cpu-full     back to 100 %
# Fixed values only; nothing else is ever written.
set -u
case "${1:-}" in
  max|auto)
    v=2; [ "$1" = max ] && v=0
    for h in /sys/class/hwmon/hwmon*; do
        [ "$(cat "$h/name" 2>/dev/null)" = hp ] && [ -w "$h/pwm1_enable" ] || continue
        echo "$v" > "$h/pwm1_enable" && exit 0
    done
    echo "halo-fan: no HP fan control here" >&2; exit 1 ;;
  cpu-cap|cpu-full)
    pct=100; [ "$1" = cpu-cap ] && pct=75
    ok=1
    for p in /sys/devices/system/cpu/cpufreq/policy*; do
        max=$(cat "$p/cpuinfo_max_freq" 2>/dev/null) || continue
        echo $(( max * pct / 100 )) > "$p/scaling_max_freq" && ok=0
    done
    exit $ok ;;
  *) echo "usage: halo-fan max|auto|cpu-cap|cpu-full" >&2; exit 2 ;;
esac
