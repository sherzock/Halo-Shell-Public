#!/usr/bin/env bash
# Old path of the lock (panic.sh, old binds and scripts call it). 2026-11-30: the old rice (its Quickshell lock,
# ~/.config/quickshell/lock) is gone with the dotfiles repo; this only hands over to HALO's lock
# (halo/tools/lock.sh: □ love?, with hyprlock as its own fallback) — and to hyprlock if HALO's isn't there,
# so this path can never fail to lock.
[[ -x $HOME/.config/quickshell/halo/tools/lock.sh ]] && exec "$HOME/.config/quickshell/halo/tools/lock.sh" "$@"
pidof hyprlock >/dev/null && exit 0
exec hyprlock
