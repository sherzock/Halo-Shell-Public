#!/usr/bin/env bash
# Helper de privacidad que corre como root (sudo NOPASSWD solo para la copia de /usr/local/bin, que es de
# root; la de ~/.config no tiene permisos especiales). La instala privacy-root-setup.sh.
# Valida todos los argumentos: lo puede llamar cualquier proceso del usuario.
#   dns on|off|status          escudo DNS: resolv.conf → dnscrypt-proxy (127.0.0.1, DoH + lista de bloqueo)
#                              u "off" = DNS normal de NetworkManager (portales cautivos, redes raras)
#   dns allow|unallow DOMINIO  lista blanca (allowed-names.txt; dnscrypt-proxy la recarga sola)
#   dns list FICHERO           instala una lista de bloqueo nueva (solo líneas que sean dominios)
#   hostname random|restore    nombre de equipo aleatorio tipo "DESKTOP-XXXXXXX" (modo ghost) / el de antes
#   cam off|on|status          desconecta la webcam del bus USB (authorized=0) aunque una app la esté usando
set -euo pipefail
export PATH=/usr/bin:/usr/sbin

STATE=/var/lib/hypr-privacy
NMCONF=/etc/NetworkManager/conf.d/90-hypr-dns-shield.conf
DC=/etc/dnscrypt-proxy
mkdir -p "$STATE"

valid_domain() { [[ ${#1} -le 253 && "$1" =~ ^([a-z0-9_]([a-z0-9_-]{0,61}[a-z0-9_])?\.)+[a-z0-9-]{2,63}$ ]]; }

dns_on() {
    systemctl enable --now dnscrypt-proxy.service >/dev/null 2>&1
    printf '[main]\ndns=none\nrc-manager=unmanaged\n' > "$NMCONF"
    nmcli general reload conf >/dev/null 2>&1 || systemctl reload NetworkManager
    # resolv.conf propio (NetworkManager ya no lo toca); symlink fuera por si era uno
    [[ -L /etc/resolv.conf ]] && rm -f /etc/resolv.conf
    printf '# hypr DNS shield: dnscrypt-proxy (encrypted DNS + blocklist). Off: hypr-privacy-helper dns off\nnameserver 127.0.0.1\noptions edns0 trust-ad\n' > /etc/resolv.conf.hypr
    mv /etc/resolv.conf.hypr /etc/resolv.conf
}
dns_off() {
    rm -f "$NMCONF"
    nmcli general reload conf >/dev/null 2>&1 || systemctl reload NetworkManager
    # NetworkManager vuelve a escribir resolv.conf con el DNS de la red
    nmcli general reload dns-rc >/dev/null 2>&1 || systemctl restart NetworkManager
}
dns_status() {
    local on=false svc
    [[ -f "$NMCONF" ]] && grep -q '^nameserver 127.0.0.1' /etc/resolv.conf && on=true
    svc=$(systemctl is-active dnscrypt-proxy.service 2>/dev/null || true)
    printf '{"on":%s,"service":"%s"}\n' "$on" "$svc"
}

# Cámara: interfaz(es) USB de vídeo (clase 0e) → su dispositivo USB
cam_devices() {
    local d
    for d in /sys/bus/usb/devices/*; do
        [[ -f "$d/bInterfaceClass" ]] || continue
        [[ "$(cat "$d/bInterfaceClass")" == 0e ]] || continue
        readlink -f "$d/.."
    done | sort -u
}

cmd="${1:-}"; shift || true
case "$cmd" in
  dns)
    case "${1:-}" in
      on) dns_on; dns_status ;;
      off) dns_off; dns_status ;;
      status) dns_status ;;
      allow|unallow)
        d="${2,,}"; valid_domain "$d" || { echo "invalid domain" >&2; exit 2; }
        f="$DC/allowed-names.txt"; touch "$f"
        grep -vxF "$d" "$f" > "$f.tmp" || true
        [[ "$1" == allow ]] && echo "$d" >> "$f.tmp"
        chmod 644 "$f.tmp"; mv "$f.tmp" "$f" ;;
      list)
        src="${2:-}"; [[ -f "$src" && ! -L "$src" ]] || { echo "no file" >&2; exit 2; }
        # Solo dominios (una línea cada uno); comentarios y basura fuera
        grep -E '^[a-z0-9_]([a-z0-9_.-]{0,251}[a-z0-9])?$' "$src" | grep -F . | head -n 2000000 > "$DC/blocked-names.txt.new" || true
        n=$(wc -l < "$DC/blocked-names.txt.new")
        (( n > 1000 )) || { rm -f "$DC/blocked-names.txt.new"; echo "list too small ($n)" >&2; exit 3; }
        chmod 644 "$DC/blocked-names.txt.new"; mv "$DC/blocked-names.txt.new" "$DC/blocked-names.txt"
        echo "$n" ;;
      *) echo "uso: dns on|off|status|allow D|unallow D|list FICHERO" >&2; exit 1 ;;
    esac ;;
  hostname)
    case "${1:-}" in
      random)
        [[ -f "$STATE/hostname.orig" ]] || hostnamectl hostname --static > "$STATE/hostname.orig"
        # Se camufla entre los portátiles con Windows de cualquier wifi pública
        new="DESKTOP-$(tr -dc 'A-Z0-9' < /dev/urandom | head -c 7)"
        hostnamectl hostname "$new"
        echo "$new" ;;
      restore)
        if [[ -f "$STATE/hostname.orig" ]]; then
            hostnamectl hostname "$(cat "$STATE/hostname.orig")"; rm -f "$STATE/hostname.orig"
        fi
        hostnamectl hostname --static ;;
      *) echo "uso: hostname random|restore" >&2; exit 1 ;;
    esac ;;
  cam)
    case "${1:-}" in
      off|on)
        v=$([[ "$1" == off ]] && echo 0 || echo 1)
        if [[ "$1" == off ]]; then cam_devices > "$STATE/cams"; fi
        while read -r dev; do
            [[ "$dev" == /sys/devices/* && -f "$dev/authorized" ]] && echo "$v" > "$dev/authorized"
        done < <(cat "$STATE/cams" 2>/dev/null)
        [[ "$1" == on ]] && rm -f "$STATE/cams"
        echo "$1" ;;
      status) [[ -s "$STATE/cams" ]] && echo off || echo on ;;
      *) echo "uso: cam off|on|status" >&2; exit 1 ;;
    esac ;;
  *) echo "uso: $0 dns …|hostname …|cam …" >&2; exit 1 ;;
esac
