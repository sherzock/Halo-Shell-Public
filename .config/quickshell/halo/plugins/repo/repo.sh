#!/usr/bin/env bash
# repo.sh [PATH] (2026-11-24; the repo plugin's launcher since 2026-12-03): SUPER+K with the HALO repo viewer (Repo.qml). Port of hypr/scripts/repo.sh:
# without PATH it takes the repo of the focused window — the cwd of its deepest child process (kitty → zsh →
# nvim). A bare repo (~/dotfiles, ~/halo) opens as itself. No repo → the viewer opens on its picker. If a
# viewer of that repo is open already, it is focused instead.
QML="$(dirname "$(readlink -f "$0")")/shell.qml"
path="${1:-}"
if [[ -z $path ]]; then
    pid=$(hyprctl activewindow -j 2>/dev/null | jq -r '.pid // empty')
    deepest() { local c; c=$(pgrep -P "$1" | tail -1); if [[ -n $c ]]; then deepest "$c"; else echo "$1"; fi; }
    [[ -n $pid ]] && path=$(readlink "/proc/$(deepest "$pid")/cwd" 2>/dev/null)
fi
root=""
[[ -n $path ]] && root=$(git -C "$path" rev-parse --show-toplevel 2>/dev/null)
[[ -z $root && -n $path && $(git -C "$path" rev-parse --is-bare-repository 2>/dev/null) == true ]] \
    && root=$(cd "$path" && pwd -P)
if [[ -n $root ]]; then
    addr=$(hyprctl clients -j | jq -r --arg t "Repo — $(basename "$root")" '.[] | select(.title == $t) | .address' | head -1)
    if [[ -n $addr ]]; then hyprctl dispatch "hl.dsp.focus({window=\"address:$addr\"})" >/dev/null; exit 0; fi
fi
REPO_PATH="$root" exec setsid -f quickshell -n -p "$QML" >/dev/null 2>&1
