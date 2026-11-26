#!/usr/bin/env bash
# Proton VPN en el menú Wi-Fi (~/.config/quickshell/wifi-menu), sobre la CLI oficial (proton-vpn-cli).
#   state                  → JSON: connected, server, city, country, load, ip, gui (app gráfica abierta), recents
#   connect [PAÍS|SERVER]  → sin argumento el más rápido; "ES"/"Spain" = el más rápido del país; "ES#229" = ese servidor
#   disconnect | close-gui | signin
# El estado sale de NetworkManager (conexión wireguard "ProtonVPN XX#N"), así funciona aunque la app
# gráfica esté abierta; la CLI se niega a conectar/desconectar mientras la app está abierta.
# Ciudad y carga: de la lista de servidores que guarda Proton (~/.cache/Proton/VPN/serverlist.json).
set -uo pipefail

APP="Proton VPN"
CACHE="$HOME/.cache/Proton/VPN"
STATE_DIR="$HOME/.local/state/hypr-vpn"
RECENTS="$STATE_DIR/recents"   # últimos países usados (código), uno por línea
mkdir -p "$STATE_DIR"

notify() { notify-send -a "$APP" -h "string:x-canonical-private-synchronous:$APP" "$1" "${2:-}" || true; }
refresh_waybar() { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 & }   # la barra (Quickshell) relee wifi/bt
gui_running() { pgrep -f '/usr/bin/protonvpn-app' >/dev/null; }
country_name() { jq -r --arg c "$1" '.["3166-1"][] | select(.alpha_2 == $c) | .common_name // .name' /usr/share/iso-codes/json/iso_3166-1.json 2>/dev/null; }

# Ciudad y carga de un servidor (la lista pesa ~25 MB: se guarda el resultado 2 min por servidor)
server_info() {
  local f="$STATE_DIR/server-${1//[^A-Za-z0-9]/_}.json"
  if [[ ! -s "$f" || -n "$(find "$f" -mmin +2)" ]]; then
    jq -c --arg n "$1" 'first(.LogicalServers[] | select(.Name == $n) | {city: .City, load: .Load})' \
      "$CACHE/serverlist.json" > "$f" 2>/dev/null || echo '{}' > "$f"
  fi
  cat "$f"
}

state() {
  local name uuid server code info="{}" recents
  IFS=: read -r name uuid < <(nmcli -e no -t -f NAME,UUID,TYPE con show --active | awk -F: '$3=="wireguard" && $1 ~ /^ProtonVPN /{print $1":"$2; exit}')
  recents="$( (cat "$RECENTS" 2>/dev/null || true) | while read -r c; do [[ -n "$c" ]] && jq -cn --arg c "$c" --arg n "$(country_name "$c")" '{code:$c, name:($n | if . == "" then $c else . end)}'; done | jq -sc .)"
  if [[ -n "${name:-}" ]]; then
    server="${name#ProtonVPN }"; code="${server%%#*}"; code="${code%%-*}"
    [[ -s "$CACHE/serverlist.json" ]] && info="$(server_info "$server")"
    jq -cn --arg s "$server" --arg c "$(country_name "$code")" --arg ip "$(nmcli -g IP4.ADDRESS con show uuid "$uuid" | head -n1 | cut -d/ -f1)" \
      --argjson info "${info:-{\}}" --argjson gui "$(gui_running && echo true || echo false)" --argjson recents "$recents" \
      '{connected:true, server:$s, country:$c, city:($info.city // ""), load:($info.load // null), ip:$ip, gui:$gui, recents:$recents}'
  else
    jq -cn --argjson gui "$(gui_running && echo true || echo false)" --argjson recents "$recents" '{connected:false, gui:$gui, recents:$recents}'
  fi
}

# Recuerda el país (máx. 4, el último primero)
remember() {
  local c="${1^^}"
  [[ "$c" =~ ^[A-Z]{2}$ ]] || return 0
  { echo "$c"; grep -vx "$c" "$RECENTS" 2>/dev/null; } | head -n4 > "$RECENTS.tmp" && mv "$RECENTS.tmp" "$RECENTS"
}

# Mensaje de error de la CLI en una línea (sin el "Error:" ni los consejos)
err_line() { grep -v '^\s*$' <<<"$1" | sed 's/^Error: //' | head -n1; }

cmd="${1:-state}"; shift || true
case "$cmd" in
  state) state ;;
  connect)
    if gui_running; then echo "Close the Proton VPN app first" >&2; exit 1; fi
    target="${1:-}"; args=()
    if [[ "$target" == *"#"* ]]; then args=("$target")
    elif [[ -n "$target" ]]; then args=(--country "$target"); fi
    if out="$(timeout 60 protonvpn connect "${args[@]}" 2>&1)" && grep -q '^Connected to' <<<"$out"; then
      line="$(grep -m1 '^Connected to' <<<"$out")"
      server="$(sed -n 's/^Connected to \([^ ]*\) .*/\1/p' <<<"$line")"
      remember "${server%%#*}"
      notify "VPN connected" "${line%. }"
      refresh_waybar
    else
      msg="$(err_line "$out")"
      [[ "$out" == *"Authentication required"* ]] && msg="Not signed in"
      notify "VPN connection failed" "$msg"; echo "$msg" >&2; exit 1
    fi ;;
  disconnect)
    if gui_running; then echo "Close the Proton VPN app first" >&2; exit 1; fi
    if out="$(timeout 30 protonvpn disconnect 2>&1)"; then notify "VPN disconnected"; refresh_waybar
    else msg="$(err_line "$out")"; notify "Couldn't disconnect" "$msg"; echo "$msg" >&2; exit 1; fi ;;
  close-gui)
    # SIGTERM: la app se cierra sin tocar la conexión (sigue activa en NetworkManager)
    pkill -f '/usr/bin/protonvpn-app'
    for _ in 1 2 3 4 5 6 7 8 9 10; do gui_running || exit 0; sleep 0.3; done
    exit 1 ;;
  signin)
    kitty --class proton-signin --title "Proton VPN sign in" sh -c 'protonvpn signin; echo; read -r -p "Press Enter to close" _' &>/dev/null & disown ;;
  *) echo "uso: $0 state|connect [PAÍS|SERVER]|disconnect|close-gui|signin" >&2; exit 1 ;;
esac
