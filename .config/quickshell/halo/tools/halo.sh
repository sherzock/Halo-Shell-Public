#!/usr/bin/env bash
# halo (2026-11-24): the HALO shell from a terminal — what `rice` does for the old shell, for halo.service.
# Linked as ~/.local/bin/halo since the cut-over (2026-11-25); SUPER+CTRL+ALT+R runs `halo rescue`.
#   halo status            every part: ok | off | failed (and whether the unit runs)
#   halo restart [PART]    the whole shell, or one part (bar, launcher, …)
#   halo logs [ARGS]       the shell's journal
#   halo safe [on|off]     safe mode: only wallpaper, bar, notifications, OSD, launcher
#   halo rescue            restart even after systemd gave up; the rescue screen if it won't stay up
#   halo try               stop the old shell and run halo.service (rice.service comes back with `halo back`)
#   halo back              back to the old shell (rice.service), while it exists
#   halo git ARGS          the ~/halo bare repo (git --git-dir=~/halo --work-tree=~), like `config` for ~/dotfiles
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
  restart) if [[ -n ${1:-} ]]; then ipc restart "$1" || die "the shell is not answering"
           else systemctl --user restart $UNIT && say "halo.service restarted"; fi ;;
  logs)    exec journalctl --user -u $UNIT -n 80 --no-pager "$@" ;;
  safe)    case "${1:-}" in
             on)  mkdir -p "$STATE"; touch "$STATE/safe-mode"; systemctl --user restart $UNIT; say "safe mode on (halo safe off to undo)" ;;
             off) rm -f "$STATE/safe-mode"; systemctl --user restart $UNIT; say "safe mode off: all parts" ;;
             *)   [[ -e $STATE/safe-mode ]] && say "safe mode is on (halo safe off)" || say "safe mode is off (halo safe on)" ;;
           esac ;;
  rescue)  systemctl --user reset-failed $UNIT 2>/dev/null
           systemctl --user restart $UNIT; sleep 3
           if systemctl --user is-active -q $UNIT; then say "halo is running"
           else RESCUE_FORCE=1 "$HERE/rescue.sh" $UNIT; die "halo won't start: rescue screen shown"; fi ;;
  try)     systemctl --user start $UNIT && say "halo.service started (rice.service stopped) · halo back to return" ;;
  back)    systemctl --user cat rice.service >/dev/null 2>&1 || die "the old shell (rice.service) is gone"
           systemctl --user start rice.service && say "rice.service started (halo.service stopped)" ;;
  git)     exec "$HERE/git-guard.sh" "$HOME/halo" "$@" ;;   # guarded: the work tree is all of ~ (git-guard.sh)
  *)       sed -n '2,13p' "$0"; exit 2 ;;
esac
