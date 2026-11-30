#!/usr/bin/env bash
# qs-menu.sh NAME [left|center|right] — opens/closes a Quickshell panel
# (~/.config/quickshell/NAME). One menu at a time: it closes any other panel.
# The side says where the panel goes under the bar (MENU_ALIGN, see common/DropPanel.qml):
# modules on the left, centre or right of waybar.
# Residents (2026-11-14, qs-resident.list): if their qs-panel@NAME service is running, they open and
# close through IPC at once; if not, the process is started as always.
name="${1:?uso: qs-menu.sh NOMBRE [left|center|right]}"
side="${2:-center}"
DIR="$(dirname "$(readlink -f "$0")")"

# Hub (2026-11-14, ~/.config/quickshell/hub): with Settings → Display → Hub (ui.hub, on by default) and its
# service running, these menus are tabs of the calendar panel. Same panel open on another tab
# = switches tab; on the same one = closes.
# HALO (2026-11-25, cut-over): privacy and settings are their own parts now, not hub tabs.
declare -A HUB_TAB=([calendar-menu]=today [control-menu]=today [wifi-menu]=wifi [bt-menu]=bt
                    [audio-menu]=sound [battery-menu]=battery [sysmon-menu]=system)
# Settings → Bar → Hub: hub.default = the clock's tab; hub.hidden = hidden tabs (→ standalone panel)
hub_on() {
    local t="${HUB_TAB[$name]:-}" S="$HOME/.config/hypr/settings.json"
    [[ -n $t ]] || return 1
    [[ "$(jq -r '.ui.hub' "$S" 2>/dev/null)" != false ]] || return 1
    jq -e --arg t "$t" '(.hub.hidden // []) | index($t)' "$S" >/dev/null 2>&1 && return 1
    systemctl --user is-active -q halo.service   # the hub is part of the HALO shell
}
if hub_on; then
    [[ $name == calendar-menu ]] && HUB_TAB[calendar-menu]="$(jq -r '.hub.default // "today"' "$HOME/.config/hypr/settings.json" 2>/dev/null)"
    quickshell ipc -c halo call launcher close >/dev/null 2>&1 &
    quickshell ipc -c halo call notif closeCenter >/dev/null 2>&1 &
    "$DIR/close-menus.sh" hub &
    tab="${HUB_TAB[$name]}"
    # MENU_ORIGIN="x,w" (set by the bar on click): the panel grows out of that bar item (DropPanel)
    [[ "$(quickshell ipc -c halo call hub goto "$tab${MENU_ORIGIN:+@$MENU_ORIGIN}" 2>/dev/null)" == opened ]] \
        && "$HOME/.config/hypr/scripts/sound.sh" open
    wait
    exit 0
fi

# Parts of the HALO shell (2026-11-25, was rice.service): open at once by IPC. If HALO isn't running, or the
# call fails (still starting at login), the old panel is started on its own below, as before.
declare -A RICE_PART=([music-menu]=music [power-menu]=power [keys-menu]=keys [setups-menu]=setups
                      [welcome-menu]=welcome [overview]=overview [theme-center]=themes
                      [privacy-menu]=privacy [settings-menu]=settings)
part="${RICE_PART[$name]:-}"
if [[ -n $part ]] && systemctl --user is-active -q halo.service; then
    quickshell ipc -c halo call launcher close >/dev/null 2>&1 &
    quickshell ipc -c halo call notif closeCenter >/dev/null 2>&1 &
    "$DIR/close-menus.sh" "$name" &
    if [[ $part == settings && -n ${SETTINGS_SECTION:-} ]]; then   # settings-menu.sh SECTION: open there
        timeout 2 quickshell ipc -c halo call settings open "$SETTINGS_SECTION" >/dev/null 2>&1 && r=opened
    else
        r="$(timeout 2 quickshell ipc -c halo call "$part" toggle "$side${MENU_ORIGIN:+@$MENU_ORIGIN}" 2>/dev/null)"
    fi
    wait
    if [[ $r == opened || $r == closed ]]; then
        [[ $r == opened ]] && "$HOME/.config/hypr/scripts/sound.sh" open
        exit 0
    fi
fi

if grep -qx "$name" "$DIR/qs-resident.list" 2>/dev/null && systemctl --user is-active -q "qs-panel@$name.service"; then
    # everything in parallel: close the others and toggle this one (a single IPC call)
    quickshell ipc -c halo call launcher close >/dev/null 2>&1 &
    quickshell ipc -c halo call notif closeCenter >/dev/null 2>&1 &
    "$DIR/close-menus.sh" "$name" &
    [[ "$(quickshell ipc -c "$name" call panel toggle "$side${MENU_ORIGIN:+@$MENU_ORIGIN}" 2>/dev/null)" == opened ]] \
        && "$HOME/.config/hypr/scripts/sound.sh" open
    wait
    exit 0
fi

# Already open: it's asked to slide up under the bar and leave (common/DropPanel.qml); if it can't, pkill
if pgrep -f "[q]uickshell -n -c $name\$" >/dev/null; then
    timeout 1 quickshell ipc -c "$name" call panel close >/dev/null 2>&1 || pkill -f "[q]uickshell -n -c $name\$"
    exit 0
fi
quickshell ipc -c halo call launcher close >/dev/null 2>&1 &   # the launcher (service) too
"$DIR/close-menus.sh"
quickshell ipc -c halo call notif closeCenter >/dev/null 2>&1 &   # the notification centre too
"$HOME/.config/hypr/scripts/sound.sh" open
MENU_ALIGN="$side" quickshell -n -c "$name"
# When it closes (Esc, click outside or pkill): removes the notification gap that
# common/DropPanel.qml sets, unless another panel has opened already (which sets its own).
if ! pgrep -f '[q]uickshell -n -c ([a-z]+-menu|theme-center|overview)$' >/dev/null; then
    quickshell ipc -c halo call notif setOffset 0 >/dev/null 2>&1
    "$HOME/.config/hypr/scripts/sound.sh" close   # only if it closes without another panel replacing it
fi
