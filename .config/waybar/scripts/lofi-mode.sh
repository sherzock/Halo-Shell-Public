#!/usr/bin/env bash
# Modo lofi (Super+Shift+D, "LOFI" de la barra): todo a la vez para concentrarse a gusto.
#   - modo focus (ventanas sin foco oscurecidas + no molestar), si no estaba ya
#   - luz cálida (luz nocturna), si no estaba ya
#   - música: si ya suena algo (que no sea el navegador) se queda; si no, una radio lofi con mpv
#     (settings.json → lofi.stream; por defecto laut.fm/lofi). La para al salir.
#     2026-11-26: lofi.stream también puede ser un enlace de Spotify (álbum, playlist, canción o spotify:…):
#     se lo pide a la app de Spotify por MPRIS (playerctl open), abriéndola si hace falta; al salir, pausa.
#   - lluvia de píxeles en el escritorio (~/.config/quickshell/desktop)
# Al salir deja focus y luz nocturna como estaban.
#   lofi-mode.sh [toggle | on | off | status | title]
# Estado: $XDG_RUNTIME_DIR/lofi-mode (JSON {since, focus_was, night_was, stream}); no sobrevive a un reinicio.
set -uo pipefail
STATE="${XDG_RUNTIME_DIR:-/tmp}/lofi-mode"
SOCK="${XDG_RUNTIME_DIR:-/tmp}/hypr-lofi.sock"
DIR="$(dirname "$(readlink -f "$0")")"
UNIT=hypr-lofi
DEFAULT_STREAM="https://stream.laut.fm/lofi"

notify() { notify-send -a "Lofi" -h boolean:suppress-sound:true -h string:x-canonical-private-synchronous:lofi-mode "$@" || true; }
bar()    { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }

# ¿Suena ya algo que no sea el navegador?
music_playing() {
    local p
    while read -r p; do
        [[ -z "$p" || "$p" =~ firefox|zen|chrom|brave|vivaldi|opera|plasma-browser|edge ]] && continue
        [[ "$(playerctl -p "$p" status 2>/dev/null)" == Playing ]] && return 0
    done < <(playerctl -l 2>/dev/null)
    return 1
}

# open.spotify.com/album/ID?si=… o spotify:album:ID → spotify:album:ID (vacío si no es de Spotify)
spotify_uri() {
    if [[ "$1" =~ ^spotify:(album|playlist|track|artist):[A-Za-z0-9]+$ ]]; then echo "$1"
    elif [[ "$1" =~ open\.spotify\.com/(intl-[a-z]+/)?(album|playlist|track|artist)/([A-Za-z0-9]+) ]]; then
        echo "spotify:${BASH_REMATCH[2]}:${BASH_REMATCH[3]}"
    fi
}
# Spotify pone URI: si no está abierto lo abre y espera a que salga en MPRIS (hasta 20 s), en segundo plano
spotify_play() {
    (
        if ! playerctl -l 2>/dev/null | grep -qx spotify; then
            setsid -f spotify --uri="$1" >/dev/null 2>&1
            for _ in $(seq 40); do playerctl -l 2>/dev/null | grep -qx spotify && break; sleep 0.5; done
            sleep 1.5   # recién abierto aún no atiende OpenUri
        fi
        playerctl -p spotify open "$1" 2>/dev/null
        sleep 1; [[ "$(playerctl -p spotify status 2>/dev/null)" == Playing ]] || playerctl -p spotify play 2>/dev/null
    ) >/dev/null 2>&1 &
    disown
}

on() {
    [[ -f "$STATE" ]] && return
    local focus_was=false night_was=false stream=false url sp
    [[ -f "${XDG_RUNTIME_DIR:-/tmp}/focus-mode" ]] && focus_was=true
    [[ "$("$DIR/nightlight.sh" status)" == on ]] && night_was=true
    if ! music_playing; then
        url=$(jq -r '.lofi.stream // empty' "$HOME/.config/hypr/settings.json" 2>/dev/null)
        sp=$(spotify_uri "$url")
        if [[ -n "$sp" ]]; then
            spotify_play "$sp"; stream='"spotify"'
        else
            systemctl --user stop "$UNIT" 2>/dev/null
            systemd-run --user --unit="$UNIT" --collect -q \
                mpv --no-video --no-terminal --volume=70 --cache=yes --input-ipc-server="$SOCK" "${url:-$DEFAULT_STREAM}" \
                && stream=true
        fi
    fi
    jq -cn --argjson t "$(date +%s)" --argjson f "$focus_was" --argjson n "$night_was" --argjson s "$stream" \
        '{since: $t, focus_was: $f, night_was: $n, stream: $s}' > "$STATE"
    $focus_was || "$DIR/focus-mode.sh" on manual >/dev/null 2>&1
    $night_was || "$DIR/nightlight.sh" toggle >/dev/null 2>&1
    bar
}

off() {
    [[ -f "$STATE" ]] || return
    local focus_was night_was stream
    focus_was=$(jq -r .focus_was "$STATE"); night_was=$(jq -r .night_was "$STATE"); stream=$(jq -r .stream "$STATE")
    rm -f "$STATE"
    [[ "$stream" == true ]] && systemctl --user stop "$UNIT" 2>/dev/null
    [[ "$stream" == spotify ]] && playerctl -p spotify pause 2>/dev/null
    rm -f "$SOCK"
    [[ "$focus_was" == true ]] || "$DIR/focus-mode.sh" off >/dev/null 2>&1
    [[ "$night_was" == true ]] || { [[ "$("$DIR/nightlight.sh" status)" == on ]] && "$DIR/nightlight.sh" toggle >/dev/null 2>&1; }
    bar
}

# Lo que suena en la radio (metadatos ICY de mpv), para el widget del escritorio
title() {
    [[ -S "$SOCK" ]] || return 0
    # la canción (icy-title); al conectar todavía no está y mpv daría el nombre de la emisora
    printf '%s\n' '{"command":["get_property","metadata/by-key/icy-title"]}' \
        | timeout 1 socat - "UNIX-CONNECT:$SOCK" 2>/dev/null | jq -r '.data // empty' 2>/dev/null | head -n1
}

case "${1:-toggle}" in
  toggle) if [[ -f "$STATE" ]]; then off; else on; fi ;;
  on)     on ;;
  off)    off ;;
  status) jq -c . "$STATE" 2>/dev/null || echo null ;;
  title)  title ;;
  *) echo "uso: $0 [toggle | on | off | status | title]" >&2; exit 1 ;;
esac
