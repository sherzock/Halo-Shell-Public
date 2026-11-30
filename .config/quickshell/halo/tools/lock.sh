#!/usr/bin/env bash
# lock.sh (2026-11-24): lock the session with the HALO lock (lock/Lock.qml, mockup 09). Ported from the old
# ~/.config/hypr/scripts/lock.sh, same safety design — a broken lock can never leave you stuck or unlocked:
#   - the HALO lock must confirm the session is locked within 4 s ($XDG_RUNTIME_DIR/halo-lock.locked),
#     otherwise it is killed and hyprlock locks instead;
#   - if it ends in any way other than an unlock (exit 0) — crash, kill — hyprlock takes over the lock
#     (Hyprland misc.allow_session_lock_restore = true, hyprland.lua).
# Engine: settings.json lock.engine — "rice" / "halo" (default) = this lock, "hyprlock" = hyprlock only.
# Emergency from a TTY (Ctrl+Alt+F3): pkill -f "halo/lock/shell.qml" → hyprlock appears.
# Cut-over: SUPER+L, hypridle's lock_cmd, panic.sh and the power menu point here; the SUPER+CTRL+ALT+L
# emergency bind kills "quickshell -n -p .*/halo/lock/shell.qml".
set -u
QML="$HOME/.config/quickshell/halo/lock/shell.qml"
S="$HOME/.config/hypr/scripts"
RUN="${XDG_RUNTIME_DIR:-/tmp}"
pidof hyprlock >/dev/null && exit 0
pgrep -f "^quickshell -n -p $QML" >/dev/null && exit 0
pgrep -f "^quickshell -n -c lock\$" >/dev/null && exit 0     # the old lock is up: never stack two

# hyprlock (the fallback) reads $wallpaper from here, as with the old lock.sh
theme="$(cat "$HOME/.config/hypr/.current_theme" 2>/dev/null || echo dark)"; theme="${theme#wall-}"
wall="$(cat "$HOME/.local/state/hypr-wallpaper/$theme" 2>/dev/null || true)"
mkdir -p "$HOME/.cache/hyprlock"
[[ -f "$wall" ]] || wall=screenshot
echo "\$wallpaper = $wall" > "$HOME/.cache/hyprlock/wallpaper.conf"

"$S/sound.sh" lock 2>/dev/null
# Settings → Apps → Clipboard: wipe the history on lock
[[ "$(jq -r '.clipboard.clear_on_lock // false' "$HOME/.config/hypr/settings.json" 2>/dev/null)" == true ]] && { cliphist wipe; wl-copy --clear; }
# USB guard: while locked, new external USB devices get no driver
"$S/usb-watch.py" locked 2>/dev/null

halo_lock() {
    local mark="$RUN/halo-lock.locked" snap="$RUN/halo-lock-snap-" pid rc i o
    rm -f "$mark"
    # the desktop as it is now, per output: what "welcome back." fades into. tmpfs, 0600, removed after.
    trap 'rm -f "$snap"*.jpg' RETURN
    # the screensaver is up (2026-11-25): the screen is the saver, so use the desktop it grabbed before
    # covering it (tools/screensaver.sh) — else the unlock fades into a picture of the saver
    local saver=0
    pgrep -f "^quickshell -n -p $HOME/.config/quickshell/halo/screensaver/shell.qml" >/dev/null && saver=1
    (
        umask 077
        for o in $(hyprctl monitors -j 2>/dev/null | jq -r '.[].name'); do
            if (( saver )) && [[ -s "$RUN/halo-saver-snap-$o.jpg" ]]; then
                cp "$RUN/halo-saver-snap-$o.jpg" "$snap$o.jpg"
            else
                timeout 2 grim -o "$o" -t jpeg -q 85 "$snap$o.jpg" 2>/dev/null &   # timeout (2026-11-30): a hung screencopy (an output off by DPMS, a stuck GPU) kept the lock from ever starting
            fi
        done
        wait
    )
    quickshell -n -p "$QML" &>/dev/null &
    pid=$!
    for i in {1..40}; do
        [[ -e $mark ]] && break
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    if [[ ! -e $mark ]]; then          # never locked: don't leave the session open
        kill "$pid" 2>/dev/null; wait "$pid" 2>/dev/null
        logger -t halo-lock "the HALO lock never confirmed: hyprlock instead"
        return 1
    fi
    # locked and covered: the screensaver under it can go (nothing of it left at unlock, no GPU spent)
    (( saver )) && "$HOME/.config/quickshell/halo/tools/screensaver.sh" stop &
    wait "$pid"; rc=$?
    rm -f "$mark"
    (( rc == 0 )) && { unlock_sound=0; return 0; }   # Lock.qml played it, in time with "welcome back."
    logger -t halo-lock "HALO lock exited with $rc while locked: hyprlock takes over"
    hyprlock
    return 0
}
unlock_sound=1   # hyprlock (the engine or the fallback) has no sound of its own: it's played here after it
engine="$(jq -r '.lock.engine // "halo"' "$HOME/.config/hypr/settings.json" 2>/dev/null)"
if [[ $engine == hyprlock ]] || ! halo_lock; then
    hyprlock "$@"
fi
setsid -f "$S/usb-watch.py" unlocked >/dev/null 2>&1
(( unlock_sound )) && "$S/sound.sh" unlock 2>/dev/null
