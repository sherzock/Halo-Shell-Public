#!/usr/bin/env bash
# readme-video.sh (2026-11-25): the README's demo video — a scripted tour of HALO, like the old rice's
# rice-video.sh: welcome → desktop + lyrics + island → launcher → hub → music → notifications →
# windows (terminals, overview, Alt+Tab) → full screens → the switch to light → light desktop, hub,
# launcher, Zen's start page → lock and "welcome back." Sample data and an empty workspace (readme-lib.sh);
# everything is put back at the end. ~2 min — play a song with synced lyrics first and don't touch anything.
# What readme-lib.sh does for the captures holds here too (2026-11-25): a sample identity (user "halo", no
# city / VPN server), your windows hidden in special:readme, Zen in a throwaway profile, btop without
# processes, no Wi-Fi tab. Pause other players (a YouTube tab): the lock's "Playing" shows the active one.
# Out: ~/Videos/HALO/DATE/demo.mp4 (full, with sound) and, for the README, docs/readme/demo.mp4 (1280 px)
# and docs/readme/demo.webp (the first 40 s, 800 px, animated).
# shellcheck disable=SC2034  # read by readme-lib.sh
READ_ME_MAX=300   # the tour takes ~2.5 min; past 5 the watchdog ends it and puts everything back
source "$(dirname "$(readlink -f "$0")")/readme-lib.sh"
VID="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/HALO/$(date +%F)"
OUT="$HALO/docs/readme"
mkdir -p "$VID" "$OUT"

setup
set_mode dark
HALO_MODE=dark "$HS/startpage.py" >/dev/null 2>&1
sleep 1

echo "recording → $VID/demo.mp4"
gpu-screen-recorder -w screen -f 60 -a default_output -cursor no -fallback-cpu-encoding yes -o "$VID/demo.mp4" >/dev/null 2>&1 &
rec=$!
stop_rec() { [[ -n ${rec:-} ]] && kill -INT "$rec" 2>/dev/null && wait "$rec" 2>/dev/null; rec=""; }
trap 'stop_rec; restore' EXIT
sleep 1.5

# 1. welcome
ipc welcome toggle ""; sleep 6.5; close_all 1

# 2. the desktop: clock, lyrics, cava, the island
sleep 3
ipc island demo volume; sleep 2.2
ipc island demo mode; sleep 2.6
ipc island demo off; sleep 1

# 3. launcher
ipc launcher open apps; sleep 1.2
type_query "spoti"; sleep 1.4
type_query "2*(21+7)"; sleep 1.6
close_all 0.8

# 4. hub
for t in today control system sound; do ipc hub goto "$t"; [[ $t == system ]] && sleep 3; sleep 2.4; done   # System: its graphs fill
close_all 0.8

# 5. music + lyrics
ipc plugin toggle visualizer ""; sleep 4.5; close_all 0.8

# 6. notifications
for i in 2 4 0; do ipc notif demoPop "$i"; sleep 0.9; done
sleep 2
ipc notif toggleCenter; sleep 2.6; close_all 1.5

# 7. windows: open three terminals, overview, Alt+Tab, close them
terminals; sleep 1
ipc overview toggle ""; sleep 3; close_all 0.6
"$T/switcher.sh" next >/dev/null 2>&1; sleep 1.2
"$T/switcher.sh" next >/dev/null 2>&1; sleep 1.5
ipc switcher close; sleep 0.8
close_demo_windows; sleep 1

# 8. the full screens
ipc keys toggle ""; sleep 2.6; close_all 0.6
ipc privacy toggle ""; sleep 2.4; close_all 0.6
ipc themes toggle ""; sleep 2.8; close_all 0.6

# 9. to light, live
set_mode light
HALO_MODE=light "$HS/startpage.py" >/dev/null 2>&1
sleep 1.5
ipc hub goto today; sleep 2.4; close_all 0.6
ipc launcher open apps; sleep 1; type_query "term"; sleep 1.4; close_all 0.6
ipc plugin toggle visualizer ""; sleep 3; close_all 0.6
zen_startpage; sleep 4; zen_close

# 10. lock → "welcome back."
lock_preview 12 3.5; sleep 10
sleep 1

stop_rec
restore   # your windows and theme back now, not after the encoding
echo "encoding…"
# sizes (2026-11-25): the film grain barely compresses — a 1600 px CRF 24 mp4 was 100 MB and the GIF 67 MB
# (34 MB even at 640 px / 10 fps). 1280 px 30 fps CRF 30 ≈ 7 MB; the README's inline preview is an animated
# WebP (GitHub shows it like a GIF) ≈ 9 MB for 40 s.
ffmpeg -loglevel error -y -i "$VID/demo.mp4" -vf "fps=30,scale=1280:-2:flags=lanczos" -c:v libx264 -preset slow -crf 30 \
    -pix_fmt yuv420p -c:a aac -b:a 96k -movflags +faststart "$OUT/demo.mp4" && echo "  $OUT/demo.mp4"
ffmpeg -loglevel error -y -i "$VID/demo.mp4" -t 40 -vf "fps=12,scale=800:-1:flags=lanczos" -c:v libwebp -quality 55 \
    -loop 0 -an "$OUT/demo.webp" && echo "  $OUT/demo.webp"
ls -la "$OUT"/demo.* 2>/dev/null
