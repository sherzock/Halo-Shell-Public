#!/usr/bin/env bash
# Instalación única (2026-11-06) de la parte de privacidad que necesita root:
#   - mat2: quitar metadatos (balda 󰃢, Thunar → "Remove metadata")
#   - dnscrypt-proxy: escudo DNS = DNS cifrado (DoH/DNSCrypt, servidores sin logs ni filtros) + lista de
#     bloqueo de rastreadores (hagezi pro). Registro de bloqueos en /run/dnscrypt-proxy/blocked.log (legible
#     por el usuario: lo cuenta privacy-backend.sh)
#   - /usr/local/bin/hypr-privacy-helper (copia de root de privacy-helper-root.sh) con sudo NOPASSWD
# Uso: sudo ~/.config/hypr/scripts/privacy-root-setup.sh [--shield-off | --remove]
#   --remove      (2026-11-30, uninstall.sh) DNS normal, cámara conectada, el nombre de equipo de antes,
#                 dnscrypt-proxy parado con su config original; quita helper, sudoers y el drop-in. Los
#                 paquetes (mat2, dnscrypt-proxy) se quedan: pacman -Rns si no los quieres
#   --shield-off  lo instala todo pero deja el DNS del sistema como estaba (arch-restore/install.sh: en una
#                 instalación nueva se activa luego desde el menú de privacidad, Super+O)
set -euo pipefail

[[ $EUID -eq 0 ]] || { echo "Ejecutar con sudo" >&2; exit 1; }
SHIELD=1; [[ "${1:-}" == --shield-off ]] && SHIELD=0
# El usuario que lanzó sudo
USER_NAME=${SUDO_USER:-}; [[ -n $USER_NAME && $USER_NAME != root ]] || { echo "Ejecutar con sudo desde tu usuario" >&2; exit 1; }
USER_ID=$(id -u "$USER_NAME")
UHOME=$(getent passwd "$USER_NAME" | cut -d: -f6)
BASE=$UHOME/.config/hypr
HELPER=/usr/local/bin/hypr-privacy-helper
SUDOERS=/etc/sudoers.d/hypr-privacy
DC=/etc/dnscrypt-proxy
stamp=$(date +%Y%m%d-%H%M%S)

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
  echo "privacy root parts removed (mat2 and dnscrypt-proxy stay installed: pacman -Rns them if unwanted)"; exit 0
fi

echo "==> Paquetes"
pacman -S --needed --noconfirm mat2 dnscrypt-proxy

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
# Portales cautivos (wifi de hoteles, eduroam…): las comprobaciones de conectividad del sistema van fuera
sub(r"^# map_file = 'example-captive-portals.txt'$|^# map_file = '/etc/dnscrypt-proxy/captive-portals.txt'$",
    "map_file = '/etc/dnscrypt-proxy/captive-portals.txt'")
open(sys.argv[2], "w").write(s)
EOF
# Las listas: la de bloqueo la baja privacy-backend.sh (dns update) como usuario y la instala el helper
[[ -s "$DC/allowed-names.txt" ]] || : > "$DC/allowed-names.txt"
grep -q '^[a-z]' "$DC/blocked-names.txt" 2>/dev/null || : > "$DC/blocked-names.txt"
# El registro de bloqueos en /run (RuntimeDirectory no va a private/ con DynamicUser) y legible
mkdir -p /etc/systemd/system/dnscrypt-proxy.service.d
cat > /etc/systemd/system/dnscrypt-proxy.service.d/hypr.conf <<'EOF'
[Service]
ExecStartPre=+/bin/sh -c 'touch /run/dnscrypt-proxy/blocked.log && chown dnscrypt-proxy: /run/dnscrypt-proxy/blocked.log && chmod 644 /run/dnscrypt-proxy/blocked.log'
EOF
systemctl daemon-reload
systemctl disable --now dnscrypt-proxy.socket 2>/dev/null || true   # escucha él mismo en 127.0.0.1:53
systemctl enable --now dnscrypt-proxy.service
systemctl restart dnscrypt-proxy.service

echo "==> Lista de bloqueo y escudo DNS (como $USER_NAME)"
runuser -u "$USER_NAME" -- env XDG_RUNTIME_DIR=/run/user/$USER_ID "$UHOME/.config/waybar/scripts/privacy-backend.py" dns update \
    || echo "    (no se pudo bajar la lista ahora; se reintenta sola cada semana)"
if (( SHIELD )); then
    "$HELPER" dns on
    echo
    echo "Listo: escudo DNS activo (menú de privacidad, Super+O)."
else
    echo
    echo "Listo. El escudo DNS está instalado pero apagado: actívalo en el menú de privacidad (Super+O)."
fi
echo "Para deshacer el DNS:  sudo $HELPER dns off"
