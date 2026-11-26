#!/usr/bin/env bash
# qs-residents.sh sync — starts/stops the standalone resident panels (qs-panel@NAME, qs-resident.list).
# With the hub on (settings.json ui.hub, default), the hub (part of rice.service) already shows these
# menus as tabs, so a separate ~100 MB process each is only kept for a tab hidden in Settings → Bar → Hub
# (control-menu is the hub's "Today": never needed then). hyprland.lua runs it at login; the Settings
# panel after changing the hub options. Without a resident, qs-menu.sh just launches the panel (~0.7 s).
S="$HOME/.config/hypr/settings.json"
LIST="$(dirname "$(readlink -f "$0")")/qs-resident.list"
declare -A TAB=([control-menu]=today [wifi-menu]=wifi [bt-menu]=bt [audio-menu]=sound
                [battery-menu]=battery [privacy-menu]=privacy [sysmon-menu]=system [settings-menu]=settings)
hub=$(jq -r '.ui.hub' "$S" 2>/dev/null)
mapfile -t hidden < <(jq -r '(.hub.hidden // [])[]' "$S" 2>/dev/null)
needed() {
    [[ $hub == false ]] && return 0
    local t="${TAB[$1]:-}"
    [[ -z $t || $t == today ]] && { [[ -z $t ]]; return; }
    printf '%s\n' "${hidden[@]}" | grep -qx "$t"
}
case "${1:-sync}" in
  sync)
    while read -r p; do
        [[ -z $p || $p == \#* ]] && continue
        if needed "$p"; then systemctl --user start "qs-panel@$p.service"
        else systemctl --user stop "qs-panel@$p.service" 2>/dev/null; fi
    done < "$LIST" ;;
  list)
    while read -r p; do [[ -z $p || $p == \#* ]] && continue; needed "$p" && echo "$p"; done < "$LIST" ;;
  *) sed -n 2,6p "$0"; exit 2 ;;
esac
