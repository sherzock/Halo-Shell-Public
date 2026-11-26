#!/usr/bin/env bash
# install.sh — puts HALO in your home. Read it before you run it; it never uses sudo.
#
#   ./install.sh             check the packages, back up what it would replace, copy HALO into ~
#   ./install.sh --dry-run   only say what it would do
#   ./install.sh --force     go on even if a required package is missing
#
# What it does, in order:
#   1. tools/check-deps.sh: lists missing packages (and the pacman line to get them).
#   2. Every file of this repo goes to the same path under ~. A file that is already there and differs is
#      moved first to ~/halo-backup-DATE/ (same path), so nothing of yours is lost. An old
#      ~/.config/hypr/hyprland.conf goes there too: Hyprland would read it instead of HALO's hyprland.lua.
#   3. An empty ~/.config/hypr/settings.json (every setting at its default; Settings, Super+I, edits it).
#   4. `halo` and `rice` in ~/.local/bin, HALO's fonts in ~/.local/share/fonts/halo.
# Nothing starts until you log in to Hyprland: hyprland.lua starts the shell (halo.service) and the helpers.
set -euo pipefail

REPO="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
DRY=0 FORCE=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --force) FORCE=1 ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "unknown option: $a (see --help)" >&2; exit 2 ;;
  esac
done
run() { if ((DRY)); then printf '  would: %s\n' "$*"; else "$@"; fi }

echo "== 1. packages"
if ! bash "$REPO/.config/quickshell/halo/tools/check-deps.sh" --pacman; then
  if ((FORCE)); then echo "(going on: --force)"
  elif ((DRY)); then echo "(a real install would stop here; --force goes on anyway)"
  else echo; echo "Install the missing packages and run this again (or add --force)."; exit 1; fi
fi

echo; echo "== 2. files"
BACKUP="$HOME/halo-backup-$(date +%Y%m%d-%H%M%S)"
backed=0 copied=0
backup() {   # backup PATH-FROM-HOME
  run mkdir -p "$BACKUP/$(dirname "$1")"
  run mv "$HOME/$1" "$BACKUP/$1"
  backed=$((backed + 1))
}
[[ -e "$HOME/.config/hypr/hyprland.conf" ]] && backup ".config/hypr/hyprland.conf"
while IFS= read -r -d '' f; do
  case "$f" in README.md|install.sh|LICENSE|.gitignore|.gitattributes) continue ;; esac
  if [[ -e "$HOME/$f" || -L "$HOME/$f" ]]; then
    cmp -s "$REPO/$f" "$HOME/$f" && continue
    backup "$f"
  fi
  run mkdir -p "$HOME/$(dirname "$f")"
  run cp -a "$REPO/$f" "$HOME/$f"
  copied=$((copied + 1))
done < <(git -C "$REPO" ls-files -z)
echo "  $copied files copied, $backed backed up$( ((backed)) && echo " to ${BACKUP/#$HOME/\~}")"

echo; echo "== 3. settings"
if [[ -e "$HOME/.config/hypr/settings.json" ]]; then echo "  keeping your settings.json"
else run sh -c "echo '{}' > \"\$HOME/.config/hypr/settings.json\""; echo "  settings.json: every setting at its default"; fi

echo; echo "== 4. commands and fonts"
run mkdir -p "$HOME/.local/bin" "$HOME/.local/share/fonts/halo"
run ln -sfn "$HOME/.config/quickshell/halo/tools/halo.sh" "$HOME/.local/bin/halo"
run ln -sfn "$HOME/.config/hypr/scripts/rice.sh" "$HOME/.local/bin/rice"
run cp "$HOME/.config/quickshell/halo/common/fonts/"*.ttf "$HOME/.local/share/fonts/halo/"
((DRY)) || fc-cache -f >/dev/null 2>&1 || true
command -v xdg-user-dirs-update >/dev/null && run xdg-user-dirs-update
command -v systemctl >/dev/null && run systemctl --user daemon-reload

cat <<'EOF'

Done. Log in to Hyprland (choose it in your login screen) and HALO starts.
  Super+H   every keybinding        Super+I   Settings (keys, look, power, sounds…)
  halo status | logs | restart     from a terminal
Optional root steps (each once, with sudo, read them first): see "Optional root steps" in README.md.
EOF
