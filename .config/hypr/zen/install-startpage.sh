#!/usr/bin/env bash
# Pone la página de inicio del rice como pestaña nueva de Zen (autoconfig; necesita root una vez).
# Los ficheros no son del paquete, así que sobreviven a las actualizaciones de zen-browser-bin.
set -euo pipefail
D=/opt/zen-browser-bin
H="$(dirname "$(readlink -f "$0")")"
sudo install -m644 "$H/autoconfig.js" "$D/defaults/pref/autoconfig.js"
sudo install -m644 "$H/zen.cfg" "$D/zen.cfg"
echo "Done: restart Zen."
