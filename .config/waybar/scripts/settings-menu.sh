#!/usr/bin/env bash
# Panel de configuración del sistema (Quickshell, ~/.config/quickshell/settings-menu), Super+I.
# settings-menu.sh [N] abre directamente la sección N (1 Display … 7 System)
SETTINGS_SECTION="${1:-}" exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" settings-menu center
