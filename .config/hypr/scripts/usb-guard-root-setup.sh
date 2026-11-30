#!/usr/bin/env bash
# One-time install (2026-11-06) of the USB guard: root helper + udev rule + sudo NOPASSWD.
# See usb-guard-root.sh. External receivers/keyboards plugged in now are marked as known.
# Usage: sudo ~/.config/hypr/scripts/usb-guard-root-setup.sh [--remove]
#   --remove (2026-11-30, uninstall.sh): removes the rule, the helper and sudoers, and gives every device its driver back
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "Run it with sudo" >&2; exit 1; }
# The user who ran sudo
U=${SUDO_USER:-}; [[ -n $U && $U != root ]] || { echo "Run it with sudo from your user" >&2; exit 1; }
BASE="$(getent passwd "$U" | cut -d: -f6)/.config/hypr"
HELPER=/usr/local/bin/hypr-usb-guard
SUDOERS=/etc/sudoers.d/hypr-usb-guard
RULE=/etc/udev/rules.d/90-hypr-usb-guard.rules
if [[ ${1:-} == --remove ]]; then
  rm -f "$RULE" "$HELPER" "$SUDOERS"; rm -rf /etc/hypr-usb-guard /run/hypr-usb-guard
  udevadm control --reload
  for a in /sys/bus/usb/devices/*/authorized; do [[ $(cat "$a") == 0 ]] && echo 1 > "$a"; done
  echo "USB guard removed (every USB device authorized again)"; exit 0
fi

install -o root -g root -m 755 "$BASE/scripts/usb-guard-root.sh" "$HELPER"
echo "$U ALL=(root) NOPASSWD: $HELPER" > "$SUDOERS.tmp"
chmod 440 "$SUDOERS.tmp"
visudo -cf "$SUDOERS.tmp" >/dev/null && mv "$SUDOERS.tmp" "$SUDOERS"
echo 'ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", RUN+="/usr/local/bin/hypr-usb-guard udev %k"' > "$RULE"
udevadm control --reload
echo "Dispositivos externos conocidos: $("$HELPER" remember-current)"
echo "Done. While the screen is locked, new external USB devices get no driver until you allow them."
