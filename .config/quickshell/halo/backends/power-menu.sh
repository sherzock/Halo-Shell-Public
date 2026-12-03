#!/usr/bin/env bash
# Menú de apagado (Quickshell, ~/.config/quickshell/power-menu). Antes: rofi powermenu type-1
exec "$(dirname "$(readlink -f "$0")")/qs-menu.sh" power-menu left
