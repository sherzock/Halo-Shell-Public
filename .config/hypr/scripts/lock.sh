#!/usr/bin/env bash
# Lock the session, using the current theme's wallpaper
# (scripts/wallpaper.sh keeps it in ~/.local/state/hypr-wallpaper/<theme>).
# Used by Super+L, the power menu (quickshell power-menu) and hypridle's lock_cmd.
#
# Engine (settings.json lock.engine, 2026-11-16): "rice" (default) = the Quickshell lock
# (~/.config/quickshell/lock, its own process, not rice.service); "hyprlock" = hyprlock.
# Fallback, so a broken lock can never leave you stuck or unlocked:
#   - the rice lock must confirm the session is locked within 4 s ($XDG_RUNTIME_DIR/rice-lock.locked),
#     otherwise it is killed and hyprlock locks instead;
#   - if it ends in any way other than an unlock (exit 0) — crash, kill — hyprlock takes over the lock
#     (Hyprland misc.allow_session_lock_restore = true, hyprland.lua).
# Emergency from a TTY (Ctrl+Alt+F3): pkill -f "quickshell -n -c lock" → hyprlock appears.
# HALO (2026-11-25): the lock is HALO's now (□ love?, halo/tools/lock.sh, same safety design). Every caller
# of this path (panic.sh, the old power menu, scripts) goes there; the rest of this file is the old lock.
[[ -x $HOME/.config/quickshell/halo/tools/lock.sh ]] && exec "$HOME/.config/quickshell/halo/tools/lock.sh" "$@"
pidof hyprlock >/dev/null && exit 0
pgrep -f "[q]uickshell -n -c lock\$" >/dev/null && exit 0

theme="$(cat "$HOME/.config/hypr/.current_theme" 2>/dev/null || echo dark)"
theme="${theme#wall-}"   # los temas wall-* usan el fondo de su modo
wall="$(cat "$HOME/.local/state/hypr-wallpaper/$theme" 2>/dev/null || true)"
mkdir -p "$HOME/.cache/hyprlock"
# hyprlock.conf sources this file for $wallpaper; "screenshot" is the fallback
[[ -f "$wall" ]] || wall=screenshot
echo "\$wallpaper = $wall" > "$HOME/.cache/hyprlock/wallpaper.conf"

"$HOME/.config/hypr/scripts/sound.sh" lock
# Settings → Apps → Clipboard: borrar el historial al bloquear
[[ "$(jq -r '.clipboard.clear_on_lock // false' "$HOME/.config/hypr/settings.json" 2>/dev/null)" == true ]] && { cliphist wipe; wl-copy --clear; }
# Guardián USB (usb-watch.py / hypr-usb-guard): mientras está bloqueada, los USB externos nuevos no tienen driver
"$HOME/.config/hypr/scripts/usb-watch.py" locked
rice_lock() {
    local mark="${XDG_RUNTIME_DIR:-/tmp}/rice-lock.locked" snap="${XDG_RUNTIME_DIR:-/tmp}/rice-lock-snap-" pid rc i o
    rm -f "$mark"
    # the desktop as it is now, per output, for the unlock animation (focus-in into it). Runtime dir is
    # tmpfs and private; files are 0600 and removed when the lock ends, whatever happens (trap).
    trap 'rm -f "$snap"*.jpg' RETURN
    (
        umask 077
        for o in $(hyprctl monitors -j 2>/dev/null | jq -r '.[].name'); do
            grim -o "$o" -t jpeg -q 85 "$snap$o.jpg" 2>/dev/null &
        done
        wait
    )
    LOCK_WALL="$wall" quickshell -n -c lock &>/dev/null &
    pid=$!
    for i in {1..40}; do
        [[ -e $mark ]] && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    if [[ ! -e $mark ]]; then        # never locked: don't leave the session open
        kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
        return 1
    fi
    wait "$pid"; rc=$?
    rm -f "$mark"
    (( rc == 0 )) && return 0
    logger -t lock.sh "rice lock exited with $rc while locked: hyprlock takes over"
    hyprlock
    return 0
}
engine="$(jq -r '.lock.engine // "rice"' "$HOME/.config/hypr/settings.json" 2>/dev/null)"
if [[ $engine != rice ]] || ! rice_lock; then
    hyprlock "$@"
fi
setsid -f "$HOME/.config/hypr/scripts/usb-watch.py" unlocked >/dev/null 2>&1   # avisa de lo bloqueado (botón Allow)
"$HOME/.config/hypr/scripts/sound.sh" unlock
