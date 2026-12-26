#!/usr/bin/env bash
# input-root-setup.sh (2026-12-24): keep mice and keyboards awake under powertop. Run it yourself, once:
#     sudo ~/.config/hypr/system/input/input-root-setup.sh            install
#     sudo ~/.config/hypr/system/input/input-root-setup.sh --remove   the oneshot and the udev rule out
# Installs /usr/local/bin/keep-input-awake (every USB HID device, not two IDs), /etc/udev/rules.d/
# 50-halo-input-awake.rules (plugged in later) and a powertop.service drop-in (Type=oneshot) so the steps
# after powertop really run after it. Then it applies all of it at once — no reboot.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run it with sudo" >&2; exit 1; }
D="$(dirname "$(readlink -f "$0")")"
if [[ ${1:-} == --remove ]]; then
  rm -f /etc/udev/rules.d/50-halo-input-awake.rules /etc/systemd/system/powertop.service.d/halo-oneshot.conf
  udevadm control --reload-rules; systemctl daemon-reload; echo "removed (keep-input-awake stays)"; exit 0
fi
install -m 755 "$D/keep-input-awake" /usr/local/bin/keep-input-awake
install -m 644 "$D/50-halo-input-awake.rules" /etc/udev/rules.d/50-halo-input-awake.rules
if systemctl cat powertop.service >/dev/null 2>&1; then
  mkdir -p /etc/systemd/system/powertop.service.d
  install -m 644 "$D/powertop-oneshot.conf" /etc/systemd/system/powertop.service.d/halo-oneshot.conf
  systemctl daemon-reload
fi
udevadm control --reload-rules
/usr/local/bin/keep-input-awake
[[ -f /etc/sysctl.d/70-halo-gaming.conf ]] && sysctl -q -p /etc/sysctl.d/70-halo-gaming.conf
echo "done. Check: grep . /sys/bus/usb/devices/*/power/control"
