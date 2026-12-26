#!/usr/bin/env bash
# ci-boot.sh — does HALO actually start? For the CI (and tools/vm-test.sh), on a machine without a screen (2026-11-30).
# Run it as the user HALO was installed for (install.sh), with no session of its own:
#   1. Hyprland --verify-config on ~/.config/hypr/hyprland.lua (the whole Lua config parses and runs)
#   2. a headless Wayland compositor (sway, pixman renderer: no GPU needed) stands in for Hyprland as the
#      display, and the shell starts on it: quickshell -c halo, software rendering
#   3. every part on demand is loaded too (halo load …), then `halo status`: no part may be "failed"
#   4. every panel, opened over IPC the way the keybinds do (2026-12-02): launcher, hub (each tab), settings (each
#      section), keys, themes, power, privacy, the visualizer plugin's music panel, overview, setups, the notification centre and a popup, the
#      shelf, welcome, the island's flashes. A screenshot each (grim): it must differ from the desktop before it
#      (the panel drew something) and, once closed, the screen must be back (it really closed). The shots stay in
#      $CI_BOOT_SHOTS (default /tmp/halo-ci-shots; the CI uploads them).
#   5. the shell's log: no QML error (TypeError, ReferenceError, unknown type or property, binding loop…).
#      What only works under Hyprland or with real hardware (Hyprland IPC, PipeWire, NetworkManager, UPower,
#      BlueZ, logind) is expected to complain here and is ignored.
# Exit 0 = all good; the log stays in $CI_BOOT_LOG (default /tmp/halo-ci-boot.log).
set -uo pipefail
LOG="${CI_BOOT_LOG:-/tmp/halo-ci-boot.log}"
SHOTS="${CI_BOOT_SHOTS:-/tmp/halo-ci-shots}"
: > "$LOG"   # a log left by an earlier run must not pass for this one
fail=0
bad() { echo "✗ $*"; fail=1; }
good() { echo "✓ $*"; }
for c in Hyprland quickshell sway; do command -v "$c" >/dev/null || { echo "ci-boot: $c is not installed" >&2; exit 2; }; done
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp/halo-ci-run-$UID}"
mkdir -p "$XDG_RUNTIME_DIR" && chmod 700 "$XDG_RUNTIME_DIR"
export LANG="${LANG:-C.UTF-8}"
[[ $LANG == C || $LANG == POSIX ]] && export LANG=C.UTF-8

# ---- 1. the Hyprland config ----
out="$(Hyprland --verify-config -c "$HOME/.config/hypr/hyprland.lua" 2>&1)"
if grep -q '^config ok' <<<"$out"; then good "Hyprland config"; else bad "Hyprland config:"; sed -n '/Config parsing result/,$p' <<<"$out" | tail -n +2 | sed 's/^/    /'; fi

# ---- 2. a display, and the shell on it ----
run() {
  local sway_cfg="$XDG_RUNTIME_DIR/sway.conf"
  printf 'output HEADLESS-1 resolution 1920x1080\n' > "$sway_cfg"
  WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 sway -c "$sway_cfg" >"$XDG_RUNTIME_DIR/sway.log" 2>&1 &
  local sway=$!
  for _ in $(seq 1 50); do [[ -S $XDG_RUNTIME_DIR/wayland-1 ]] && break; sleep 0.2; done
  [[ -S $XDG_RUNTIME_DIR/wayland-1 ]] || { bad "no headless display (sway):"; tail -5 "$XDG_RUNTIME_DIR/sway.log"; return; }
  export WAYLAND_DISPLAY=wayland-1 QT_QPA_PLATFORM=wayland QT_QUICK_BACKEND=software
  export HALO_FORCE_DESKTOP=1   # no Hyprland workspace to be empty here: show the desktop as on an empty one
  unset HYPRLAND_INSTANCE_SIGNATURE DISPLAY
  python3 "$HOME/.config/quickshell/halo/tools/plugins.py" migrate >/dev/null 2>&1   # the default plugins, as a first start
  quickshell -c halo >"$LOG" 2>&1 &
  local qs=$!
  local status=""
  for _ in $(seq 1 60); do
    status="$(quickshell ipc -c halo call halo status 2>/dev/null)" && [[ $status == \{* ]] && break
    sleep 0.5
  done
  if [[ $status != \{* ]]; then bad "the shell never answered over IPC"; tail -20 "$LOG"; kill $qs $sway 2>/dev/null; return; fi
  for p in $(jq -r 'to_entries[] | select(.value == "idle") | .key' <<<"$status"); do
    quickshell ipc -c halo call halo load "$p" >/dev/null 2>&1
  done
  sleep 6   # backends answer, timers fire once
  status="$(quickshell ipc -c halo call halo status 2>/dev/null)"
  local failed; failed="$(jq -r 'to_entries[] | select(.value == "failed") | .key' <<<"$status" | paste -sd' ')"
  local n; n="$(jq 'to_entries | map(select(.value == "ok")) | length' <<<"$status")"
  if [[ -n $failed ]]; then bad "parts failed: $failed"; else good "shell: $n parts loaded, none failed"; fi
  panels
  status="$(quickshell ipc -c halo call halo status 2>/dev/null)"
  failed="$(jq -r 'to_entries[] | select(.value == "failed") | .key' <<<"$status" 2>/dev/null | paste -sd' ')"
  if [[ $status != \{* ]]; then bad "the shell stopped answering after the panels"
  elif [[ -n $failed ]]; then bad "parts failed after the panels: $failed"; fi
  kill $qs 2>/dev/null; wait $qs 2>/dev/null
  kill $sway 2>/dev/null; wait $sway 2>/dev/null
}
# ---- 4. the panels ----
diffpx() { magick compare -metric AE -fuzz 4% "$1" "$2" null: 2>&1 | grep -oE '^[0-9.e+]+' | head -1 | awk '{printf "%d", $1}'; }
ipcq() { quickshell ipc -c halo call "$@" >/dev/null 2>&1; }
panels() {
  if ! command -v grim >/dev/null || ! command -v magick >/dev/null; then bad "panels: grim or magick missing"; return; fi
  rm -rf "$SHOTS"; mkdir -p "$SHOTS"
  ipcq onboard close; ipcq welcome close; sleep 1.5   # a fresh user gets the first-run screens: out of the way
  grim "$SHOTS/desktop.png" 2>/dev/null   # the desktop as it is (the gallery's first picture)
  # NAME | how it opens | how it closes | the least it must change on screen (pixels)
  # (measured 2026-12-02 on the VM: full panels change 100k+ px; the centre ~12k, a popup ~4.6k, an island flash
  # ~800–1.5k; dark on dark, so a fuzz-4 % compare counts few. Half of what was measured, so a missing panel fails.)
  local big=20000 card=6000 small=400
  local list=(
    "launcher|launcher open apps|launcher close|$big"
    "launcher-clip|launcher open clip|launcher close|$big"
    "keys|keys toggle x|keys close|$big"
    "themes|themes toggle x|themes close|$big"
    "power|power toggle x|power close|$big"
    "privacy|privacy toggle x|privacy close|$big"
    "music|plugin toggle visualizer x|plugin close visualizer|$big"
    "overview|overview toggle x|overview close|$big"
    "setups|setups toggle x|setups close|$big"
    "notif-centre|notif toggleCenter|notif closeCenter|$card"
    "shelf|shelf open|shelf close|$small"
    "welcome|welcome toggle x|welcome close|$big"
  )
  for t in today control system wifi bt sound; do list+=("hub-$t|hub goto $t|hub close|$big"); done
  for i in $(seq 1 13); do list+=("settings-$i|settings open $i|settings close|$big"); done
  for d in volume charge mode rec timer; do list+=("island-$d|island demo $d|island demo off|$small"); done
  local ok=0 n=0 e name open close min before after shut d1 d2 d3 s
  for e in "${list[@]}"; do
    IFS='|' read -r name open close min <<<"$e"; n=$((n + 1))
    before="$SHOTS/$name.0.png" after="$SHOTS/$name.png" shut="$SHOTS/$name.closed.png"
    # not across a minute (2026-12-16): the bar's clock turning between the shots looks like a panel that stayed
    s=$((10#$(date +%S))); ((s >= 46)) && sleep $((61 - s))   # 46: room for the still-screen wait below
    # a still screen first (2026-12-26: the island after the last settings section failed as "still on screen" —
    # the desktop was still coming back from that panel's veil when "before" was taken): two shots alike
    grim "$before" 2>/dev/null
    for _ in $(seq 1 8); do
      sleep 0.4; grim "$SHOTS/.still.png" 2>/dev/null
      [[ $(diffpx "$before" "$SHOTS/.still.png") -le 50 ]] && break
      mv -f "$SHOTS/.still.png" "$before"
    done
    rm -f "$SHOTS/.still.png"
    # shellcheck disable=SC2086  # the IPC call's words
    ipcq $open; sleep 1.3
    # a slow runner (2026-12-16: GitHub's failed settings-9 / -10 and once in the light pass, never on the VM)
    # can take longer to draw or to close: look again every half second, up to 6 s more, before calling it
    for _ in $(seq 0 12); do
      grim "$after" 2>/dev/null; d1="$(diffpx "$before" "$after")"
      [[ -n $d1 && $d1 -ge $min ]] && break; sleep 0.5
    done
    # shellcheck disable=SC2086
    ipcq $close; sleep 1.2
    # closed = the screen is back to the desktop, or (2026-12-16) it no longer looks like the panel: the bar's
    # clock turning a minute between the shots made a closed island flash count as "still on screen"
    for _ in $(seq 0 12); do
      grim "$shut" 2>/dev/null; d2="$(diffpx "$before" "$shut")"; d3="$(diffpx "$after" "$shut")"
      if [[ ${d2:-0} -le $(( ${d1:-0} / 2 )) ]] || [[ ${d3:-0} -ge $(( ${d1:-0} * 3 / 4 )) ]]; then d2=0; break; fi
      sleep 0.5
    done
    if [[ -z $d1 || ${d1:-0} -lt $min ]]; then bad "panel $name: nothing drew (${d1:-?} px changed, $min needed) → $after"
    elif [[ ${d2:-0} -gt $((d1 / 2)) ]]; then bad "panel $name: still on screen after '$close' (${d2} px differ) → $shut"
    else ok=$((ok + 1)); rm -f "$before" "$shut"; fi
  done
  # a notification popup (HALO is the notification server on this private bus)
  grim "$SHOTS/notify.0.png"; notify-send -a "HALO CI" "Test" "a popup from the CI" 2>/dev/null; sleep 1.5; grim "$SHOTS/notify.png"
  n=$((n + 1))
  d1="$(diffpx "$SHOTS/notify.0.png" "$SHOTS/notify.png")"
  if [[ ${d1:-0} -lt 2000 ]]; then bad "notification popup: nothing drew (${d1:-?} px)"; else ok=$((ok + 1)); rm -f "$SHOTS/notify.0.png"; fi
  ((ok == n)) && good "panels: all $n opened, drew and closed (shots in $SHOTS)"
}
if command -v dbus-run-session >/dev/null && [[ -z ${DBUS_SESSION_BUS_ADDRESS:-} ]]; then
  export -f run bad good panels diffpx ipcq; export LOG SHOTS; export fail
  # a session bus of its own (no user session in a container); the result comes back through a file
  dbus-run-session -- bash -c 'run; echo $fail > "$XDG_RUNTIME_DIR/ci-fail"'
  [[ "$(cat "$XDG_RUNTIME_DIR/ci-fail" 2>/dev/null)" == 0 ]] || fail=1
else
  run
fi

# ---- 5. the log ----
# no log = the shell never ran (no display): nothing to read, and saying "no errors" would be a false pass
if [[ ! -s $LOG ]]; then bad "no shell log ($LOG): the shell never started"; exit 1; fi
# expected without Hyprland / hardware / services: Hyprland IPC, PipeWire, NetworkManager, UPower, BlueZ, MPRIS,
# logind, the notification server name (none taken here), Qt's locale note
ignore='HYPRLAND_INSTANCE_SIGNATURE|[Hh]yprland|pipewire|PipeWire|NetworkManager|UPower|upower|[Bb]lue[Zz]|bluez|logind|org\.freedesktop|MPRIS|Mpris|dbus|DBus|locale|UTF-8|reconfigure your locale|manual|for more information|Saving logs|Launching config|Shell ID|Failed to start IPC|xdg-desktop-portal|No such file or directory.*(sys/class|proc)|Theme sound|paplay|pw-|wpctl|nmcli|brightnessctl|ddcutil|playerctl|powerprofilesctl|cava'
errs="$(grep -E 'ERROR|TypeError|ReferenceError|is not a type|is not defined|Cannot assign|Cannot read property|unavailable|Binding loop|Unable to assign|not a function|SyntaxError|failed to load' "$LOG" 2>/dev/null \
  | grep -vE "$ignore" | sed 's/\x1b\[[0-9;]*m//g' | sed -E 's#file://[^ ]*/quickshell/halo/##' | sort | uniq -c | sort -rn)"
if [[ -n $errs ]]; then bad "QML errors in the log:"; sed 's/^/    /' <<<"$errs" | head -40; else good "no QML errors in the log"; fi
exit $fail
