#!/usr/bin/env bash
# Menú de setups (Quickshell, ~/.config/quickshell/setups-menu): Super+U o clic derecho en los workspaces
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" setups-menu "${1:-center}"
