#!/usr/bin/env bash
# special:readme (2026-11-25) is where tools/readme-lib.sh hides your windows during the README captures.
# switcher.sh (2026-11-24): Alt+Tab for the HALO switcher part (switcher/Switcher.qml), ported from
# waybar/scripts/window-switcher.sh. One IPC call opens it with the window list, or steps / confirms.
#   switcher.sh           ALT+TAB: open, or next if open
#   switcher.sh prev      ALT+SHIFT+TAB
#   switcher.sh confirm   ALT released (release bind)
set -uo pipefail
act="${1:-next}"; wins="-"   # not "[]": the CLI reads that as an empty list
if [[ $act != confirm ]]; then
    wins="$(hyprctl clients -j | jq -c 'map(select(.mapped and .workspace.id != -1 and .workspace.name != "special:readme"))
      | sort_by(.focusHistoryID) | map({addr: .address, cls: .class, title: .title, ws: (.workspace.id // .workspace.name)})' | base64 -w0)"
fi
timeout 2 quickshell ipc -c halo call switcher key "$act" "$wins" >/dev/null 2>&1
