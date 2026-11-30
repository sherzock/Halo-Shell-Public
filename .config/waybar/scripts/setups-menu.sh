#!/usr/bin/env bash
# Setups menu (Quickshell, ~/.config/quickshell/setups-menu): Super+U or right click on the workspaces
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" setups-menu "${1:-center}"
