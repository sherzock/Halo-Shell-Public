#!/usr/bin/env bash
# readme-shots.sh [dark] [light] (2026-11-25): every screen of HALO for the README, in each mode given
# (default: both), into docs/readme/<mode>-<scene>.jpg (1920 px wide). Sample data (readme-lib.sh), an
# workspace of its own (your windows are moved out of sight), no pointer; everything is put back at the end. ~2 min per mode — don't touch anything.
# Play a song with synced lyrics first (desktop lyrics, the island, cava, the music screen).
# The video: tools/readme-video.sh.
# shellcheck disable=SC2034  # read by readme-lib.sh
READ_ME_MAX=720   # both modes take ~5 min; past 12 the watchdog ends the run and puts everything back
source "$(dirname "$(readlink -f "$0")")/readme-lib.sh"
OUT="$HALO/docs/readme"
mkdir -p "$OUT"
modes=("$@"); (( ${#modes[@]} )) || modes=(dark light)
TMP=$(mktemp -d); trap 'rm -rf "$TMP"; restore' EXIT

shot() {   # shot NAME [DELAY]
    guard
    sleep "${2:-1.3}"
    grim "$TMP/s.png" && magick "$TMP/s.png" -resize 1920x -quality 86 "$OUT/$mode-$1.jpg" && echo "  $mode-$1.jpg"
}

setup
trap 'rm -rf "$TMP"; restore' EXIT

for mode in "${modes[@]}"; do
    echo "== $mode"
    set_mode "$mode"
    HALO_MODE="$mode" "$HS/startpage.py" >/dev/null 2>&1

    # the desktop: horizon, clock, lyrics (empty workspace)
    close_all; shot desktop 2.5
    ipc island demo volume; shot island-volume 0.8; ipc island demo off

    # welcome (boot → welcome: the bloom, the eclipse clock, greeting)
    ipc welcome toggle ""; shot welcome 3.2; close_all

    # launcher: empty, then a query
    ipc launcher open apps; shot launcher 1.4
    type_query "term"; shot launcher-search 0.8; close_all

    # hub tabs
    # (no Wi-Fi tab: the neighbours' networks say where you live; System waits for its graphs to fill)
    for t in today control sound; do ipc hub goto "$t"; shot "hub-$t" 1.8; done
    ipc hub goto system; shot hub-system 6; close_all

    # music + lyrics
    ipc plugin toggle visualizer ""; shot music 2.2; close_all

    # notifications: popups, then the centre (samples)
    ipc notif demoPop 2; sleep 0.3; ipc notif demoPop 0; shot notifications 1.2
    ipc notif toggleCenter; shot notification-centre 1.4; close_all 2

    # the full screens
    ipc keys toggle ""; shot keys 2.2; close_all
    ipc themes toggle ""; shot themes 2.4; close_all
    ipc settings toggle ""; shot settings 2.4; close_all
    ipc privacy toggle ""; shot privacy 2.6; close_all
    ipc power toggle ""; shot power 1.4; close_all

    # terminals: fastfetch, neovim, btop — then the window tools over them
    terminals; shot terminals 1.5
    ipc overview toggle ""; shot overview 2.6; close_all
    "$T/switcher.sh" next >/dev/null 2>&1; shot switcher 1.4; ipc switcher close; sleep 0.6
    capture_frame; shot capture 1.8; capture_close
    close_demo_windows

    # Zen's start page
    zen_startpage; shot zen-startpage 3.5; zen_close

    # repo viewer
    repo_viewer; shot repo 3; repo_close

    # lock and screensaver (previews: no session lock, no PAM)
    lock_preview 6; shot lock 3.2; sleep 3.2
    saver_preview; shot screensaver 2.8; saver_stop; sleep 0.6

    # boot: GRUB (and Plymouth, dark only) from make-boot.py's previews; SDDM in its test mode (nothing logs in)
    B="$HOME/.cache/halo/boot"
    python3 "$HALO/boot/make-boot.py" grub --preview >/dev/null 2>&1 \
        && magick "$B/grub/preview.png" -resize 1920x -quality 86 "$OUT/$mode-grub.jpg" && echo "  $mode-grub.jpg"
    if [[ $mode == dark ]]; then
        python3 "$HALO/boot/make-boot.py" plymouth --preview >/dev/null 2>&1 \
            && magick "$B/plymouth/preview.png" -resize 1920x -quality 86 "$OUT/plymouth.jpg" && echo "  plymouth.jpg"
    fi
    setsid -f "$HALO/boot/preview-sddm.sh" >/dev/null 2>&1; shot sddm 4; pkill -f "^sddm-greeter-qt6"; sleep 0.6
done
echo "done: $OUT"
