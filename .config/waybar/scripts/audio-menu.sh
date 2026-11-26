#!/usr/bin/env bash
# Menú de audio (Quickshell, ~/.config/quickshell/audio-menu; lógica en audio-backend.sh). Versión anterior en rofi: historial de ~/dotfiles (antes del 2026-10-22)
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" audio-menu right
