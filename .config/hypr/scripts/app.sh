#!/usr/bin/env bash
# app.sh browser|terminal|files|editor [args…] — abre la app por defecto (2026-11-14).
# La elige Settings → Apps (settings.json apps.<tipo>); si no hay nada, la de siempre.
# Las de terminal (nvim, yazi…) se abren dentro del terminal elegido.
#   app.sh list → JSON con las candidatas instaladas de cada tipo (lo lee el panel)
S="$HOME/.config/hypr/settings.json"
declare -A DEF=([browser]=zen-browser [terminal]=kitty [files]=thunar [editor]=code)
declare -A CAND=([browser]="zen-browser firefox chromium brave google-chrome-stable librewolf"
                 [terminal]="kitty foot alacritty wezterm ghostty"
                 [files]="thunar nautilus dolphin nemo pcmanfm yazi ranger"
                 [editor]="nvim code codium zed gnome-text-editor mousepad kate helix")
TUI=" nvim vim helix hx yazi ranger nnn "

pick() { local c; c="$(jq -r --arg k "$1" '.apps[$k] // empty' "$S" 2>/dev/null)"; echo "${c:-${DEF[$1]}}"; }

if [[ "${1:-}" == list ]]; then
  for k in browser terminal files editor; do
    for c in ${CAND[$k]}; do command -v "$c" >/dev/null && printf '%s\t%s\n' "$k" "$c"; done
  done | jq -Rn '[inputs | split("\t")] | group_by(.[0]) | map({key: .[0][0], value: map(.[1])}) | from_entries'
  exit 0
fi

kind="${1:?uso: app.sh browser|terminal|files|editor [args] | list}"; shift
cmd="$(pick "$kind")"
command -v "$cmd" >/dev/null || cmd="${DEF[$kind]}"
if [[ "$TUI" == *" $cmd "* ]]; then
  term="$(pick terminal)"
  case "$term" in
    alacritty|ghostty) exec "$term" -e "$cmd" "$@" ;;
    wezterm)           exec wezterm start -- "$cmd" "$@" ;;
    *)                 exec "$term" "$cmd" "$@" ;;    # kitty, foot
  esac
fi
exec "$cmd" "$@"
