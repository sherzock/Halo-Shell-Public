#!/usr/bin/env bash
# onebit.sh [seconds] — HALO 1-bit screen for N s (default 30): the launcher's Konami code (2026-11-24).
# Hyprland screen_shader set with `hyprctl eval` (no reload: that would wake the NVIDIA), exactly like the
# old screen-fx.sh — and like it, the shader NEVER stays on: it is removed on exit, kill or error.
# One at a time (flock). Does nothing in game mode. `onebit.sh off` removes it.
set -uo pipefail
SHADER="$(dirname "$(readlink -f "$0")")/../common/shaders/onebit-screen.glsl"
RUN="${XDG_RUNTIME_DIR:-/tmp}"
shader() { hyprctl eval "hl.config({decoration={screen_shader='$1'}})" >/dev/null 2>&1; }
[[ ${1:-} == off ]] && { shader ""; exit 0; }
[[ -f "$RUN/game-mode" ]] && exit 0
exec 9>"$RUN/halo-onebit.lock"
flock -n 9 || exit 0
nap=""
trap '[[ -n $nap ]] && kill "$nap" 2>/dev/null; shader ""' EXIT
trap 'exit 0' INT TERM
shader "$(readlink -f "$SHADER")"
sleep "${1:-30}" 9>&- & nap=$!
wait "$nap"
