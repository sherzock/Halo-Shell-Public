#!/usr/bin/env bash
# close-menus.sh [EXCEPT] — closes every Quickshell panel (one menu at a time): the normal ones with
# pkill and the residents (qs-resident.list, qs-panel@ service) through IPC, silently (another one replaces them).
# Used by qs-menu.sh, launcher.sh, notif-menu.sh, window-switcher.sh and the screenshot scripts.
keep="${1:-}"
pkill -f '[q]uickshell -n -c ([a-z]+-menu|theme-center|overview)$'
# residents: only the open one. DropPanel (and the rice parts) write "namespace config target"
# to this file (2026-11-16); an old one-word line is a standalone qs-panel@ resident (config = namespace).
read -r ns cfg tgt 2>/dev/null < "${XDG_RUNTIME_DIR:-/run/user/$UID}/qs-open-resident"   # 2>/dev/null first: no file = no line, quietly
[[ -n ${ns:-} && -z ${cfg:-} ]] && { cfg=$ns; tgt=panel; [[ $ns == hub ]] && cfg=halo; }
[[ -n ${ns:-} && $ns != "$keep" ]] && quickshell ipc -c "$cfg" call "$tgt" closeQuiet >/dev/null 2>&1
exit 0
