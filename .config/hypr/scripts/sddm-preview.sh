#!/usr/bin/env bash
# Preview the SDDM theme (the rice lock as login screen) in a window: sddm-greeter-qt6 --test-mode.
# Usage: sddm-preview.sh [dark|light|wall]   (default: the current theme). Login is not real in test mode.
set -euo pipefail
t="${1:-$(cat "$HOME/.config/hypr/.current_theme" 2>/dev/null || echo dark)}"
t="${t%%-*}"; [[ $t == wall ]] || [[ $t == light ]] || t=dark
case $t in light) n=silent ;; wall) n=silent-wall ;; *) n=silent-dark ;; esac
cd "$HOME/.config/hypr/themes/$t/sddm/$n"
exec sddm-greeter-qt6 --test-mode --theme "$PWD"
