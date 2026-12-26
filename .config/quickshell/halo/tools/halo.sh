#!/usr/bin/env bash
# halo (2026-11-24): the HALO shell from a terminal — what `rice` does for the old shell, for halo.service.
# Linked as ~/.local/bin/halo since the cut-over (2026-11-25); SUPER+CTRL+ALT+R runs `halo rescue`.
#   halo status            every part: ok | off | failed (and whether the unit runs)
#   halo restart [PART]    the whole shell, or one part (bar, launcher, …). A part restart re-creates it from
#                          the code already loaded: if a .qml changed since the shell loaded, the whole shell
#                          is reloaded instead (2026-11-27: an edit "verified" this way had never run)
#   halo reload            the whole shell, picking up every edit
#   halo logs [ARGS]       the shell's journal
#   halo problems          what went wrong lately, in one place: problems the shell wrote down (Sys.problem,
#                          Proc), failed services, and the shell's warnings of the last hour, grouped
#   halo doctor [-q]       is everything HALO leans on in place? packages, login entries, services, crashes,
#                          configs, links, themes, fonts, disk — each problem with what to do (tools/doctor.sh)
#   halo test screens [ARGS]  every menu on every screen shape, headless: what draws past an edge (tools/test-screens.sh)
#   halo plugin list|new|enable|disable|cost   your own bar modules / desktop widgets (tools/plugins.py)
#   halo theme export|import|list|apply|remove   share a look as one .halotheme file (tools/theme-share.py)
#   halo safe [on|off]     safe mode: only wallpaper, bar, notifications, OSD, launcher
#   halo rescue            restart even after systemd gave up; the rescue screen if it won't stay up
#   halo git ARGS          the ~/halo bare repo (git --git-dir=~/halo --work-tree=~), like `config` for ~/dotfiles
# For people who installed HALO with install.sh (2026-11-30):
#   halo version           HALO's version, where it was installed from, Hyprland and Quickshell
#   halo update [--check]  pull the repo it was installed from and run its install.sh again (files you never
#                          touched are replaced, yours are backed up); --check only says whether there is news
#   halo uninstall [ARGS]  ~/.local/share/halo/uninstall.sh (--dry-run, --yes)
#   halo firstrun          the first-start setup again (keyboard, main key, look, apps, region)
#   halo report [--copy]   a bug report to paste in an issue: versions, machine, status, problems; your user,
#                          host, home and network names are taken out. --copy puts it in the clipboard
set -u
UNIT=halo.service
STATE="$HOME/.local/state/halo"
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
say()  { printf '\e[1m%s\e[0m\n' "$*"; }
die()  { printf '\e[31m%s\e[0m\n' "$*" >&2; exit 1; }
ipc()  { quickshell ipc -c halo call halo "$@" 2>/dev/null; }
cmd="${1:-status}"; shift || true
case "$cmd" in
  status)  systemctl --user is-active -q $UNIT && say "halo.service: running" || say "halo.service: $(systemctl --user is-active $UNIT)"
           [[ -e $STATE/safe-mode ]] && say "safe mode: on"
           out=$(ipc status) && echo "$out" | python3 -c 'import json,sys; [print(f"  {k:<14}{v}") for k,v in json.load(sys.stdin).items()]' ;;
  restart) if [[ -n ${1:-} ]]; then
             stamp="${XDG_RUNTIME_DIR:-/tmp}/halo-loaded"
             changed=$(find "$HERE/.." -name '*.qml' -newer "$stamp" -not -path '*/docs/*' 2>/dev/null | sed "s|^$HERE/../||" | head -5)
             if [[ ! -e $stamp || -n $changed ]]; then
               say "changed since the shell loaded: ${changed//$'\n'/, } — reloading the whole shell"
               systemctl --user restart $UNIT && say "halo.service restarted"
             else ipc restart "$1" || die "the shell is not answering"; fi
           else systemctl --user restart $UNIT && say "halo.service restarted"; fi ;;
  reload)  systemctl --user restart $UNIT && say "halo.service restarted" ;;
  logs)    exec journalctl --user -u $UNIT -n 80 --no-pager "$@" ;;
  problems)
           f="${XDG_RUNTIME_DIR:-/tmp}/halo-problems.log"
           say "written down by the shell (last 25, this session)"
           if [[ -s $f ]]; then tail -n 25 "$f" | awk -F'\t' '{ printf "  %s  %-14s %s%s\n", $1, $2, $3, ($4 != "" ? "  — " $4 : "") }'
           else echo "  nothing"; fi
           say "missing packages (tools/check-deps.sh)"
           deps=$("$HERE/check-deps.sh" 2>&1); echo "${deps:-  none}" | sed 's/^/  /'
           say "failed services"
           failed=$(systemctl --user --failed --no-legend --plain 2>/dev/null | awk '{print "  " $1}')
           echo "${failed:-  none}"
           say "shell warnings, last hour (count · message)"
           journalctl --user -u $UNIT --since "-1h" -o cat --no-pager 2>/dev/null | sed -E 's/\x1b\[[0-9;]*m//g' \
             | grep -E '^\s*(WARN|ERROR|CRIT)' | sed -E 's/^\s+//; s|file://[^ ]*/halo/||' | sort | uniq -c | sort -rn | head -15 \
             | awk '{ $1 = sprintf("  %4d ", $1); print }' | cut -c1-200
           true ;;
  doctor)  exec "$HERE/doctor.sh" "$@" ;;
  test)    case "${1:-}" in
             screens) shift; exec "$HERE/test-screens.sh" "$@" ;;
             *) die "halo test screens [--shapes \"WxH …\"] [--views \"…\"] [--quick] [--out DIR]" ;;
           esac ;;
  theme)   exec python3 "$HERE/theme-share.py" "$@" ;;
  plugin|plugins) exec python3 "$HERE/plugins.py" "$@" ;;
  safe)    case "${1:-}" in
             on)  mkdir -p "$STATE"; touch "$STATE/safe-mode"; systemctl --user restart $UNIT; say "safe mode on (halo safe off to undo)" ;;
             off) rm -f "$STATE/safe-mode"; systemctl --user restart $UNIT; say "safe mode off: all parts" ;;
             *)   [[ -e $STATE/safe-mode ]] && say "safe mode is on (halo safe off)" || say "safe mode is off (halo safe on)" ;;
           esac ;;
  rescue)  systemctl --user reset-failed $UNIT 2>/dev/null
           systemctl --user restart $UNIT; sleep 3
           if systemctl --user is-active -q $UNIT; then say "halo is running"
           else RESCUE_FORCE=1 "$HERE/rescue.sh" $UNIT; die "halo won't start: rescue screen shown"; fi ;;
  git)     exec "$HERE/git-guard.sh" "$HOME/halo" "$@" ;;   # guarded: the work tree is all of ~ (git-guard.sh)
  version) say "HALO $(cat "$HERE/../VERSION" 2>/dev/null || echo '(no VERSION file)')"
           if [[ -s $STATE/install ]]; then
             inst() { grep -s "^$1=" "$STATE/install" | cut -d= -f2-; }
             d="$(inst date)" src="$(inst source)"
             echo "  installed ${d%%T*} from ${src/#$HOME/\~} (commit $(inst commit))"
           elif git --git-dir="$HOME/halo" rev-parse -q HEAD >/dev/null 2>&1; then
             echo "  development copy (~/halo at $(git --git-dir="$HOME/halo" rev-parse --short HEAD))"
           fi
           echo "  Hyprland $(hyprctl version -j 2>/dev/null | jq -r '.tag // .version // "?"' 2>/dev/null || echo '?') · $(quickshell --version 2>/dev/null | head -1 | sed 's/ (.*//' || echo 'Quickshell ?')" ;;
  update)  [[ -s $STATE/install ]] || die "this HALO wasn't installed by install.sh (no ~/.local/state/halo/install): nothing to update from"
           src="$(grep '^source=' "$STATE/install" | cut -d= -f2-)"
           [[ -d $src/.git ]] || die "the repo HALO was installed from (${src/#$HOME/\~}) is gone: git clone it again and run its install.sh"
           [[ -z "$(git -C "$src" status --porcelain --untracked-files=no)" ]] || die "${src/#$HOME/\~} has local changes: commit or stash them, then halo update"
           git -C "$src" fetch -q || die "could not reach the repo's remote (offline?)"
           new=$(git -C "$src" rev-list --count 'HEAD..@{u}' 2>/dev/null) || die "${src/#$HOME/\~} has no upstream branch to update from"
           installed="$(grep '^commit=' "$STATE/install" | cut -d= -f2)"
           if [[ ${1:-} == --check ]]; then
             ((new)) && say "$new new change(s): $(git -C "$src" log -1 --format=%s '@{u}')" || say "HALO is up to date"
             exit 0
           fi
           if ((new)); then
             git -C "$src" merge -q --ff-only '@{u}' || die "the repo can't fast-forward (its history changed): clone it again"
             say "news (CHANGELOG.md):"
             git -C "$src" diff "$installed" HEAD -- CHANGELOG.md 2>/dev/null | grep -E '^\+[^+]' | sed 's/^+/  /' | head -25
           elif [[ "$(git -C "$src" rev-parse --short HEAD)" == "$installed" ]]; then
             say "HALO is up to date ($(cat "$HERE/../VERSION" 2>/dev/null))"; exit 0
           fi
           "$src/install.sh" "$@" || exit
           systemctl --user daemon-reload
           systemctl --user is-active -q $UNIT && systemctl --user restart $UNIT
           [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && hyprctl reload >/dev/null
           say "updated to HALO $(cat "$HERE/../VERSION" 2>/dev/null)$([[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && echo " (shell and Hyprland reloaded)")" ;;
  firstrun) quickshell ipc -c halo call onboard start >/dev/null 2>&1 || die "the shell is not answering" ;;
  uninstall)
           u="$HOME/.local/share/halo/uninstall.sh"
           [[ -x $u ]] || die "no $u: this HALO wasn't installed by install.sh (or predates it: run uninstall.sh from the repo)"
           exec "$u" "$@" ;;
  report)  # one markdown block for an issue; private names out (the same idea as publish.sh's check)
           out="${XDG_CACHE_HOME:-$HOME/.cache}/halo/report.md"; mkdir -p "${out%/*}"
           {
             echo '```'
             "$HERE/halo.sh" version 2>&1
             echo
             echo "system  $(. /etc/os-release; echo "${PRETTY_NAME:-?}") · kernel $(uname -r) · $(LANG=C lscpu | sed -n 's/^Model name: *//p' | head -1)"
             echo "        $(awk '/MemTotal/ {printf "%.0f GB RAM", $2/1048576}' /proc/meminfo) · $(ls /sys/class/power_supply/BAT* >/dev/null 2>&1 && echo laptop || echo desktop)"
             lspci 2>/dev/null | grep -E 'VGA|3D|Display' | sed -E 's/^[^ ]+ [^:]+: /gpu     /'
             hyprctl monitors -j 2>/dev/null | jq -r '.[] | "screen  \(.name) \(.width)x\(.height)@\(.refreshRate|floor) scale \(.scale) · \(.make) \(.model)"' 2>/dev/null
             echo
             "$HERE/halo.sh" status 2>&1
             echo
             "$HERE/halo.sh" problems 2>&1
             echo
             echo "doctor (only what is not fine)"
             "$HERE/doctor.sh" --quiet 2>&1
             echo '```'
           } | sed -E 's/\x1b\[[0-9;]*m//g' > "$out.raw"
           pats=("$HOME" "$USER" "$(hostnamectl hostname 2>/dev/null || hostname)")
           while IFS= read -r n; do [[ ${#n} -ge 4 ]] && pats+=("$n"); done < <(nmcli -t -f NAME connection show 2>/dev/null | grep -vx lo; timeout 3 bluetoothctl devices 2>/dev/null | cut -d' ' -f3-)
           python3 - "$out.raw" "$out" "${pats[@]}" <<'EOF'
import re, sys
src, dst, *pats = sys.argv[1:]
s = open(src).read()
names = {pats[0]: "~"}
if len(pats) > 1: names[pats[1]] = "USER"
if len(pats) > 2: names[pats[2]] = "HOST"
generic = {"arch", "linux", "halo", "root", "user", "localhost", "home"}   # a host called "Arch" names nobody
for p in sorted(set(pats), key=len, reverse=True):      # longest first: $HOME before $USER inside it
    if p and p.lower() not in generic: s = s.replace(p, names.get(p, "NAME"))
s = re.sub(r"\b(?:\d{1,3}\.){3}\d{1,3}\b", "IP", s)
s = re.sub(r"\b(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\b", "MAC", s)
open(dst, "w").write(s)
EOF
           rm -f "$out.raw"
           cat "$out"
           echo
           say "saved: ${out/#$HOME/\~} — read it before you paste it (names, addresses and your home were taken out)"
           if [[ ${1:-} == --copy ]] && command -v wl-copy >/dev/null; then wl-copy < "$out"; say "in the clipboard"; fi ;;
  *)       sed -n '2,27p' "$0"; exit 2 ;;
esac
