# shellcheck shell=bash
# Helpers shared by the waybar scripts (loaded with `source`).
# The menus no longer use rofi: they're Quickshell panels (qs-menu.sh). The version with the
# rofi functions is in ~/dotfiles' history (before 2026-10-22)

# notify APP TITLE [BODY] — replaces the same app's previous notification
notify() {
  notify-send -a "$1" -h boolean:suppress-sound:true -h "string:x-canonical-private-synchronous:$1" "$2" "${3:-}" || true
}

# Asks the bar (Quickshell, ~/.config/quickshell/bar) to re-read wifi/bt/recording.
# The argument (the old waybar signal) is no longer used.
refresh_waybar() { quickshell ipc -c halo call bar refresh >/dev/null 2>&1 & }
