#!/usr/bin/env bash
# Menú de música (Quickshell, ~/.config/quickshell/music-menu), centrado bajo el módulo cava
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" music-menu left
