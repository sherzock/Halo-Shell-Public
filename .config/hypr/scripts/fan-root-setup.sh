#!/usr/bin/env bash
# fan-root-setup.sh (2026-11-27): one-time root step for fan control on HP laptops (see fan-root.sh).
#   sudo ~/.config/hypr/scripts/fan-root-setup.sh
# Installs /usr/local/bin/halo-fan and lets your user run exactly that (sudo -n) from game mode and the
# heat alarm. Undo: sudo rm /usr/local/bin/halo-fan /etc/sudoers.d/halo-fan
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run it with sudo" >&2; exit 1; }
U=${SUDO_USER:-}; [[ -n $U && $U != root ]] || { echo "run it with sudo from your user" >&2; exit 1; }
UHOME=$(getent passwd "$U" | cut -d: -f6)
install -o root -g root -m 755 "$UHOME/.config/hypr/scripts/fan-root.sh" /usr/local/bin/halo-fan
echo "$U ALL=(root) NOPASSWD: /usr/local/bin/halo-fan" > /etc/sudoers.d/halo-fan.tmp
chmod 440 /etc/sudoers.d/halo-fan.tmp
visudo -cf /etc/sudoers.d/halo-fan.tmp >/dev/null && mv /etc/sudoers.d/halo-fan.tmp /etc/sudoers.d/halo-fan
echo "halo-fan installed. Test: sudo -n /usr/local/bin/halo-fan max; sudo -n /usr/local/bin/halo-fan auto"
