#!/usr/bin/env bash
# ci-boot.sh — does HALO actually start? For the CI (and tools/vm-test.sh), on a machine without a screen (2026-11-30).
# Run it as the user HALO was installed for (install.sh), with no session of its own:
#   1. Hyprland --verify-config on ~/.config/hypr/hyprland.lua (the whole Lua config parses and runs)
#   2. a headless Wayland compositor (sway, pixman renderer: no GPU needed) stands in for Hyprland as the
#      display, and the shell starts on it: quickshell -c halo, software rendering
#   3. every part on demand is loaded too (halo load …), then `halo status`: no part may be "failed"
#   4. the shell's log: no QML error (TypeError, ReferenceError, unknown type or property, binding loop…).
#      What only works under Hyprland or with real hardware (Hyprland IPC, PipeWire, NetworkManager, UPower,
#      BlueZ, logind) is expected to complain here and is ignored.
# Exit 0 = all good; the log stays in $CI_BOOT_LOG (default /tmp/halo-ci-boot.log).
set -uo pipefail
LOG="${CI_BOOT_LOG:-/tmp/halo-ci-boot.log}"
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
  unset HYPRLAND_INSTANCE_SIGNATURE DISPLAY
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
  kill $qs 2>/dev/null; wait $qs 2>/dev/null
  kill $sway 2>/dev/null; wait $sway 2>/dev/null
}
if command -v dbus-run-session >/dev/null && [[ -z ${DBUS_SESSION_BUS_ADDRESS:-} ]]; then
  export -f run bad good; export LOG; export fail
  # a session bus of its own (no user session in a container); the result comes back through a file
  dbus-run-session -- bash -c 'run; echo $fail > "$XDG_RUNTIME_DIR/ci-fail"'
  [[ "$(cat "$XDG_RUNTIME_DIR/ci-fail" 2>/dev/null)" == 0 ]] || fail=1
else
  run
fi

# ---- 3. the log ----
# no log = the shell never ran (no display): nothing to read, and saying "no errors" would be a false pass
if [[ ! -s $LOG ]]; then bad "no shell log ($LOG): the shell never started"; exit 1; fi
# expected without Hyprland / hardware / services: Hyprland IPC, PipeWire, NetworkManager, UPower, BlueZ, MPRIS,
# logind, the notification server name (none taken here), Qt's locale note
ignore='HYPRLAND_INSTANCE_SIGNATURE|[Hh]yprland|pipewire|PipeWire|NetworkManager|UPower|upower|[Bb]lue[Zz]|bluez|logind|org\.freedesktop|MPRIS|Mpris|dbus|DBus|locale|UTF-8|reconfigure your locale|manual|for more information|Saving logs|Launching config|Shell ID|Failed to start IPC|xdg-desktop-portal|No such file or directory.*(sys/class|proc)|Theme sound|paplay|pw-|wpctl|nmcli|brightnessctl|ddcutil|playerctl|powerprofilesctl|cava'
errs="$(grep -E 'ERROR|TypeError|ReferenceError|is not a type|is not defined|Cannot assign|Cannot read property|unavailable|Binding loop|Unable to assign|not a function|SyntaxError|failed to load' "$LOG" 2>/dev/null \
  | grep -vE "$ignore" | sed 's/\x1b\[[0-9;]*m//g' | sed -E 's#file://[^ ]*/quickshell/halo/##' | sort | uniq -c | sort -rn)"
if [[ -n $errs ]]; then bad "QML errors in the log:"; sed 's/^/    /' <<<"$errs" | head -40; else good "no QML errors in the log"; fi
exit $fail
