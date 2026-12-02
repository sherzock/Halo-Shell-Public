#!/usr/bin/env bash
# dev.sh — run HALO in the foreground (2026-11-24; 2026-11-30: the old rice it used to swap with is gone).
# Stops halo.service, runs `quickshell -c halo` here and ALWAYS starts halo.service again when it exits
# (Ctrl+C, crash, kill), so the session is never left without a shell. Extra args go to quickshell.
set -uo pipefail
trap 'systemctl --user start halo.service; echo "↺ halo.service started again"' EXIT
systemctl --user stop halo.service
quickshell -c halo "$@"
