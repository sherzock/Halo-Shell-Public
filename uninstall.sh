#!/usr/bin/env bash
# uninstall.sh — takes HALO out of your home again (2026-11-30). It never uses sudo.
#
#   ./uninstall.sh             (or `halo uninstall`) asks once, then does it
#   ./uninstall.sh --dry-run   only say what it would do
#   ./uninstall.sh --yes       don't ask
#
# What it does, in order:
#   1. Stops and disables HALO's user services (the shell, idle, privacy watchers, timers…). Your session
#      loses its bar and lock at that moment: run it from a TTY (Ctrl+Alt+F3) or another desktop, or log out
#      right after.
#   2. Every file the installer put in ~ (~/.local/state/halo/manifest) goes away. A file you changed after
#      installing is not deleted: it is moved to ~/halo-uninstalled-DATE/ (same path), with your settings.json.
#   3. `halo`, `rice` and HALO's fonts leave ~/.local.
#   4. What the installer had backed up (~/halo-backup-DATE/: your old hyprland.conf, configs HALO replaced)
#      is put back where it was, unless something is there now.
#   5. Prints the root steps to undo, for the ones you ran (each with --remove, by you, with sudo).
# Your wallpapers (~/Backgrounds), screenshots and the packages stay. Without a manifest (HALO installed
# before 2026-11-30), run it from the downloaded repo: it uses the repo's file list instead.
set -euo pipefail

DRY=0 YES=0
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --yes|-y) YES=1 ;;
    -h|--help) sed -n '2,20p' "$0"; exit 0 ;;
    *) echo "unknown option: $a (see --help)" >&2; exit 2 ;;
  esac
done
run() { if ((DRY)); then printf '  would: %s\n' "$*"; else "$@"; fi }
STATE="$HOME/.local/state/halo"
MANIFEST="$STATE/manifest"
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
OUT="$HOME/halo-uninstalled-$(date +%Y%m%d-%H%M%S)"
# as install.sh: a link counts by where it points (2026-12-03)
sum() { if [[ -L $1 ]]; then printf 'link:%s' "$(readlink "$1")" | sha256sum | cut -d' ' -f1; else sha256sum "$1" 2>/dev/null | cut -d' ' -f1; fi; }
SRC="$(grep -s '^source=' "$STATE/install" | cut -d= -f2- || true)"   # the repo it was installed from
[[ -f $HERE/install.sh ]] && SRC="$HERE"

# ---- what HALO put here: path → checksum when installed ----
declare -A files=()
if [[ -s $MANIFEST ]]; then
  while read -r h p; do files["$p"]="$h"; done < "$MANIFEST"
elif git -C "$HERE" rev-parse --git-dir >/dev/null 2>&1 && [[ -f $HERE/install.sh ]]; then
  echo "(no manifest: using this repo's file list; a file that differs from the repo counts as yours)"
  while IFS= read -r -d '' f; do
    case "$f" in README.md|install.sh|uninstall.sh|try.sh|LICENSE|CHANGELOG.md|SECURITY.md|.gitignore|.gitattributes|.github/*) continue ;; esac
    files["$f"]="$(sum "$HERE/$f")"
  done < <(git -C "$HERE" ls-files -z)
else
  echo "No ~/.local/state/halo/manifest and not run from the HALO repo: nothing tells me which files are HALO's." >&2
  echo "Run it from the repo you installed from (git clone it again if it is gone)." >&2
  exit 1
fi
((${#files[@]})) || { echo "the manifest is empty: nothing to do"; exit 0; }

units=()
for f in "${!files[@]}"; do
  [[ $f == .config/systemd/user/* ]] || continue
  u="${f##*/}"
  [[ $u == *@.service ]] && continue           # templates: their instances stop with what uses them
  [[ $u == *.service || $u == *.timer ]] && units+=("$u")
done

echo "This takes HALO out of ~ (${#files[@]} files, ${#units[@]} services). Files you edited go to"
echo "${OUT/#$HOME/\~}/; what the installer backed up comes back."
if ((!DRY && !YES)); then
  [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && echo "You are inside Hyprland: the bar and lock stop now; log out right after."
  read -r -p "Go on? [y/N] " ok
  [[ $ok == [yYsS]* ]] || { echo "nothing done"; exit 0; }
fi

echo; echo "== 1. services"
if ((${#units[@]})) && command -v systemctl >/dev/null; then
  run systemctl --user disable --now "${units[@]}" 2>/dev/null || true
  run systemctl --user reset-failed 2>/dev/null || true
  echo "  stopped: ${units[*]}"
fi

echo; echo "== 2. files"
gone=0 kept=0
keep() {   # keep PATH-FROM-HOME: the user's copy goes to $OUT
  run mkdir -p "$OUT/$(dirname "$1")"
  run mv "$HOME/$1" "$OUT/$1"
  kept=$((kept + 1))
}
for f in "${!files[@]}"; do
  [[ -e "$HOME/$f" || -L "$HOME/$f" ]] || continue
  if [[ "$(sum "$HOME/$f")" == "${files[$f]}" ]]; then run rm -f "$HOME/$f"; gone=$((gone + 1))
  else keep "$f"; echo "  yours (edited): ~/$f"; fi
done
[[ -e $HOME/.config/hypr/settings.json ]] && keep ".config/hypr/settings.json"
# the folders HALO's files leave empty (never a folder that still holds something)
if ((!DRY)); then
  for f in "${!files[@]}"; do rmdir -p --ignore-fail-on-non-empty "$(dirname "$HOME/$f")" 2>/dev/null || true; done
fi
echo "  $gone removed, $kept kept in ${OUT/#$HOME/\~}"

echo; echo "== 3. commands and fonts"
for l in "$HOME/.local/bin/halo" "$HOME/.local/bin/rice"; do
  [[ -L $l && "$(readlink "$l")" == "$HOME/.config/"* ]] && run rm -f "$l"
done
[[ -d $HOME/.local/share/fonts/halo ]] && run rm -rf "$HOME/.local/share/fonts/halo"
# the plugins HALO installed are links into it (2026-12-03): they go; plugins you wrote stay in ~/.config/halo/plugins
for l in "$HOME/.config/halo/plugins"/*; do
  [[ -L $l && "$(readlink "$l")" == "$HOME/.config/quickshell/halo/plugins/"* ]] && run rm -f "$l"
done
run rm -f "$HOME/.config/hypr/plugins.lua"
((DRY)) || fc-cache -f >/dev/null 2>&1 || true
command -v systemctl >/dev/null && run systemctl --user daemon-reload

echo; echo "== 4. your old files back"
# only the first install's backup: what was there before HALO (later ones are your edits of HALO's files)
if [[ -s $STATE/install ]]; then orig="$(grep -s '^original=' "$STATE/install" | cut -d= -f2- || true)"
else orig="$(ls -d "$HOME"/halo-backup-* 2>/dev/null | head -1 || true)"; fi
back=0
if [[ -n $orig && -d $orig ]]; then
  b="$orig"
  while IFS= read -r -d '' f; do
    rel="${f#"$b"/}"
    if [[ -e "$HOME/$rel" ]]; then echo "  not restored (something is there now): ~/$rel"; continue; fi
    run mkdir -p "$HOME/$(dirname "$rel")"
    run cp -a "$f" "$HOME/$rel"
    back=$((back + 1))
  done < <(find "$b" -type f -print0)
  echo "  from ${b/#$HOME/\~} (kept: delete it once you're happy)"
fi
echo "  $back files restored"
ls -d "$HOME"/halo-backup-* >/dev/null 2>&1 && echo "  the ~/halo-backup-* folders stay (updates kept your edits of HALO's files there)"

((DRY)) || rm -rf "$STATE" "$HOME/.cache/halo" "$HOME/.local/share/halo"

echo; echo "== 5. root steps"
roots=0
root() { if [[ -e $1 ]]; then echo "  $2"; roots=1; fi; }
# the scripts are gone from ~ now: these run from the repo you installed from (or a fresh clone)
src="$SRC"; [[ -n $src && -f $src/install.sh ]] || src="<the HALO repo>"
root /etc/sudoers.d/halo-boot      "sudo $src/.config/quickshell/halo/boot/install-root.sh --remove   (the boot themes stay until you pick others)"
root /etc/sudoers.d/hypr-privacy   "sudo $src/.config/hypr/scripts/privacy-root-setup.sh --remove"
root /etc/sudoers.d/hypr-usb-guard "sudo $src/.config/hypr/scripts/usb-guard-root-setup.sh --remove"
root /etc/sudoers.d/halo-fan       "sudo $src/.config/hypr/scripts/fan-root-setup.sh --remove"
((roots)) || echo "  none were installed"
echo
echo "Done. Log out: next time, pick another session in your login screen (or Hyprland's own config)."
