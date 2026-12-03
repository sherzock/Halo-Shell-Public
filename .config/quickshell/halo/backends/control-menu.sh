#!/usr/bin/env bash
# Centro de control (Quickshell, ~/.config/quickshell/control-menu; estado en control-backend.sh). Super+N
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" control-menu right
