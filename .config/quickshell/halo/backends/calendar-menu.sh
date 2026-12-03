#!/usr/bin/env bash
# Clock menu (Quickshell, ~/.config/quickshell/calendar-menu; data in sys-stats.sh). The earlier rofi version: ~/dotfiles' history (before 2026-10-22)
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" calendar-menu center
