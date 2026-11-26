#!/usr/bin/env bash
# rice — one command for the whole rice (2026-11-15). Linked as ~/.local/bin/rice; zsh completion in
# ~/.config/hypr/zsh/_rice. Wraps the scripts in this folder; the update/rollback part is its own.
#
# Updates: `rice update` = Arch news since the last update → Timeshift restore point + package list →
# yay -Syu → .pacnew check, shell restart if Quickshell changed, rice-doctor. Every update keeps its
# package diff in ~/.local/state/rice/updates/<id>/, so `rice rollback` can put back the exact previous
# versions from the pacman / yay caches (and points at the Timeshift snapshot for a full restore).
set -uo pipefail
HERE="$(dirname "$(readlink -f "$0")")"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/rice"
UPD="$STATE/updates"
PKGCACHE=/var/cache/pacman/pkg
YAYCACHE="$HOME/.cache/yay"

if [[ -t 1 ]]; then B=$'\e[1m'; D=$'\e[2m'; R=$'\e[31m'; G=$'\e[32m'; Y=$'\e[33m'; N=$'\e[0m'; else B='' D='' R='' G='' Y='' N=''; fi
say()  { printf '%s\n' "$*"; }
head_() { printf '\n%s%s%s\n' "$B" "$*" "$N"; }
warn() { printf '%s!%s %s\n' "$Y" "$N" "$*"; }
die()  { printf '%s✗%s %s\n' "$R" "$N" "$*" >&2; exit 1; }
ask()  { local a; read -r -p "$1 [y/N] " a; [[ $a == [yYsS]* ]]; }
ipc()  { quickshell ipc -c halo call "$@" 2>/dev/null; }

usage() {
  cat <<EOF
${B}rice${N} — manage the sxe rice

  ${B}rice${N}                             overview: health, shell parts, pending updates, last update
  ${B}rice doctor${N} [fix|qml|json]       health report (fix = restart what is down)
  ${B}rice check${N} [--all|FILES]         commit gate: syntax + design lint (staged files by default)
  ${B}rice status${N}                      shell parts (→ halo status)
  ${B}rice restart${N} [PART]              restart the whole shell, or re-create one part
  ${B}rice logs${N} [-f]                   shell log (→ halo logs, halo.service)
  ${B}rice theme${N} [dark|light]          HALO dark / light (shell + apps); no name = list
  ${B}rice update${N} [--no-snapshot]      safe system update (news, restore point, yay -Syu, checks)
  ${B}rice rollback${N} [--dry-run] [ID]   put back the package versions from before an update
  ${B}rice history${N}                     past updates and what they changed
  ${B}rice safe${N} [on|off]                 safe mode: only bar, notifications, launcher, OSD
  ${B}rice rescue${N}                        restart the shell even after a crash loop (Super+Ctrl+Alt+R)
  ${B}rice docs${N}                        regenerate docs/keys.md from the live keybinds
  ${B}rice shots${N} | ${B}sheet${N} | ${B}video${N}       README captures / panel contact sheet / demo video
  ${B}rice sheet${N} --baseline|--compare  visual regression check of every panel
  ${B}rice motion${N} [SCENARIOS] [--keep]  record the panels' animations, flag jumps/stalls/pops
  ${B}rice soak${N} [HOURS] | --report | --stop   long-uptime test (memory, CPU, Hyprland desyncs)
EOF
}

# ---------------------------------------------------------------- overview
overview() {
  head_ "rice"
  "$HERE/rice-doctor.sh" | sed 's/^/  /'
  local last; last=$(ls -1 "$UPD" 2>/dev/null | tail -1)
  local u; u=$("$HOME/.config/waybar/scripts/settings-backend.sh" updates 2>/dev/null)
  printf '  updates    %s\n' "$(jq -r '"\(.repo) repo · \(.aur) AUR"' <<<"${u:-{\}}" 2>/dev/null || echo '?')"
  printf '  last upd.  %s\n' "${last:-never (with rice update)}"
  local prod slug; prod=$(cat /sys/class/dmi/id/product_name 2>/dev/null)
  slug=$(tr '[:upper:]' '[:lower:]' <<<"$prod" | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//')
  if [[ -f $HOME/.config/hypr/hosts/$slug.lua ]]; then printf '  machine    %s (hosts/%s.lua)\n' "$prod" "$slug"
  else printf '  machine    %s (hosts/default.lua; own profile: hosts/%s.lua)\n' "$prod" "$slug"; fi
}

# ---------------------------------------------------------------- theme
theme() {
  local cur; cur=$(cat "$HOME/.config/hypr/.current_theme" 2>/dev/null)
  if [[ -z ${1:-} ]]; then
    for t in dark light; do [[ $t == "$cur" ]] && say "* $t" || say "  $t"; done
    return
  fi
  # HALO (2026-11-25): dark / light = HALO's palettes (the shell + the apps); wallpaper colours: theme centre
  [[ $1 =~ ^(dark|light)$ ]] || die "unknown theme: $1 (dark, light; colours from the wallpaper: SUPER+SHIFT+T)"
  quickshell ipc -c halo call halo theme "$1" >/dev/null 2>&1
  "$HOME/.config/quickshell/halo/tools/apply-theme.sh" "$1"
}

# ---------------------------------------------------------------- update
# Arch news newer than the last rice update (or the last 30 days): manual-intervention notices live here
news() {
  local since="$1" xml
  xml=$(curl -fsSL -m 8 https://archlinux.org/feeds/news/ 2>/dev/null) || { warn "could not fetch Arch news"; return 0; }
  python3 -I -c '
import sys, email.utils, xml.etree.ElementTree as ET
since = float(sys.argv[1])
for it in ET.fromstring(sys.stdin.read()).iter("item"):
    t = email.utils.parsedate_to_datetime(it.findtext("pubDate")).timestamp()
    if t > since:
        print(email.utils.parsedate_to_datetime(it.findtext("pubDate")).strftime("%Y-%m-%d"), "·", it.findtext("title"), "·", it.findtext("link"))
' "$since" <<<"$xml"
}

update() {
  local snap=1
  [[ ${1:-} == --no-snapshot ]] && snap=0
  mkdir -p "$UPD"
  local id; id=$(date +%Y%m%d-%H%M%S)
  local dir="$UPD/$id"

  head_ "1/5  Pending"
  local repo aur
  repo=$(checkupdates 2>/dev/null); aur=$( { yay -Qua 2>/dev/null || true; } )
  if [[ -z $repo && -z $aur ]]; then say "  ${G}✓${N} up to date"; return 0; fi
  [[ -n $repo ]] && printf '%s\n' "$repo" | sed 's/^/  /'
  [[ -n $aur ]] && printf '%s\n' "$aur" | sed 's/^/  AUR /'
  say "  ${D}$(grep -c . <<<"$repo") repo · $(grep -c . <<<"$aur") AUR${N}"

  head_ "2/5  Arch news"
  local since; since=$(stat -c %Y "$STATE/last-update" 2>/dev/null || echo $(( $(date +%s) - 30*86400 )))
  local n; n=$(news "$since")
  if [[ -n $n ]]; then
    printf '%s\n' "$n" | sed "s/^/  $Y/; s/$/$N/"
    say "  ${D}Read these first if any of them is about a package above (manual intervention).${N}"
    ask "  Continue?" || { say "  stopped"; return 1; }
  else
    say "  ${G}✓${N} nothing new since the last update"
  fi

  head_ "3/5  Restore point"
  mkdir -p "$dir"
  pacman -Q > "$dir/before.txt"
  git --git-dir="$HOME/dotfiles" rev-parse --short HEAD > "$dir/dotfiles" 2>/dev/null
  printf '%s\n%s\n' "$repo" "$aur" | grep . > "$dir/pending.txt"
  say "  package list saved (${D}$dir${N})"
  if (( snap )) && command -v timeshift >/dev/null; then
    say "  Timeshift snapshot (sudo; the first one copies the whole system and takes a while)…"
    sudo -v || return 1   # password prompt here, not hidden in the log below
    sudo timeshift --create --comments "rice update $id" --tags O 2>&1 | tee "$dir/timeshift.log" | sed 's/^/    /'
    if [[ ${PIPESTATUS[0]} -eq 0 ]]; then
      grep -oE "Tagged snapshot '[^']+'" "$dir/timeshift.log" | head -1 | sed "s/Tagged snapshot //; s/'//g" > "$dir/snapshot"
      say "  ${G}✓${N} snapshot $(cat "$dir/snapshot" 2>/dev/null)"
    else
      warn "Timeshift failed (see $dir/timeshift.log)"
      ask "  Update without a snapshot? (packages can still be rolled back)" || return 1
    fi
  else
    say "  ${D}no Timeshift snapshot (--no-snapshot)${N}"
  fi

  head_ "4/5  Upgrade"
  local t0; t0=$(date +%s)
  yay -Syu
  local rc=$?
  pacman -Q > "$dir/after.txt"
  # name old new (new "-" = removed, old "-" = newly installed)
  LC_ALL=C join -a1 -a2 -e - -o 0,1.2,2.2 <(LC_ALL=C sort "$dir/before.txt") <(LC_ALL=C sort "$dir/after.txt") \
    | awk '$2 != $3' > "$dir/changes.txt"
  [[ -s $dir/changes.txt ]] || { rm -rf "$dir"; say "  nothing changed"; return $rc; }
  touch "$STATE/last-update"

  head_ "5/5  After"
  say "  $(wc -l < "$dir/changes.txt") packages changed"
  local pac; pac=$(find /etc -name '*.pacnew' -newermt "@$t0" 2>/dev/null)
  [[ -n $pac ]] && { warn "new .pacnew files (merge them: sudo pacdiff):"; printf '    %s\n' $pac; }
  # the shell's own stack: Quickshell and Qt are used as soon as the shell restarts, so the animations are
  # checked right away (rice motion, ~1 min, hands off). Hyprland/Mesa/NVIDIA only after a relog: there
  # the warning below says to run it then.
  local shellpk; shellpk=$(grep -oE '^(quickshell(-git)?|qt6-[a-z0-9-]+) ' "$dir/changes.txt" | tr -d ' ' | tr '\n' ' ')
  if [[ -n $shellpk ]]; then
    say "  shell stack changed ($shellpk): restarting the shell"
    systemctl --user restart halo.service; sleep 3
    if ask "  Check the animations now? (rice motion, about a minute, hands off)"; then
      "$HERE/rice-motion.py" 2>&1 | grep -v -e rawvideo -e '^recording' -e '^analysing' | sed 's/^/  /'
      case ${PIPESTATUS[0]} in
        0) ;;
        3) warn "the motion check was disturbed; run ${B}rice motion${N} again" ;;
        *) warn "animations changed after the update (strips above); ${B}rice rollback $id${N} undoes it" ;;
      esac
    fi
  fi
  local relog; relog=$(grep -oE '^(hyprland|aquamarine|hyprutils|hyprlang|mesa|nvidia[a-z0-9-]*|xdg-desktop-portal-hyprland|qt6-base|wayland) ' "$dir/changes.txt" | tr -d ' ' | tr '\n' ' ')
  [[ -n $relog ]] && warn "log out and back in to use the new: $relog — then check the animations: ${B}rice motion${N}"
  [[ -d /usr/lib/modules/$(uname -r) ]] || warn "new kernel installed: reboot"
  "$HERE/rice-doctor.sh" | sed 's/^/  /' || {
    warn "health check failed after the update"
    say "  ${B}rice doctor fix${N} restarts what is down; ${B}rice rollback $id${N} undoes the update"
  }
  return $rc
}

# ---------------------------------------------------------------- history / rollback
history_() {
  [[ -d $UPD ]] && [[ -n $(ls -A "$UPD") ]] || { say "no updates recorded yet (they are, from the first rice update)"; return; }
  for d in "$UPD"/*/; do
    local id; id=$(basename "$d")
    local n; n=$(wc -l < "$d/changes.txt" 2>/dev/null || echo 0)
    local s; s=$(cat "$d/snapshot" 2>/dev/null)
    printf '%s%s%s  %3s packages%s%s\n' "$B" "$id" "$N" "$n" "${s:+  · snapshot $s}" "$([[ -f $d/rolled-back ]] && echo '  · rolled back')"
    head -5 "$d/changes.txt" 2>/dev/null | awk '{printf "    %-28s %s → %s\n", $1, $2, $3}'
    (( n > 5 )) && say "    ${D}… $((n-5)) more${N}"
  done
}

# file in the pacman or yay cache for NAME at VERSION (epoch colon kept, as pacman names them)
cached() {
  local f
  for f in "$PKGCACHE/$1-$2-"*.pkg.tar.zst "$YAYCACHE/$1/$1-$2-"*.pkg.tar.zst; do
    [[ -f $f ]] && { echo "$f"; return 0; }
  done
  return 1
}

rollback() {
  local dry=0; [[ ${1:-} == --dry-run ]] && { dry=1; shift; }
  local id="${1:-$(ls -1 "$UPD" 2>/dev/null | tail -1)}"
  local dir="$UPD/$id"
  [[ -n $id && -f $dir/changes.txt ]] || die "no recorded update${1:+ $1} (see: rice history)"
  head_ "Rollback of $id"
  local files=() missing=() added=() name old f
  while read -r name old _; do
    if [[ $old == - ]]; then added+=("$name"); continue; fi
    if f=$(cached "$name" "$old"); then files+=("$f"); else missing+=("$name $old"); fi
  done < "$dir/changes.txt"
  say "  ${#files[@]} to put back from the cache"
  (( ${#added[@]} )) && say "  ${D}installed by that update, left alone (remove by hand if you want): ${added[*]}${N}"
  if (( ${#missing[@]} )); then
    warn "${#missing[@]} old versions are not in the cache: ${missing[*]}"
    local s; s=$(cat "$dir/snapshot" 2>/dev/null)
    [[ -n $s ]] && say "  full restore instead: ${B}sudo timeshift --restore --snapshot '$s'${N}"
  fi
  (( ${#files[@]} )) || return 1
  if (( dry )); then printf '  sudo pacman -U'; printf ' %q' "${files[@]}"; echo; return 0; fi
  ask "  Downgrade ${#files[@]} packages now?" || return 1
  sudo pacman -U "${files[@]}" && touch "$dir/rolled-back" && say "  ${G}✓${N} done; log out and back in (or reboot for the kernel)"
}

# ---------------------------------------------------------------- dispatch
cmd="${1:-}"; shift 2>/dev/null || true
case "$cmd" in
  "")              overview ;;
  help|-h|--help)  usage ;;
  doctor)          exec "$HERE/rice-doctor.sh" "$@" ;;
  check)           exec "$HERE/rice-check.sh" "$@" ;;
  # HALO (2026-11-25, cut-over): the shell is halo.service now — these go to its own command (halo/tools/halo.sh)
  status|restart|logs|rescue|safe) exec "$HOME/.config/quickshell/halo/tools/halo.sh" "$cmd" "$@" ;;
  theme)           theme "$@" ;;
  update)          update "$@" ;;
  rollback)        rollback "$@" ;;
  history)         history_ ;;
  docs)            exec "$HERE/make-docs.sh" "$@" ;;
  shots)           exec "$HERE/rice-shots.sh" "$@" ;;
  sheet)           exec "$HERE/rice-sheet.sh" "$@" ;;
  video)           exec "$HERE/rice-video.sh" "$@" ;;
  soak)            exec "$HERE/rice-soak.sh" "$@" ;;
  motion)          exec "$HERE/rice-motion.py" "$@" ;;
  *)               usage; exit 2 ;;
esac
