#!/usr/bin/env bash
# Lofi mode (Super+Shift+D, the bar's "LOFI"): everything at once to focus comfortably.
#   - focus mode (unfocused windows dimmed + do-not-disturb), if it wasn't on already
#   - warm light (night light), if it wasn't on already
#   - music: if something (other than the browser) is already playing it stays; if not, a lofi radio with mpv
#     (settings.json → lofi.stream; laut.fm/lofi by default). Stopped on leaving.
#     2026-11-26: lofi.stream can also be a Spotify link (album, playlist, track or spotify:…):
#     it's asked of the Spotify app over MPRIS (playerctl open), opening it if needed; on leaving, pause.
#   - pixel rain on the desktop (~/.config/quickshell/desktop)
# On leaving, focus and night light go back to how they were.
#   lofi-mode.sh [toggle | on | off | status | title]
# State: $XDG_RUNTIME_DIR/lofi-mode (JSON {since, focus_was, night_was, stream}); doesn't survive a reboot.
set -uo pipefail
STATE="${XDG_RUNTIME_DIR:-/tmp}/lofi-mode"
SOCK="${XDG_RUNTIME_DIR:-/tmp}/hypr-lofi.sock"
DIR="$(dirname "$(readlink -f "$0")")"
UNIT=hypr-lofi
DEFAULT_STREAM="https://stream.laut.fm/lofi"

notify() { notify-send -a "Lofi" -h boolean:suppress-sound:true -h string:x-canonical-private-synchronous:lofi-mode "$@" || true; }
bar()    { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 || true; }

# Is something other than the browser already playing?
music_playing() {
    local p
    while read -r p; do
        [[ -z "$p" || "$p" =~ firefox|zen|chrom|brave|vivaldi|opera|plasma-browser|edge ]] && continue
        [[ "$(playerctl -p "$p" status 2>/dev/null)" == Playing ]] && return 0
    done < <(playerctl -l 2>/dev/null)
    return 1
}

# open.spotify.com/album/ID?si=… or spotify:album:ID → spotify:album:ID (empty if it isn't Spotify)
spotify_uri() {
    if [[ "$1" =~ ^spotify:(album|playlist|track|artist):[A-Za-z0-9]+$ ]]; then echo "$1"
    elif [[ "$1" =~ open\.spotify\.com/(intl-[a-z]+/)?(album|playlist|track|artist)/([A-Za-z0-9]+) ]]; then
        echo "spotify:${BASH_REMATCH[2]}:${BASH_REMATCH[3]}"
    fi
}
# Spotify plays a URI: if it isn't open it opens it and waits for it to show in MPRIS (up to 20 s), in the background
spotify_play() {
    (
        if ! playerctl -l 2>/dev/null | grep -qx spotify; then
            setsid -f spotify --uri="$1" >/dev/null 2>&1
            for _ in $(seq 40); do playerctl -l 2>/dev/null | grep -qx spotify && break; sleep 0.5; done
            sleep 1.5   # freshly opened it doesn't take OpenUri yet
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

# What's playing on the radio (mpv's ICY metadata), for the desktop widget
title() {
    [[ -S "$SOCK" ]] || return 0
    # the song (icy-title); right after connecting it isn't there yet and mpv would give the station's name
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
