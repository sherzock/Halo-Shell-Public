#!/usr/bin/env bash
# app.sh browser|terminal|files|editor [args…] — abre la app por defecto (2026-11-14).
# La elige Settings → Apps (settings.json apps.<tipo>); si no hay nada, la de siempre.
# Las de terminal (nvim, yazi…) se abren dentro del terminal elegido.
#   app.sh list → JSON con las candidatas instaladas de cada tipo (lo lee el panel)
#   app.sh run [--hold] [--cwd DIR] CMD… → CMD inside the chosen terminal (2026-11-27: nothing calls kitty
#       directly any more; each terminal takes its command its own way). --hold keeps it open after.
# Fallback (2026-11-27): the chosen app, else the default, else the first installed candidate — a machine
# without kitty / Zen / Thunar / VS Code still opens something.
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

resolve() {   # resolve KIND → an installed command (or the default name if none is installed)
  local c; c="$(pick "$1")"
  command -v "$c" >/dev/null && { echo "$c"; return; }
  command -v "${DEF[$1]}" >/dev/null && { echo "${DEF[$1]}"; return; }
  for c in ${CAND[$1]}; do command -v "$c" >/dev/null && { echo "$c"; return; }; done
  for c in konsole gnome-terminal xfce4-terminal xterm; do [[ $1 == terminal ]] && command -v "$c" >/dev/null && { echo "$c"; return; }; done
  echo "${DEF[$1]}"
}
in_term() {   # in_term CMD… → exec the chosen terminal running CMD
  local term; term="$(resolve terminal)"
  case "$term" in
    kitty|foot)                   exec "$term" "$@" ;;
    wezterm)                      exec wezterm start -- "$@" ;;
    gnome-terminal)               exec gnome-terminal -- "$@" ;;
    *)                            exec "$term" -e "$@" ;;    # alacritty, ghostty, konsole, xfce4-terminal, xterm
  esac
}

if [[ "${1:-}" == run ]]; then
  shift; hold=0
  while [[ "${1:-}" == --* ]]; do
    case "$1" in --hold) hold=1; shift ;; --cwd) cd "$2" 2>/dev/null || :; shift 2 ;; *) break ;; esac
  done
  if (( hold )); then in_term sh -c '"$@"; printf "\n[done — Enter closes]"; read -r _' sh "$@"; fi
  in_term "$@"
fi

kind="${1:?uso: app.sh browser|terminal|files|editor [args] | list | run CMD}"; shift
cmd="$(resolve "$kind")"
[[ "$TUI" == *" $cmd "* ]] && in_term "$cmd" "$@"
exec "$cmd" "$@"
