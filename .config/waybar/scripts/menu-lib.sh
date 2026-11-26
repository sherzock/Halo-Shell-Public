# shellcheck shell=bash
# Helpers compartidos por los scripts de waybar (se carga con `source`).
# Los menús ya no usan rofi: son paneles de Quickshell (qs-menu.sh). La versión con las
# funciones de rofi está en el historial de ~/dotfiles (antes del 2026-10-22)

# notify APP TITULO [CUERPO] — reemplaza la notificación anterior de la misma app
notify() {
  notify-send -a "$1" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:$1" "$2" "${3:-}" || true
}

# Pide a la barra (Quickshell, ~/.config/quickshell/bar) que relea wifi/bt/grabación.
# El argumento (la antigua señal de waybar) ya no se usa.
refresh_waybar() { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 & }
