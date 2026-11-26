#!/usr/bin/env bash
# Abre btop en una ventana flotante; si ya está abierta, la cierra
pkill -f -- '--class btop-float' || exec kitty --class btop-float -e btop
