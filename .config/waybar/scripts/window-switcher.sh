#!/usr/bin/env bash
# Window switcher (Alt+Tab) with thumbnails: ~/.config/quickshell/window-switcher.
#   window-switcher.sh          → opens the switcher, or advances if it's already open (Alt+Tab)
#   window-switcher.sh prev     → goes back (Alt+Shift+Tab)
#   window-switcher.sh confirm  → jumps to the chosen window (on releasing Alt)
set -uo pipefail
ipc() { quickshell -c window-switcher ipc call switcher "$1" >/dev/null 2>&1; }

# HALO (2026-11-25, cut-over): the switcher part of halo.service (its own script, its own window list)
systemctl --user is-active -q halo.service && exec "$HOME/.config/quickshell/halo/tools/switcher.sh" "$@"
# Part of the rice shell (2026-11-16): one IPC call opens it with the window list, or steps/confirms
if systemctl --user is-active -q rice.service; then
  act="${1:-next}"; wins="-"   # not "[]": the CLI reads that as an empty list
  if [[ $act != confirm ]]; then
    wins="$(hyprctl clients -j | jq -c 'map(select(.mapped and .workspace.id != -1))
      | sort_by(.focusHistoryID) | map({addr: .address, class: .class})' | base64 -w0)"
  fi   # base64: quickshell's CLI splits an argument containing "},{" (2026-11-16)
  r="$(timeout 2 quickshell ipc -c rice call switcher key "$act" "$wins" 2>/dev/null)"
  [[ $r == opened ]] && "$HOME/.config/waybar/scripts/close-menus.sh" window-switcher
  [[ $r == opened || $r == stepped || $r == closed ]] && exit 0
fi

if pgrep -f '[q]uickshell -n -c window-switcher' >/dev/null; then
  case "${1:-next}" in
    prev)    ipc prev ;;
    confirm) ipc confirm ;;
    *)       ipc next ;;
  esac
  exit 0
fi
[[ "${1:-}" == confirm ]] && exit 0   # releasing Alt with no switcher open

"$HOME/.config/waybar/scripts/close-menus.sh"   # one menu at a time

# Real windows (without the empty special ones), the most recent first
export SWITCHER_WINDOWS="$(hyprctl clients -j | jq -c '
  map(select(.mapped and .workspace.id != -1))
  | sort_by(.focusHistoryID) | map({addr: .address, class: .class})')"
exec quickshell -n -c window-switcher
