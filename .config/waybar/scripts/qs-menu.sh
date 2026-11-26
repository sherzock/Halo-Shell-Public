#!/usr/bin/env bash
# qs-menu.sh NOMBRE [left|center|right] — abre/cierra un panel de Quickshell
# (~/.config/quickshell/NOMBRE). Solo un menú a la vez: cierra cualquier otro panel.
# El lado indica dónde se coloca el panel bajo la barra (MENU_ALIGN, ver common/DropPanel.qml):
# módulos de la izquierda, centro o derecha de waybar.
# Residentes (2026-11-14, qs-resident.list): si su servicio qs-panel@NOMBRE está activo, se abren y
# cierran por IPC al instante; si no, se lanza el proceso como siempre.
name="${1:?uso: qs-menu.sh NOMBRE [left|center|right]}"
side="${2:-center}"
DIR="$(dirname "$(readlink -f "$0")")"

# Hub (2026-11-14, ~/.config/quickshell/hub): con Settings → Display → Hub (ui.hub, por defecto sí) y su
# servicio activo, estos menús son pestañas del panel del calendario. Mismo panel abierto en otra pestaña
# = cambia de pestaña; en la misma = cierra.
# HALO (2026-11-25, cut-over): privacy and settings are their own parts now, not hub tabs.
declare -A HUB_TAB=([calendar-menu]=today [control-menu]=today [wifi-menu]=wifi [bt-menu]=bt
                    [audio-menu]=sound [battery-menu]=battery [sysmon-menu]=system)
# Settings → Bar → Hub: hub.default = la pestaña del reloj; hub.hidden = pestañas ocultas (→ panel suelto)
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
    # todo en paralelo: cerrar los demás y alternar este (una sola llamada IPC)
    quickshell ipc -c halo call launcher close >/dev/null 2>&1 &
    quickshell ipc -c halo call notif closeCenter >/dev/null 2>&1 &
    "$DIR/close-menus.sh" "$name" &
    [[ "$(quickshell ipc -c "$name" call panel toggle "$side${MENU_ORIGIN:+@$MENU_ORIGIN}" 2>/dev/null)" == opened ]] \
        && "$HOME/.config/hypr/scripts/sound.sh" open
    wait
    exit 0
fi

# Ya abierto: se le pide que suba bajo la barra y salga (common/DropPanel.qml); si no sabe, pkill
if pgrep -f "[q]uickshell -n -c $name\$" >/dev/null; then
    timeout 1 quickshell ipc -c "$name" call panel close >/dev/null 2>&1 || pkill -f "[q]uickshell -n -c $name\$"
    exit 0
fi
quickshell ipc -c halo call launcher close >/dev/null 2>&1 &   # el lanzador (servicio) también
"$DIR/close-menus.sh"
quickshell ipc -c halo call notif closeCenter >/dev/null 2>&1 &   # el centro de notificaciones también
"$HOME/.config/hypr/scripts/sound.sh" open
MENU_ALIGN="$side" quickshell -n -c "$name"
# Al cerrarse (Esc, clic fuera o pkill): quita el hueco de los avisos de notificaciones que
# pone common/DropPanel.qml, salvo que ya se haya abierto otro panel (que pone el suyo).
if ! pgrep -f '[q]uickshell -n -c ([a-z]+-menu|theme-center|overview)$' >/dev/null; then
    quickshell ipc -c halo call notif setOffset 0 >/dev/null 2>&1
    "$HOME/.config/hypr/scripts/sound.sh" close   # solo si se cierra sin que otro panel lo sustituya
fi
