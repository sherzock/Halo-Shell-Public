#!/usr/bin/env bash
# repo.sh [PATH] — opens the repo viewer (~/.config/quickshell/repo, Super+K). Its own process, only while
# the window is open. Without PATH it uses the focused window's repo: the directory of the deepest process
# under it (kitty → zsh → nvim), so from a terminal or an nvim it opens that project. If there's no repo,
# the window shows the repo picker. If a viewer of that repo is already open, it focuses it.
path="${1:-}"
if [[ -z $path ]]; then
    pid=$(hyprctl activewindow -j 2>/dev/null | jq -r '.pid // empty')
    deepest() { local c; c=$(pgrep -P "$1" | tail -1); if [[ -n $c ]]; then deepest "$c"; else echo "$1"; fi; }
    [[ -n $pid ]] && path=$(readlink "/proc/$(deepest "$pid")/cwd" 2>/dev/null)
fi
root=""
[[ -n $path ]] && root=$(git -C "$path" rev-parse --show-toplevel 2>/dev/null)
# a bare repo (the dotfiles, ~/dotfiles) has no top level: open the repo dir itself
[[ -z $root && -n $path && $(git -C "$path" rev-parse --is-bare-repository 2>/dev/null) == true ]] \
    && root=$(cd "$path" && pwd -P)
if [[ -n $root ]]; then
    addr=$(hyprctl clients -j | jq -r --arg t "Repo — $(basename "$root")" '.[] | select(.title == $t) | .address' | head -1)
    if [[ -n $addr ]]; then hyprctl dispatch "hl.dsp.focus({window=\"address:$addr\"})" >/dev/null; exit 0; fi
fi
# a viewer process with no window left (closed before the fix in shell.qml, or crashed UI) would block
# the launch below (-n = no duplicates): end it. Anchored pattern, so this script never matches itself.
if ! hyprctl clients -j | jq -e '.[] | select(.class == "org.quickshell" and (.title | startswith("Repo")))' >/dev/null; then
    pkill -f "^quickshell -n -p $HOME/.config/quickshell/repo\$" && sleep 0.3
fi
REPO_PATH="$root" exec setsid -f quickshell -n -p "$HOME/.config/quickshell/repo" >/dev/null 2>&1
