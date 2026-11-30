#!/usr/bin/env bash
# Battery menu (Quickshell, ~/.config/quickshell/battery-menu; logic in battery-backend.sh). The earlier rofi version: ~/dotfiles' history (before 2026-10-22)
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" battery-menu right
