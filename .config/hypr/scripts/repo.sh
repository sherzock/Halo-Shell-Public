#!/usr/bin/env bash
# repo.sh [RUTA] — abre el visor de repos (~/.config/quickshell/repo, Super+K). Proceso propio, solo mientras
# la ventana está abierta. Sin RUTA usa el repo de la ventana enfocada: el directorio del proceso más profundo
# que cuelga de ella (kitty → zsh → nvim), así desde un terminal o un nvim abre ese proyecto. Si no hay repo,
# la ventana sale con el selector de repos. Si ya hay un visor de ese repo abierto, lo enfoca.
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
