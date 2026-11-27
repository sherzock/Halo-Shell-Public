#!/usr/bin/env bash
# Datos del panel de bienvenida (~/.config/quickshell/welcome-menu):
#   welcome-backend.sh info      JSON rápido: nombre, kernel, batería, tiempo de arranque
# Las actualizaciones pendientes salen de settings-backend.sh updates (repo + AUR).
case "${1:-info}" in
  info)
    name="${USER^}"
    bat=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1)   # BAT0, BAT1… (2026-11-27)
    cap="$(cat $bat/capacity 2>/dev/null || echo -1)"
    st="$(cat $bat/status 2>/dev/null || echo Unknown)"
    # "Startup finished in … = 32.101s" → 32.1 (falla mientras el arranque no ha terminado)
    boot="$(systemd-analyze 2>/dev/null | sed -n '1s/.*= *//p' | sed 's/ *$//')"
    jq -cn --arg name "$name" --arg kernel "$(uname -r)" --argjson bat "$cap" --arg batSt "$st" \
          --arg boot "$boot" '{name: $name, kernel: $kernel, bat: $bat, batSt: $batSt, boot: $boot}'
    ;;
esac
