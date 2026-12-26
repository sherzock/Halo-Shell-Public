#!/usr/bin/env bash
# lid.sh close|open — the laptop lid (2026-11-14, Settings → Power → Lid).
# logind suspends when the lid closes; if Settings chooses something else (power.lid_battery / power.lid_ac:
# suspend | lock | nothing), settings-backend.sh starts lid-inhibit.service (systemd-inhibit
# handle-lid-switch), this script does it, called by Hyprland with the "Lid Switch" switch.
# Without that service it does nothing (logind does it). With an external monitor ("docked") neither.
S="$HOME/.config/hypr/settings.json"
# 2026-12-24: the lid's state for hyprland.lua (apply_external): closed with a screen connected, the laptop
# screen goes dark and you work on the external one (Settings → Screens → "Lid closed"); open, it comes back
case "${1:-}" in close) echo closed ;; open) echo open ;; esac > "${XDG_RUNTIME_DIR:-/tmp}/halo-lid"
hyprctl eval 'apply_external()' >/dev/null 2>&1
systemctl --user is-active -q lid-inhibit.service || exit 0
case "${1:-}" in
  close)
    (( $(hyprctl monitors -j | jq '[.[] | select(.name | test("^(eDP|LVDS|DSI)") | not)] | length') > 0 )) && exit 0
    if "$(dirname "$0")/ac.sh"; then   # any charger name (2026-11-27)
      act="$(jq -r '.power.lid_ac // "suspend"' "$S")"
    else
      act="$(jq -r '.power.lid_battery // "suspend"' "$S")"
    fi
    case "$act" in
      suspend) systemctl suspend ;;
      lock)    loginctl lock-session; sleep 1; hyprctl dispatch 'hl.dsp.dpms({action = "off"})' >/dev/null ;;
      *)       ;;
    esac ;;
  open) hyprctl dispatch 'hl.dsp.dpms({action = "on"})' >/dev/null ;;
  *) echo "uso: lid.sh close|open" >&2; exit 1 ;;
esac
