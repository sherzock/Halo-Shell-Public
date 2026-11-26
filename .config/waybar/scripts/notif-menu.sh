#!/usr/bin/env bash
# Centro de notificaciones (clic en "N." de la barra): lo dibuja el servicio de notificaciones
# (~/.config/quickshell/notifications), así que se abre/cierra por IPC. Como los demás menús,
# cierra cualquier otro panel antes de abrirse.
"$(dirname "$(readlink -f "$0")")/close-menus.sh" && quickshell ipc -c halo call notif setOffset 0
exec quickshell ipc -c halo call notif toggleCenter
