#!/usr/bin/env bash
# test-screens.sh — `halo test screens` (2026-12-26): does every menu fit every screen shape?
# HALO (a copy of this folder) on a headless display (sway, software rendering: no GPU, works in the CI), with a HOME, a runtime dir and a
# D-Bus of its own — nothing of the real session is read or touched. For each screen shape it opens every menu over
# IPC (the way the keybinds do), takes a screenshot and asks the shell what draws past the screen's edges
# (`halo fit`: common/FitProbe.qml + Logic.overflow). Born from the 21:9 LG, where menus slid off to the left.
#   test-screens.sh [--shapes "WxH …"] [--views "NAME …"] [--out DIR] [--quick]
#   --shapes  logical sizes (default: laptop 16:10, 21:9 ultrawide, 32:9, 16:9, 5:4, portrait, small 16:9)
#   --views   only these (names from the list below, e.g. "launcher settings-3 hub-today")
#   --quick   two Settings sections instead of all, one hub tab
#   --out     where the shots go (default /tmp/halo-screens): OUT/SHAPE/VIEW.png, a contact sheet per shape
#             (OUT/SHAPE.jpg) and OUT/report.txt
# Exit 0 = every view opened and nothing draws past an edge on any shape; 1 = not so (report.txt says what, where,
# how far: ✗ past an edge, ? never opened; QML errors in the shell's log); 2 = the test itself could not run.
set -uo pipefail
HALO="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"
OUT=/tmp/halo-screens
SHAPES="2048x1280 3072x1296 3840x1080 1920x1080 1280x1024 1080x1920 1366x768"
VIEWS="" QUICK=0
while (($#)); do
  case $1 in
    --shapes) SHAPES=$2; shift ;;
    --views) VIEWS=$2; shift ;;
    --out) OUT=$2; shift ;;
    --quick) QUICK=1 ;;
    -h|--help) sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "test-screens: unknown option $1" >&2; exit 2 ;;
  esac; shift
done
for c in quickshell grim magick jq dbus-run-session; do
  command -v "$c" >/dev/null || { echo "test-screens: $c is not installed" >&2; exit 2; }
done
# the display: sway headless where it's installed (the CI), else a Hyprland nested in this Wayland session with a
# headless output of its own (its window output turned off) — both in the private runtime dir, so neither can reach
# the real compositor or the real HALO
if command -v sway >/dev/null && command -v swaymsg >/dev/null && [[ ${HALO_SCREENS_DISPLAY:-} != hyprland ]]; then DISP=sway
elif command -v Hyprland >/dev/null && command -v hyprctl >/dev/null && [[ -n ${WAYLAND_DISPLAY:-} ]]; then DISP=hyprland
else echo "test-screens: needs sway (headless) or a Wayland session with Hyprland" >&2; exit 2; fi
PARENT_WL="${WAYLAND_DISPLAY:-}"; [[ $PARENT_WL == /* ]] || PARENT_WL="${XDG_RUNTIME_DIR:-/run/user/$UID}/$PARENT_WL"

TMP="$(mktemp -d /tmp/hs.XXXXXX)"   # short: a Unix socket path (run/hypr/SIG/.socket.sock) must stay under 108 bytes
# at the end, everything started inside the test's session goes (2026-12-26: the backends' `nmcli monitor`, the
# portals the private bus woke up outlived it and held the terminal's pipe open): found by its runtime dir
sweep() {
  local p
  for p in $(pgrep -u "$UID"); do
    [[ $p == "$$" ]] && continue
    grep -qx "XDG_RUNTIME_DIR=$TMP/r" < <(tr '\0' '\n' 2>/dev/null < "/proc/$p/environ") && kill "$p" 2>/dev/null
  done
}
trap 'sweep; sleep 0.5; rm -rf "$TMP"' EXIT
rm -rf "$OUT"; mkdir -p "$OUT"

# ---- a home of its own: HALO's code linked (the code under test), the rest copied or blank ----
H="$TMP/home"
mkdir -p "$H/.config/quickshell" "$H/.local/share/fonts" "$H/.local/state/halo" "$H/.cache" "$TMP/r"
chmod 700 "$TMP/r"
# a copy, not a link (docs/ left out): the plugins load by their real path and the parts by the shell's folder —
# through a link those are two module URLs, two copies of every singleton, and a plugin's window goes unseen
mkdir -p "$H/.config/quickshell/halo"
(cd "$HALO" && tar --exclude=./docs --exclude='./__pycache__' --exclude='*/__pycache__' -cf - .) | tar -xf - -C "$H/.config/quickshell/halo"
# hypr scripts and settings the views read (copied: Settings must not write into the real one); the sounds stay out
if [[ -d $HOME/.config/hypr ]]; then
  mkdir -p "$H/.config/hypr"
  (cd "$HOME/.config/hypr" && find . -maxdepth 1 -mindepth 1 ! -name sounds ! -name '--*' -exec cp -a {} "$H/.config/hypr/" \;)
fi
echo '{}' > "$H/.config/hypr/settings.json" 2>/dev/null || { mkdir -p "$H/.config/hypr"; echo '{}' > "$H/.config/hypr/settings.json"; }
cp "$HALO"/common/fonts/*.ttf "$H/.local/share/fonts/" 2>/dev/null
touch "$H/.local/state/halo/onboarded"

export HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_CACHE_HOME="$H/.cache" XDG_DATA_HOME="$H/.local/share" \
       XDG_STATE_HOME="$H/.local/state" XDG_RUNTIME_DIR="$TMP/r" LANG="${LANG:-C.UTF-8}"
[[ $LANG == C || $LANG == POSIX ]] && export LANG=C.UTF-8
unset HYPRLAND_INSTANCE_SIGNATURE DISPLAY WAYLAND_DISPLAY SWAYSOCK DBUS_SESSION_BUS_ADDRESS
export PIPEWIRE_RUNTIME_DIR="$TMP/r/nopw" PULSE_RUNTIME_PATH="$TMP/r/nopulse"   # no sound from the tests
# notify-send from a backend reaches HALO on this private bus, never the real notification daemon
python3 "$H/.config/quickshell/halo/tools/plugins.py" migrate >/dev/null 2>&1

# ---- the display ----
start_display() {
  if [[ $DISP == sway ]]; then
    printf 'output HEADLESS-1 resolution 1920x1080\n' > "$XDG_RUNTIME_DIR/sway.conf"
    WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 sway -c "$XDG_RUNTIME_DIR/sway.conf" >"$TMP/display.log" 2>&1 &
  else
    # a bare config: no HALO autostart, no animations (a shot must not catch a window mid-move)
    printf 'hl.config({ misc = { disable_hyprland_logo = true, disable_splash_rendering = true, disable_watchdog_warning = true }, animations = { enabled = false } })\n' > "$TMP/hypr.lua"
    WAYLAND_DISPLAY="$PARENT_WL" Hyprland -c "$TMP/hypr.lua" >"$TMP/display.log" 2>&1 &
  fi
  DPID=$!
  for _ in $(seq 1 60); do [[ -S $XDG_RUNTIME_DIR/wayland-1 ]] && break; sleep 0.2; done
  [[ -S $XDG_RUNTIME_DIR/wayland-1 ]] || { echo "✗ no display ($DISP)"; tail -5 "$TMP/display.log"; return 1; }
  export WAYLAND_DISPLAY=wayland-1 QT_QPA_PLATFORM=wayland HALO_FORCE_DESKTOP=1
  if [[ $DISP == sway ]]; then
    export QT_QUICK_BACKEND=software OUTPUT=HEADLESS-1
    SWAYSOCK="$(ls "$XDG_RUNTIME_DIR"/sway-ipc.*.sock 2>/dev/null | head -1)"; export SWAYSOCK
  else
    for _ in $(seq 1 25); do HYPRLAND_INSTANCE_SIGNATURE="$(ls "$XDG_RUNTIME_DIR/hypr" 2>/dev/null | head -1)"; [[ -n $HYPRLAND_INSTANCE_SIGNATURE ]] && break; sleep 0.2; done
    export HYPRLAND_INSTANCE_SIGNATURE
    hyprctl output create headless >/dev/null
    sleep 0.5
    OUTPUT="$(hyprctl monitors all -j | jq -r '.[].name | select(startswith("HEADLESS"))' | head -1)"; export OUTPUT
    [[ -n $OUTPUT ]] || { echo "✗ the nested Hyprland made no headless output"; return 1; }
    set_shape 1920x1080
    hyprctl eval "hl.monitor({ output = 'WAYLAND-1', disabled = true })" >/dev/null
    sleep 0.5; hyprctl dispatch "hl.dsp.focus({ monitor = '$OUTPUT' })" >/dev/null 2>&1; true   # the only one left anyway
  fi
}
set_shape() {   # WxH, scale 1
  if [[ $DISP == sway ]]; then swaymsg output "$OUTPUT" resolution "$1" >/dev/null 2>&1
  else hyprctl eval "hl.monitor({ output = '$OUTPUT', mode = '$1', position = '0x0', scale = 1 })" >/dev/null 2>&1; fi
}
shoot() { if [[ $DISP == sway ]]; then grim "$1"; else grim -o "$OUTPUT" "$1"; fi 2>/dev/null; }

run() {
  local qs=""
  DPID=""
  trap 'kill $qs $DPID 2>/dev/null; wait $qs $DPID 2>/dev/null' RETURN   # nothing outlives the private bus
  start_display || return 2
  quickshell -c halo >"$OUT/shell.log" 2>&1 &
  qs=$!
  local status=""
  for _ in $(seq 1 60); do
    status="$(quickshell ipc -c halo call halo status 2>/dev/null)" && [[ $status == \{* ]] && break; sleep 0.5
  done
  [[ $status == \{* ]] || { echo "✗ the shell never answered over IPC"; tail -20 "$OUT/shell.log"; return 2; }
  ipc() { quickshell ipc -c halo call "$@" 2>/dev/null; }
  ipc onboard close >/dev/null; ipc welcome close >/dev/null; sleep 1

  # NAME | how it opens | how it closes (the keybinds' IPC) | the window (FitProbe name) that must be up
  local list=(
    "desktop|-|-|desktop"
    "launcher|launcher open apps|launcher close|launcher"
    "launcher-clip|launcher open clip|launcher close|launcher"
    "keys|keys toggle x|keys close|keys"
    "themes|themes toggle x|themes close|themes"
    "power|power toggle x|power close|power"
    "privacy|privacy toggle x|privacy close|privacy"
    "music|plugin toggle visualizer x|plugin close visualizer|music"
    "overview|overview toggle x|overview close|overview"
    "setups|setups toggle x|setups close|overview"
    "notif-centre|notif toggleCenter|notif closeCenter|notif-centre"
    "welcome|welcome toggle x|welcome close|welcome"
  )
  local tabs="today control system wifi bt sound" secs; secs="$(seq 1 13)"
  ((QUICK)) && { tabs="today"; secs="1 3"; }
  for t in $tabs; do list+=("hub-$t|hub goto $t|hub close|hub"); done
  for i in $secs; do list+=("settings-$i|settings open $i|settings close|settings"); done

  local bad=0 shape e name open close want fit lines
  : > "$OUT/report.txt"
  for shape in $SHAPES; do
    set_shape "$shape" || { echo "✗ the display would not take $shape"; bad=1; continue; }
    sleep 2.5   # every window follows the new size (the views re-fit their u)
    mkdir -p "$OUT/$shape"
    printf '%s ' "$shape"
    for e in "${list[@]}"; do
      IFS='|' read -r name open close want <<<"$e"
      [[ -n $VIEWS && " $VIEWS " != *" $name "* ]] && continue
      # shellcheck disable=SC2086  # the IPC call's words
      [[ $open != - ]] && ipc $open >/dev/null
      # up = its window is on screen (a view that never opened would "fit" every time); a first open builds the
      # part, so up to 8 s, then a moment for its entrance to settle
      fit=""
      for _ in $(seq 1 32); do
        fit="$(ipc halo fit)"
        jq -e --arg w "$want" 'any(.[]; .name == $w)' <<<"${fit:-[]}" >/dev/null 2>&1 && break
        fit=""; sleep 0.25
      done
      if [[ -z $fit ]]; then
        bad=1; printf '?'; printf '%s · %s\n  never opened (no "%s" window on screen after 8 s)\n' "$shape" "$name" "$want" >> "$OUT/report.txt"
        # shellcheck disable=SC2086
        [[ $close != - ]] && ipc $close >/dev/null; continue
      fi
      sleep 1.2
      shoot "$OUT/$shape/$name.png"
      fit="$(ipc halo fit)"
      # the desktop is always there: only its own windows count when it is the view; with a menu open, every
      # window but the desktop's (a menu covers the desktop, whose fit is checked on its own)
      lines="$(jq -r --arg v "$name" '.[] | select(($v == "desktop") == (.name == "desktop" or .name == "notes"))
               | .name as $n | .over[] | "  \($n): \(.what)  box \(.x),\(.y) \(.w)x\(.h)  past " +
               ([(if .l > 0 then "left \(.l)" else empty end), (if .t > 0 then "top \(.t)" else empty end),
                 (if .r > 0 then "right \(.r)" else empty end), (if .b > 0 then "bottom \(.b)" else empty end)] | join(", ")) + " px"' <<<"${fit:-[]}" 2>/dev/null)"
      if [[ -n $lines ]]; then
        bad=1; printf '✗'
        printf '%s · %s\n%s\n' "$shape" "$name" "$lines" >> "$OUT/report.txt"
      else printf '·'; fi
      # shellcheck disable=SC2086
      [[ $close != - ]] && { ipc $close >/dev/null; sleep 0.9; }
    done
    echo
    # a contact sheet per shape: every view, labelled, side by side
    magick montage "$OUT/$shape"/*.png -label '%t' -font "$HALO/common/fonts/JetBrainsMono[wght].ttf" -pointsize 15 -background '#111' -fill '#ddd' \
      -tile 5x -geometry 420x+6+6 "$OUT/$shape.jpg" 2>/dev/null
  done
  return $bad
}
export -f run start_display set_shape shoot; export OUT SHAPES VIEWS QUICK TMP DISP PARENT_WL HALO
# the private bus's own chatter (portals that find no display) goes to a log, not the terminal
# (what the bus starts writes to the bus's stdout: the progress goes to fd 3 instead)
dbus-run-session -- bash ${HALO_SCREENS_TRACE:+-x} -c 'run >&3 2>>"$OUT/run.log"; echo $? > "$TMP/rc"' 3>&1 >>"$OUT/run.log" 2>&1
rc="$(cat "$TMP/rc" 2>/dev/null || echo 2)"
# the shell's log (2026-12-26: a binding loop of a portrait layout reached the CI first): what a layout gets wrong
# while it re-fits — binding loops, TypeErrors, missing properties. Hardware and services aren't here: not counted
if [[ $rc != 2 ]]; then
  qerr="$(grep -E 'Binding loop|TypeError|ReferenceError|is not defined|Cannot read property|Unable to assign|not a function' "$OUT/shell.log" 2>/dev/null \
          | sed 's/\x1b\[[0-9;]*m//g' | sed -E 's#file://[^ ]*/quickshell/halo/##' | sort | uniq -c | sort -rn)"
  if [[ -n $qerr ]]; then
    rc=1; printf 'QML errors in the shell log\n%s\n' "$(sed 's/^/  /' <<<"$qerr")" >> "$OUT/report.txt"
  fi
fi
echo
if [[ $rc == 0 ]]; then echo "✓ every view fits every shape ($SHAPES) — shots in $OUT"
elif [[ $rc == 1 ]]; then echo "✗ something draws past an edge, never opened or broke in the log — $OUT/report.txt:"; head -60 "$OUT/report.txt"
else echo "✗ the test could not run (see above, $OUT/shell.log)"; fi
exit "$rc"
