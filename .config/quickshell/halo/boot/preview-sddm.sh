#!/usr/bin/env bash
# preview-sddm.sh (2026-11-25): the HALO login screen in a window, as SDDM would show it —
# sddm-greeter-qt6 --test-mode on ~/.cache/halo/boot/sddm/halo (make-boot.py sddm builds it). Nothing logs in.
set -euo pipefail
d="$HOME/.cache/halo/boot/sddm/halo"
[[ -f $d/Main.qml ]] || python3 "$(dirname "$(readlink -f "$0")")/make-boot.py" sddm >/dev/null
# HALO_DEMO=1 (2026-11-25, tools/readme-shots.sh): a fresh build, copied with demoUser=halo in theme.conf
if [[ ${HALO_DEMO:-} == 1 ]]; then
    python3 "$(dirname "$(readlink -f "$0")")/make-boot.py" sddm >/dev/null
    t="${XDG_RUNTIME_DIR:-/tmp}/halo-sddm-demo"
    rm -rf "$t"; cp -r "$d" "$t"; printf 'demoUser=halo\n' >>"$t/theme.conf"; d="$t"
fi
exec sddm-greeter-qt6 --test-mode --theme "$d"
