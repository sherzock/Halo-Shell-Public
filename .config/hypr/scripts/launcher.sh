#!/usr/bin/env bash
# launcher.sh [apps|clip] — opens/closes the launcher (Quickshell, launcher part of halo.service).
# Like qs-menu.sh: only one panel at a time, so it closes the others first.
mode="${1:-apps}"
"$HOME/.config/quickshell/halo/backends/close-menus.sh"
quickshell ipc -c halo call notif closeCenter >/dev/null 2>&1 &
if ! quickshell ipc -c halo call launcher toggle "$mode" >/dev/null 2>&1; then
    systemctl --user start halo.service
    for _ in {1..30}; do
        quickshell ipc -c halo call launcher open "$mode" >/dev/null 2>&1 && exit 0
        sleep 0.1
    done
    # the shell won't start (systemd gave up after a crash loop): say so instead of doing nothing
    systemctl --user is-active -q halo.service || exec "$HOME/.config/quickshell/halo/tools/rescue.sh" halo.service
fi
