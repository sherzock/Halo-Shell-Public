#!/usr/bin/env bash
# Makes the rice's start page Zen's new tab (autoconfig; needs root once).
# The files don't belong to the package, so they survive zen-browser-bin updates.
set -euo pipefail
D=/opt/zen-browser-bin
H="$(dirname "$(readlink -f "$0")")"
sudo install -m644 "$H/autoconfig.js" "$D/defaults/pref/autoconfig.js"
sudo install -m644 "$H/zen.cfg" "$D/zen.cfg"
echo "Done: restart Zen."
