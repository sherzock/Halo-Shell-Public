#!/usr/bin/env bash
# Audio menu (Quickshell, ~/.config/quickshell/audio-menu; logic in audio-backend.sh). The earlier rofi version: ~/dotfiles' history (before 2026-10-22)
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" audio-menu right
