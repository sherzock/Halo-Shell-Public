#!/bin/sh
# fan-root.sh max|auto|cpu-cap|cpu-full (2026-11-27) — installed as /usr/local/bin/halo-fan (root, sudo
# NOPASSWD) by fan-root-setup.sh. Called by game mode and the heat alarm (halo/backends/battery-alert.sh).
#   max | auto   HP OMEN / Victus: hp-wmi's pwm1_enable, 0 = fans at full speed, 2 = the firmware's curve. On
#                Linux that curve ramps late: the laptop hit its thermal cut-off at ~14 min of DOOM.
#   cpu-cap      every CPU's top frequency to 75 % of its maximum (cpufreq, Intel and AMD): with the fans
#                already at full speed the CPU still sat at 99-101 °C (2026-11-27), next to its 105 °C limit
#   cpu-full     back to 100 %
#   cpu-90 | cpu-80 | cpu-70 | cpu-60   the same, in steps (2026-12-20): game mode's governor
#                (quickshell/halo/backends/game-governor.py) takes the CPU down one step at a time over its limit
#   game-prio PID | game-prio-off PID   a game's process (yours only) to nice -5 and disk priority 0, or back
#   sched-game | sched-off   (2026-12-24, CachyOS's gaming profile) the sched_ext scheduler scx_lavd (package
#                scx-scheds) while game mode is on, as the transient unit halo-scx: it keeps the game's frame
#                threads on time under load. Nothing if it isn't installed, or another sched_ext one runs.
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
  cpu-cap|cpu-full|cpu-90|cpu-80|cpu-70|cpu-60)
    case "$1" in cpu-cap) pct=75 ;; cpu-full) pct=100 ;; *) pct=${1#cpu-} ;; esac
    ok=1
    for p in /sys/devices/system/cpu/cpufreq/policy*; do
        max=$(cat "$p/cpuinfo_max_freq" 2>/dev/null) || continue
        echo $(( max * pct / 100 )) > "$p/scaling_max_freq" && ok=0
    done
    exit $ok ;;
  game-prio|game-prio-off)
    # a game's process ahead of the rest (2026-12-20, game mode's governor): nice -5 and the best disk priority
    # of the normal class for each of its threads; -off: back to 0 / 4. Only a process of the user who ran sudo.
    pid=${2:-}
    case $pid in ''|*[!0-9]*) exit 2 ;; esac
    [ -d "/proc/$pid" ] && [ "$(stat -c %u "/proc/$pid")" = "${SUDO_UID:-none}" ] || exit 3
    n=-5; io=0; [ "$1" = game-prio-off ] && { n=0; io=4; }
    for t in /proc/"$pid"/task/*; do
        tid=${t##*/}
        renice -n "$n" -p "$tid" >/dev/null 2>&1
        ionice -c 2 -n "$io" -p "$tid" >/dev/null 2>&1
    done
    exit 0 ;;
  sched-game)
    [ -x /usr/bin/scx_lavd ] && [ -d /sys/kernel/sched_ext ] || exit 4
    systemctl -q is-active halo-scx && exit 0
    [ "$(cat /sys/kernel/sched_ext/state 2>/dev/null)" = disabled ] || exit 0   # someone else's scheduler
    f=""; /usr/bin/scx_lavd --help 2>&1 | grep -q -- --performance && f=--performance
    systemd-run --quiet --collect --unit=halo-scx -p Restart=no /usr/bin/scx_lavd $f
    exit $? ;;
  sched-off) systemctl stop halo-scx 2>/dev/null; exit 0 ;;
  *) echo "usage: halo-fan max|auto|cpu-cap|cpu-full|cpu-90|cpu-80|cpu-70|cpu-60|game-prio PID|game-prio-off PID|sched-game|sched-off" >&2; exit 2 ;;
esac
