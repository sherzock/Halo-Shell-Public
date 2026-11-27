#!/bin/sh
# qs-run.sh (2026-11-27): starts the HALO shell (halo.service ExecStart). glvnd loads NVIDIA's EGL beside
# Mesa's even when the shell draws on the Intel / AMD GPU: ~14 MB for nothing (measured, PSS). So EGL gets
# Mesa only — but only when that is certainly the GPU in use, because on a machine whose screens hang off
# the NVIDIA card, Mesa-only EGL would draw on the wrong GPU (slow, or no shell at all):
#   - every connected screen is on a non-NVIDIA card (/sys/class/drm/cardN-OUTPUT/status), and
#   - AQ_DRM_DEVICES (Hyprland's GPU choice), if set, doesn't start with the NVIDIA card, and
#   - the shell hasn't just crashed (systemd's NRestarts > 0: back to the default, in case Mesa is the cause).
# HALO_EGL=default skips it, HALO_EGL=mesa forces it (e.g. in ~/.config/environment.d/).
# exec keeps the command line "quickshell -n -c halo" that halo.sh and Hyprland's rules look for.
mesa=/usr/share/glvnd/egl_vendor.d/50_mesa.json

use_mesa() {
    [ -f "$mesa" ] || return 1
    case "${HALO_EGL:-}" in default) return 1 ;; mesa) return 0 ;; esac
    [ "$(systemctl --user show -p NRestarts --value halo.service 2>/dev/null)" = 0 ] || return 1
    if [ -n "${AQ_DRM_DEVICES:-}" ]; then
        first=$(readlink -f "${AQ_DRM_DEVICES%%:*}" 2>/dev/null)
        [ "$(cat "/sys/class/drm/${first##*/}/device/vendor" 2>/dev/null)" = 0x10de ] && return 1
    fi
    any=0
    for s in /sys/class/drm/card*-*/status; do
        [ "$(cat "$s" 2>/dev/null)" = connected ] || continue
        card=${s%/status}; card=${card##*/}; card=${card%%-*}
        [ "$(cat "/sys/class/drm/$card/device/vendor" 2>/dev/null)" = 0x10de ] && return 1
        any=1
    done
    [ "$any" = 1 ]
}
use_mesa && export __EGL_VENDOR_LIBRARY_FILENAMES="$mesa"
exec /usr/bin/quickshell -n -c halo
