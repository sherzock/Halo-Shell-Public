#!/usr/bin/env bash
# Notification centre (click "N." in the bar): drawn by the notification service
# (~/.config/quickshell/notifications), so it opens/closes through IPC. Like the other menus,
# it closes any other panel before opening.
"$(dirname "$(readlink -f "$0")")/close-menus.sh" && quickshell ipc -c halo call notif setOffset 0
exec quickshell ipc -c halo call notif toggleCenter
