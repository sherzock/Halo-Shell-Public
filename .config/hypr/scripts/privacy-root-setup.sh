#!/usr/bin/env bash
# One-time install (2026-11-06) of the privacy parts that need root:
#   - mat2: strip metadata (shelf 󰃢, Thunar → "Remove metadata")
#   - dnscrypt-proxy: DNS shield = encrypted DNS (DoH/DNSCrypt, servers without logs or filters) + a
#     tracker blocklist (hagezi pro). Block log in /run/dnscrypt-proxy/blocked.log (readable
#     by the user: privacy-backend.sh counts it)
#   - /usr/local/bin/hypr-privacy-helper (root's copy of privacy-helper-root.sh) with sudo NOPASSWD
# Usage: sudo ~/.config/hypr/scripts/privacy-root-setup.sh [--shield-off | --remove]
#   --remove      (2026-11-30, uninstall.sh) normal DNS, camera connected, the previous host name,
#                 dnscrypt-proxy stopped with its original config; removes the helper, sudoers and the drop-in. The
#                 packages (mat2, dnscrypt-proxy) stay: remove them with your package manager if unwanted
#   --shield-off  installs everything but leaves the system DNS as it was (arch-restore/install.sh: on a
#                 fresh install it's turned on later from the privacy menu, Super+O)
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Run it with sudo" >&2; exit 1; }
SHIELD=1; [[ "${1:-}" == --shield-off ]] && SHIELD=0
# The user who ran sudo
USER_NAME=${SUDO_USER:-}; [[ -n $USER_NAME && $USER_NAME != root ]] || { echo "Run it with sudo from your user" >&2; exit 1; }
USER_ID=$(id -u "$USER_NAME")
UHOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
BASE=$UHOME/.config/hypr
HELPER=/usr/local/bin/hypr-privacy-helper
SUDOERS=/etc/sudoers.d/hypr-privacy
DC=/etc/dnscrypt-proxy

if [[ ${1:-} == --remove ]]; then
  if [[ -x $HELPER ]]; then
    "$HELPER" dns off || true; "$HELPER" cam on || true; "$HELPER" hostname restore || true
  fi
  systemctl disable --now dnscrypt-proxy.service 2>/dev/null || true
  [[ -f "$DC/dnscrypt-proxy.toml.orig" ]] && mv "$DC/dnscrypt-proxy.toml.orig" "$DC/dnscrypt-proxy.toml"
  rm -f /etc/systemd/system/dnscrypt-proxy.service.d/hypr.conf
  rmdir /etc/systemd/system/dnscrypt-proxy.service.d 2>/dev/null || true
  systemctl daemon-reload
  rm -f "$HELPER" "$SUDOERS"; rm -rf /var/lib/hypr-privacy
  echo "privacy root parts removed (mat2 and dnscrypt-proxy stay installed: remove them with your package manager if unwanted)"; exit 0
fi

echo "==> Paquetes"
# any distro (2026-12-03, tools/distro.sh): this one's package manager, without its "sudo " (this runs as root)
# shellcheck source=/dev/null
. "$(dirname "$(readlink -f "$0")")/../../quickshell/halo/tools/distro.sh"; halo_distro
case $PM in
  pacman) pacman -S --needed --noconfirm mat2 dnscrypt-proxy ;;
  dnf)    dnf install -y mat2 dnscrypt-proxy ;;
  zypper) zypper --non-interactive install mat2 dnscrypt-proxy ;;
  apt)    apt-get install -y mat2 dnscrypt-proxy ;;
  *)      command -v mat2 >/dev/null && command -v dnscrypt-proxy >/dev/null ||
            { echo "install mat2 and dnscrypt-proxy with your package manager, then run this again"; exit 1; } ;;
esac

echo "==> Helper de root"
install -o root -g root -m 755 "$BASE/scripts/privacy-helper-root.sh" "$HELPER"
echo "$USER_NAME ALL=(root) NOPASSWD: $HELPER" > "$SUDOERS.tmp"
chmod 440 "$SUDOERS.tmp"
visudo -cf "$SUDOERS.tmp" >/dev/null && mv "$SUDOERS.tmp" "$SUDOERS"

echo "==> dnscrypt-proxy"
[[ -f "$DC/dnscrypt-proxy.toml.orig" ]] || cp -a "$DC/dnscrypt-proxy.toml" "$DC/dnscrypt-proxy.toml.orig"
python3 - "$DC/dnscrypt-proxy.toml.orig" "$DC/dnscrypt-proxy.toml" <<'EOF'
import re, sys
s = open(sys.argv[1]).read()
def sub(pat, rep):
    global s
    s, n = re.subn(pat, rep, s, count=1, flags=re.M)
    if n != 1: sys.exit(f"pattern not found: {pat}")
sub(r"^# enable_hot_reload = false$", "enable_hot_reload = true")
sub(r"^# blocked_names_file = .*$", "blocked_names_file = '/etc/dnscrypt-proxy/blocked-names.txt'")
sub(r"^# log_file = '/var/log/dnscrypt-proxy/blocked-names.log'$", "log_file = '/run/dnscrypt-proxy/blocked.log'")
sub(r"^# allowed_names_file = .*$", "allowed_names_file = '/etc/dnscrypt-proxy/allowed-names.txt'")
# Captive portals (hotel Wi-Fi, eduroam…): the system's connectivity checks go outside
sub(r"^# map_file = 'example-captive-portals.txt'$|^# map_file = '/etc/dnscrypt-proxy/captive-portals.txt'$",
    "map_file = '/etc/dnscrypt-proxy/captive-portals.txt'")
open(sys.argv[2], "w").write(s)
EOF
# The lists: privacy-backend.sh (dns update) downloads the blocklist as the user and the helper installs it
[[ -s "$DC/allowed-names.txt" ]] || : > "$DC/allowed-names.txt"
grep -q '^[a-z]' "$DC/blocked-names.txt" 2>/dev/null || : > "$DC/blocked-names.txt"
# The block log in /run (RuntimeDirectory doesn't go to private/ with DynamicUser) and readable
mkdir -p /etc/systemd/system/dnscrypt-proxy.service.d
cat > /etc/systemd/system/dnscrypt-proxy.service.d/hypr.conf <<'EOF'
[Service]
ExecStartPre=+/bin/sh -c 'touch /run/dnscrypt-proxy/blocked.log && chown dnscrypt-proxy: /run/dnscrypt-proxy/blocked.log && chmod 644 /run/dnscrypt-proxy/blocked.log'
EOF
systemctl daemon-reload
systemctl disable --now dnscrypt-proxy.socket 2>/dev/null || true   # it listens on 127.0.0.1:53 itself
systemctl enable --now dnscrypt-proxy.service
systemctl restart dnscrypt-proxy.service

echo "==> Blocklist and DNS shield (as $USER_NAME)"
runuser -u "$USER_NAME" -- env XDG_RUNTIME_DIR=/run/user/$USER_ID "$UHOME/.config/quickshell/halo/backends/privacy-backend.py" dns update \
    || echo "    (couldn't download the list now; it retries by itself every week)"
if (( SHIELD )); then
    "$HELPER" dns on
    echo
    echo "Done: DNS shield on (privacy menu, Super+O)."
else
    echo
    echo "Done. The DNS shield is installed but off: turn it on in the privacy menu (Super+O)."
fi
echo "Para deshacer el DNS:  sudo $HELPER dns off"
