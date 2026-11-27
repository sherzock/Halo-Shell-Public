#!/usr/bin/env bash
# lid.sh close|open — tapa del portátil (2026-11-14, Settings → Power → Lid).
# logind suspende al cerrar la tapa; si en Settings se elige otra cosa (power.lid_battery / power.lid_ac:
# suspend | lock | nothing), settings-backend.sh arranca lid-inhibit.service (systemd-inhibit
# handle-lid-switch) y lo hace este script, que llama Hyprland con el interruptor "Lid Switch".
# Sin ese servicio no hace nada (lo hace logind). Con un monitor externo ("docked") tampoco.
S="$HOME/.config/hypr/settings.json"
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
