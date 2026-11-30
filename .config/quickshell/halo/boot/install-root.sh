#!/usr/bin/env bash
# install-root.sh (2026-11-25): run ONCE, by you, with sudo — Claude never runs this:
#     sudo ~/.config/quickshell/halo/boot/install-root.sh            install
#     sudo ~/.config/quickshell/halo/boot/install-root.sh --remove   take it out again
# Installs boot/halo-boot-root.sh as /usr/local/bin/halo-boot-root.sh (root:root 0755, your user/home filled
# in) and /etc/sudoers.d/halo-boot (NOPASSWD for that file only, checked with visudo). From then on the theme
# centre's APPLY (tools/apply-theme.sh) rebuilds and installs GRUB, Plymouth and SDDM in HALO's look.
# The first install of all three: `halo-boot-root.sh all` (Plymouth rebuilds the initramfs, ~20 s).
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run it with sudo" >&2; exit 1; }
U="${SUDO_USER:?run it with sudo from your user}"; HOMEDIR="$(getent passwd "$U" | cut -d: -f6)"
BIN=/usr/local/bin/halo-boot-root.sh; SUD=/etc/sudoers.d/halo-boot
if [[ ${1:-} == --remove ]]; then rm -f "$BIN" "$SUD"; echo "removed (the installed themes stay; the old helpers bring the old ones back)"; exit 0; fi
HERE="$(dirname "$(readlink -f "$0")")"
MAINSHA="$(sha256sum < "$HERE/sddm/Main.qml" | cut -d' ' -f1)"   # the login screen's code, pinned (2026-11-30)
sed -e "s|@USER@|$U|g" -e "s|@HOME@|$HOMEDIR|g" -e "s|@MAINSHA@|$MAINSHA|g" "$HERE/halo-boot-root.sh" > "$BIN.new"
chown root:root "$BIN.new"; chmod 0755 "$BIN.new"; mv "$BIN.new" "$BIN"
echo "$U ALL=(root) NOPASSWD: $BIN" > "$SUD.new"; chmod 0440 "$SUD.new"
visudo -cf "$SUD.new" >/dev/null && mv "$SUD.new" "$SUD" || { rm -f "$SUD.new"; echo "sudoers check failed" >&2; exit 1; }
echo "installed: $BIN + $SUD"
echo "now, as $U: python3 $(dirname "$(readlink -f "$0")")/make-boot.py all && sudo -n $BIN all"
