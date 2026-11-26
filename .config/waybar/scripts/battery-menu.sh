#!/usr/bin/env bash
# Menú de batería (Quickshell, ~/.config/quickshell/battery-menu; lógica en battery-backend.sh). Versión anterior en rofi: historial de ~/dotfiles (antes del 2026-10-22)
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" battery-menu right
