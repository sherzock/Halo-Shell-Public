#!/usr/bin/env bash
# Menú de privacidad (Quickshell, ~/.config/quickshell/privacy-menu; lógica en privacy-backend.py). Super+O
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" privacy-menu right
