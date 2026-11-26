#!/usr/bin/env bash
# close-menus.sh [EXCEPTO] — cierra todos los paneles de Quickshell (un menú a la vez): los normales con
# pkill y los residentes (qs-resident.list, servicio qs-panel@) por IPC, sin sonido (los sustituye otro).
# Lo usan qs-menu.sh, launcher.sh, notif-menu.sh, window-switcher.sh y los scripts de capturas.
keep="${1:-}"
pkill -f '[q]uickshell -n -c ([a-z]+-menu|theme-center|overview)$'
# residentes: solo el que está abierto. DropPanel (and the rice parts) write "namespace config target"
# to this file (2026-11-16); an old one-word line is a standalone qs-panel@ resident (config = namespace).
read -r ns cfg tgt 2>/dev/null < "${XDG_RUNTIME_DIR:-/run/user/$UID}/qs-open-resident"   # 2>/dev/null first: no file = no line, quietly
[[ -n ${ns:-} && -z ${cfg:-} ]] && { cfg=$ns; tgt=panel; [[ $ns == hub ]] && cfg=halo; }
[[ -n ${ns:-} && $ns != "$keep" ]] && quickshell ipc -c "$cfg" call "$tgt" closeQuiet >/dev/null 2>&1
exit 0
