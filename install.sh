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
#   3. An empty ~/.config/hypr/settings.json (every setting at its default; Settings, Super+I, edits it); an
#      existing one from an older HALO is moved to the current format (hypr/scripts/settings-migrate.py).
#   4. `halo` and `rice` in ~/.local/bin, HALO's fonts in ~/.local/share/fonts/halo.
#   5. ~/.local/state/halo/manifest (every file it installed, with its checksum) and install (version,
#      where this copy lives), plus uninstall.sh in ~/.local/share/halo/.
# Running it again over an older HALO is an update (`halo update` does that): files you never touched are
# replaced quietly, files you changed are backed up first, files HALO no longer ships are taken away
# (backed up if you had changed them). 2026-11-30.
# Nothing starts until you log in to Hyprland: hyprland.lua starts the shell (halo.service) and the helpers.
set -euo pipefail

REPO="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
DRY=0 FORCE=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --force) FORCE=1 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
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
STATE="$HOME/.local/state/halo"
MANIFEST="$STATE/manifest"            # "sha256  path" of every file the last install put in ~
BACKUP="$HOME/halo-backup-$(date +%Y%m%d-%H%M%S)"
backed=0 copied=0 updated=0 removed=0
backup() {   # backup PATH-FROM-HOME
  run mkdir -p "$BACKUP/$(dirname "$1")"
  run mv "$HOME/$1" "$BACKUP/$1"
  backed=$((backed + 1))
  ((${#before[@]})) && echo "  your edited ~/$1 → backup (HALO's new one replaces it)"
  true
}
# a link counts by where it points (2026-12-03: waybar/scripts is a link to a folder, and sha256sum of a folder
# failed and stopped the install)
sum() { if [[ -L $1 ]]; then printf 'link:%s' "$(readlink "$1")" | sha256sum | cut -d' ' -f1; else sha256sum "$1" 2>/dev/null | cut -d' ' -f1; fi; }
same() { if [[ -L $1 || -L $2 ]]; then [[ -L $1 && -L $2 && "$(readlink "$1")" == "$(readlink "$2")" ]]; else cmp -s "$1" "$2"; fi; }
# PATH-FROM-HOME reached through a link (a folder that became a link): it isn't that file any more, it's the
# file the link leads to, which this install owns under its own name — never remove or back it up by this one
via_link() {
  local rel; rel=$(dirname "$1"); [[ $rel == . || ! -d "$HOME/$rel" ]] && return 1
  [[ "$(cd "$HOME/$rel" && pwd -P)" != "$(cd "$HOME" && pwd -P)/$rel" ]]
}
declare -A before=()                  # what the previous install put there (empty on a first install)
if [[ -s $MANIFEST ]]; then
  while read -r h p; do before["$p"]="$h"; done < "$MANIFEST"
  echo "  updating: $(grep -s '^version=' "$STATE/install" | cut -d= -f2 || echo '?') → $(cat "$REPO/.config/quickshell/halo/VERSION" 2>/dev/null || echo '?')"
fi
untouched() { [[ -n ${before[$1]:-} && "$(sum "$HOME/$1")" == "${before[$1]}" ]]; }
# yours once installed (2026-11-30): put there only when missing, never replaced by an update — your setups,
# and the idle file Settings writes from your idle times
userfile() { case "$1" in .config/hypr/setups.json|.config/hypr/hypridle.conf) return 0 ;; esac; return 1; }
[[ -e "$HOME/.config/hypr/hyprland.conf" ]] && backup ".config/hypr/hyprland.conf"
# 2026-12-03: the backends moved to quickshell/halo/backends and waybar/scripts became a link to them. A HALO from
# before has it as a folder: it goes to the backup (anything of yours in it stays there), the link takes its place
if [[ -d "$HOME/.config/waybar/scripts" && ! -L "$HOME/.config/waybar/scripts" ]]; then
  run mkdir -p "$BACKUP/.config/waybar"; run mv "$HOME/.config/waybar/scripts" "$BACKUP/.config/waybar/scripts"; backed=$((backed + 1))
  echo "  ~/.config/waybar/scripts → the backup: the backends live in ~/.config/quickshell/halo/backends now"
fi
declare -A now=()
manifest=""
while IFS= read -r -d '' f; do
  case "$f" in README.md|install.sh|uninstall.sh|try.sh|LICENSE|CHANGELOG.md|SECURITY.md|.gitignore|.gitattributes|.github/*) continue ;; esac
  now["$f"]=1
  manifest+="$(sum "$REPO/$f")  $f"$'\n'
  if [[ -e "$HOME/$f" || -L "$HOME/$f" ]]; then
    same "$REPO/$f" "$HOME/$f" && continue
    ((${#before[@]})) && userfile "$f" && continue      # an update: it's yours now
    if untouched "$f"; then updated=$((updated + 1)); else backup "$f"; fi
  else copied=$((copied + 1)); fi
  run mkdir -p "$HOME/$(dirname "$f")"
  # a link replaces what is there (cp -a onto a link to a folder would put the copy inside that folder)
  if [[ -L "$REPO/$f" ]]; then run ln -sfn "$(readlink "$REPO/$f")" "$HOME/$f"; continue; fi
  run cp -a "$REPO/$f" "$HOME/$f"
done < <(git -C "$REPO" ls-files -z)
# files the previous HALO had and this one doesn't (a stale .qml would still be loaded by its folder)
for f in "${!before[@]}"; do
  [[ -n ${now[$f]:-} || ! -e "$HOME/$f" ]] && continue
  via_link "$f" && continue
  if untouched "$f"; then run rm -f "$HOME/$f"; else backup "$f"; fi
  removed=$((removed + 1))
  ((DRY)) || rmdir -p --ignore-fail-on-non-empty "$(dirname "$HOME/$f")" 2>/dev/null || true
done
echo "  $copied new, $updated updated, $removed gone, $backed backed up$( ((backed)) && echo " to ${BACKUP/#$HOME/\~}")"

echo; echo "== 3. settings"
if [[ -e "$HOME/.config/hypr/settings.json" ]]; then echo "  keeping your settings.json"
else run sh -c "echo '{}' > \"\$HOME/.config/hypr/settings.json\""; echo "  settings.json: every setting at its default"; fi
# an older HALO's settings.json moves to this version's format (a copy goes to ~/.local/state/halo/settings-backups)
if ((DRY)); then python3 "$REPO/.config/hypr/scripts/settings-migrate.py" --check "$HOME/.config/hypr/settings.json" | sed 's/^/  would migrate: /'
else python3 "$HOME/.config/hypr/scripts/settings-migrate.py" | sed 's/^/  /'; fi
# plugins (2026-12-03): the ones HALO installs by default (clock, now playing, commits, the visualizer, the repo
# viewer), once; links in ~/.config/halo/plugins, so they update with HALO. Then halo plugin list / Settings → Plugins.
if ((DRY)); then echo "  would install the default plugins (if this is the first time)"
else python3 "$HOME/.config/quickshell/halo/tools/plugins.py" migrate && echo "  plugins: $(ls "$HOME/.config/halo/plugins" 2>/dev/null | paste -sd' ')"; fi

echo; echo "== 4. commands and fonts"
run mkdir -p "$HOME/.local/bin" "$HOME/.local/share/fonts/halo"
run ln -sfn "$HOME/.config/quickshell/halo/tools/halo.sh" "$HOME/.local/bin/halo"
run ln -sfn "$HOME/.config/hypr/scripts/rice.sh" "$HOME/.local/bin/rice"
run cp "$HOME/.config/quickshell/halo/common/fonts/"*.ttf "$HOME/.local/share/fonts/halo/"
((DRY)) || fc-cache -f >/dev/null 2>&1 || true
command -v xdg-user-dirs-update >/dev/null && run xdg-user-dirs-update
# no user manager (a container, an ssh session without lingering): the units load at the next login anyway
command -v systemctl >/dev/null && { run systemctl --user daemon-reload 2>/dev/null || true; }

echo; echo "== 5. manifest"
if ((DRY)); then echo "  would write $STATE/manifest and install, and ~/.local/share/halo/uninstall.sh"
else
  mkdir -p "$STATE" "$HOME/.local/share/halo"
  printf '%s' "$manifest" > "$MANIFEST.new" && mv "$MANIFEST.new" "$MANIFEST"
  # original= the backup of the first install: what you had before HALO (uninstall.sh puts it back). Backups
  # made by updates hold your edits of HALO's own files, which must not come back once HALO is gone.
  original="$(grep -s '^original=' "$STATE/install" | cut -d= -f2- || true)"
  ((backed && ${#before[@]} == 0)) && [[ -z $original ]] && original="$BACKUP"
  {
    echo "version=$(cat "$REPO/.config/quickshell/halo/VERSION" 2>/dev/null || echo unknown)"
    echo "source=$REPO"
    echo "commit=$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo unknown)"
    echo "date=$(date -Iseconds)"
    echo "original=$original"
  } > "$STATE/install"
  [[ -f "$REPO/uninstall.sh" ]] && install -m 755 "$REPO/uninstall.sh" "$HOME/.local/share/halo/uninstall.sh"
  echo "  ${#now[@]} files listed in ${MANIFEST/#$HOME/\~} (halo update / halo uninstall use it)"
fi

cat <<'EOF'

Done. Log in to Hyprland (choose it in your login screen) and HALO starts.
  Super+H   every keybinding        Super+I   Settings (keys, look, power, sounds…)
  halo status | logs | restart     from a terminal
  halo version | update | report   which HALO this is · get the newest · a bug report to paste
  halo uninstall                   take HALO out again (your backups come back)
EOF
# the optional root steps that apply to this machine, as commands to copy (2026-11-28; the installer itself
# never uses sudo — read each script first, they say what they do at the top)
echo "Optional root steps for this machine (each once, with sudo; README.md → Optional root steps):"
# shellcheck disable=SC2088  # the ~ is for showing, on purpose
H="~/.config"   # shown with ~ so it is short to copy; the shell expands it
echo "  sudo $H/quickshell/halo/boot/install-root.sh            # boot screens and login in HALO's look"
echo "  sudo $H/hypr/scripts/privacy-root-setup.sh              # privacy: DNS shield, camera unplug, ghost hostname"
echo "  sudo $H/hypr/scripts/usb-guard-root-setup.sh            # USB guard while locked"
for h in /sys/class/hwmon/hwmon*; do
    if [[ "$(cat "$h/name" 2>/dev/null)" == hp && -e $h/pwm1_enable ]]; then
        echo "  sudo $H/hypr/scripts/fan-root-setup.sh                  # HP: full-speed fans in game mode / when hot"; break
    fi
done
[[ -d $HOME/.zen ]] && echo "  $H/hypr/zen/install-startpage.sh                         # Zen's new tab = HALO's start page (no sudo)"
ls /sys/class/backlight/* >/dev/null 2>&1 || echo "  echo i2c-dev | sudo tee /etc/modules-load.d/i2c-dev.conf   # desktop: monitor brightness over DDC/CI"
true
