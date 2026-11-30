#!/usr/bin/env bash
# Privacy helper that runs as root (sudo NOPASSWD only for the copy in /usr/local/bin, which belongs to
# root; the one in ~/.config has no special rights). privacy-root-setup.sh installs it.
# Validates every argument: any process of the user can call it.
#   dns on|off|status          DNS shield: resolv.conf → dnscrypt-proxy (127.0.0.1, DoH + blocklist)
#                              or "off" = NetworkManager's normal DNS (captive portals, odd networks)
#   dns allow|unallow DOMAIN   allow-list (allowed-names.txt; dnscrypt-proxy reloads it by itself)
#   dns list FILE              installs a new blocklist (only lines that are domains)
#   hostname random|restore    random "DESKTOP-XXXXXXX"-style host name (ghost mode) / the previous one
#   cam off|on|status          unplugs the webcam from the USB bus (authorized=0) even if an app is using it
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
    # our own resolv.conf (NetworkManager no longer touches it); the symlink goes in case it was one
    [[ -L /etc/resolv.conf ]] && rm -f /etc/resolv.conf
    printf '# hypr DNS shield: dnscrypt-proxy (encrypted DNS + blocklist). Off: hypr-privacy-helper dns off\nnameserver 127.0.0.1\noptions edns0 trust-ad\n' > /etc/resolv.conf.hypr
    mv /etc/resolv.conf.hypr /etc/resolv.conf
}
dns_off() {
    rm -f "$NMCONF"
    nmcli general reload conf >/dev/null 2>&1 || systemctl reload NetworkManager
    # NetworkManager writes resolv.conf with the network's DNS again
    nmcli general reload dns-rc >/dev/null 2>&1 || systemctl restart NetworkManager
}
dns_status() {
    local on=false svc
    [[ -f "$NMCONF" ]] && grep -q '^nameserver 127.0.0.1' /etc/resolv.conf && on=true
    svc=$(systemctl is-active dnscrypt-proxy.service 2>/dev/null || true)
    printf '{"on":%s,"service":"%s"}\n' "$on" "$svc"
}

# Camera: USB video interface(s) (class 0e) → their USB device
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
        # 2026-11-30 (security): only a file owned by the user who called sudo. Before, any path was read as
        # root and its domain-looking lines landed in a world-readable list: a way to read root-only files.
        # Opened once (fd 3) and checked through that fd, so the path can't be swapped in between.
        exec 3< "$src" || { echo "no file" >&2; exit 2; }
        [[ -n ${SUDO_UID:-} && "$(stat -L -c %u /proc/self/fd/3)" == "$SUDO_UID" ]] || { echo "not your file" >&2; exit 2; }
        # Domains only (one per line); comments and junk out
        grep -E '^[a-z0-9_]([a-z0-9_.-]{0,251}[a-z0-9])?$' <&3 | grep -F . | head -n 2000000 > "$DC/blocked-names.txt.new" || true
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
        # Blends in among the Windows laptops of any public Wi-Fi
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
