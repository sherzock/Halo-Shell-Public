#!/usr/bin/env bash
# Modo ghost (Super+Shift+G, menú de privacidad, accesos rápidos del reloj): para wifis públicas.
#   on:  escudo DNS (cifrado + bloqueo) → nombre de equipo aleatorio "DESKTOP-XXXXXXX" → reconecta la wifi
#        (MAC nueva: NetworkManager ya usa una MAC aleatoria en cada conexión, ver
#        /etc/NetworkManager/conf.d/mac-ranodmization.conf; y el DHCP ve el nombre nuevo) → Proton VPN
#   off: desconecta la VPN (si la conectó él), devuelve el nombre de equipo y el DNS como estaban
#   ghost-mode.sh [toggle | on | off | status]
# Estado: ~/.local/state/hypr-privacy/ghost.json (sobrevive al reinicio, igual que el nombre cambiado).
set -uo pipefail
STATE="$HOME/.local/state/hypr-privacy/ghost.json"
HELPER=/usr/local/bin/hypr-privacy-helper
VPN="$HOME/.config/waybar/scripts/vpn-backend.sh"
mkdir -p "${STATE%/*}"

notify() { notify-send -a "Ghost mode" -h boolean:suppress-sound:true -h string:x-canonical-private-synchronous:ghost-mode "$@" || true; }
bar()    { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }
is_on()  { [[ "$(jq -r '.on // false' "$STATE" 2>/dev/null)" == true ]]; }
vpn_on() { [[ "$("$VPN" state 2>/dev/null | jq -r .connected)" == true ]]; }
dns_on() { [[ -f /etc/NetworkManager/conf.d/90-hypr-dns-shield.conf ]] && grep -q '^nameserver 127.0.0.1' /etc/resolv.conf; }

on() {
    if [[ ! -x $HELPER ]]; then
        notify "Ghost mode needs a one-time setup" "sudo ~/.config/hypr/scripts/privacy-root-setup.sh"; exit 1
    fi
    local dns_was=false vpn_was=false host wifi
    dns_on && dns_was=true
    vpn_on && vpn_was=true
    notify "GHOST MODE" "Going dark…"
    setsid -f "$HOME/.config/hypr/scripts/screen-fx.sh" glitch >/dev/null 2>&1   # glitch de pantalla
    $dns_was || sudo -n "$HELPER" dns on >/dev/null
    host=$(sudo -n "$HELPER" hostname random)
    # Reconectar la wifi: MAC aleatoria nueva y DHCP con el nombre nuevo
    wifi=$(nmcli -t -f NAME,TYPE con show --active | awk -F: '$2=="802-11-wireless"{print $1; exit}')
    if [[ -n "$wifi" ]] && ! $vpn_was; then
        nmcli con up id "$wifi" >/dev/null 2>&1
        for _ in $(seq 20); do [[ "$(nmcli networking connectivity check 2>/dev/null)" == full ]] && break; sleep 1; done
    fi
    jq -n --argjson d "$dns_was" --argjson v "$vpn_was" --arg h "$host" --argjson t "$(date +%s)" \
        '{on: true, since: $t, hostname: $h, dns_was: $d, vpn_was: $v}' > "$STATE"
    if ! $vpn_was; then
        "$VPN" close-gui >/dev/null 2>&1
        "$VPN" connect >/dev/null 2>&1 || notify "Ghost mode: VPN failed" "Everything else is on. Connect it from the Wi-Fi menu."
    fi
    local mac; mac=$(cat "$(ls -d /sys/class/net/*/wireless 2>/dev/null | head -1)/../address" 2>/dev/null)   # the Wi-Fi card, any name
    notify "GHOST MODE ON" "VPN · encrypted DNS + blocklist · host $host${mac:+ · MAC $mac}"
    bar
}

off() {
    is_on || { notify "Ghost mode is already off"; return; }
    local dns_was vpn_was
    dns_was=$(jq -r .dns_was "$STATE"); vpn_was=$(jq -r .vpn_was "$STATE")
    setsid -f "$HOME/.config/hypr/scripts/screen-fx.sh" glitch 300 >/dev/null 2>&1
    [[ "$vpn_was" == true ]] || "$VPN" disconnect >/dev/null 2>&1
    sudo -n "$HELPER" hostname restore >/dev/null
    [[ "$dns_was" == true ]] || sudo -n "$HELPER" dns off >/dev/null
    jq -n '{on: false}' > "$STATE"
    notify "GHOST MODE OFF" "Hostname $(hostnamectl hostname) · DNS $([[ "$dns_was" == true ]] && echo shield || echo "from the network")"
    bar
}

case "${1:-toggle}" in
  toggle) if is_on; then off; else on; fi ;;
  on)     is_on || on ;;
  off)    off ;;
  status) jq -c . "$STATE" 2>/dev/null || echo '{"on":false}' ;;
  *) echo "uso: $0 [toggle | on | off | status]" >&2; exit 1 ;;
esac
