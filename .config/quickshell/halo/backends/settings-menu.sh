#!/usr/bin/env bash
# System settings panel (Quickshell, ~/.config/quickshell/settings-menu), Super+I.
# settings-menu.sh [N] opens section N directly (1 Display … 7 System)
SETTINGS_SECTION="${1:-}" exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" settings-menu center
