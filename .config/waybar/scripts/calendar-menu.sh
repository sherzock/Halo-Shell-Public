#!/usr/bin/env bash
# Menú del reloj (Quickshell, ~/.config/quickshell/calendar-menu; datos en sys-stats.sh). Versión anterior en rofi: historial de ~/dotfiles (antes del 2026-10-22)
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" calendar-menu center
