#!/usr/bin/env bash
# dev.sh — try HALO in place of the old rice (2026-11-24). Stops rice.service, runs `quickshell -c halo`
# in the foreground and ALWAYS starts rice.service again when HALO exits (Ctrl+C, crash, kill), so the
# session is never left without a shell. Extra args go to quickshell.
#   tools/dev.sh            → swap rice for HALO until Ctrl+C
#   tools/dev.sh --side     → run HALO next to rice (fine while HALO only owns the wallpaper)
set -uo pipefail
if [[ ${1:-} == --side ]]; then shift; exec quickshell -c halo "$@"; fi
trap 'systemctl --user start rice.service; echo "↺ rice.service started again"' EXIT
systemctl --user stop rice.service
quickshell -c halo "$@"
