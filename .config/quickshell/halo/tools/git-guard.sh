#!/usr/bin/env bash
# git-guard.sh GIT_DIR ARGS… (2026-11-25): git for the bare repos whose work tree is ALL of $HOME (~/halo via
# `halo git`, ~/dotfiles via the `config` alias in ~/.zshrc). In those, the "work tree" is the live desktop
# and everything else in ~, so a few ordinary git commands are disasters. Refused, with what to do instead:
#   clean …                      deletes every untracked file in ~ (documents, downloads …)
#   reset --hard / --merge       rewrites the live config to another commit
#   checkout REV  ·  switch …    moves HEAD and rewrites the live config (a new branch at HEAD is fine:
#                                checkout -b NAME / switch -c NAME without a start point)
#   checkout -- PATH, checkout REV -- PATH, restore …: allowed (targeted, the files you name)
#   rm PATH (without --cached)   deletes the real file from disk
#   stash -u / -a                sweeps every untracked file in ~ into the stash
# HALO_GIT_FORCE=1 runs it anyway. Everything else goes straight to git.
set -uo pipefail
GD="$1"; shift
real() { exec git --git-dir="$GD" --work-tree="$HOME" "$@"; }
[[ ${HALO_GIT_FORCE:-} == 1 ]] && real "$@"

refuse() {
    printf '\033[1;31mgit-guard:\033[0m %s\n  %s\n  (the work tree of %s is all of ~; HALO_GIT_FORCE=1 to do it anyway)\n' \
        "$1" "$2" "$(basename "$GD")" >&2
    exit 1
}

# the subcommand: skip git's own global options (-c k=v, -C dir, --no-pager …)
args=("$@"); i=0
while (( i < ${#args[@]} )); do
    case ${args[i]} in
        -c|-C) i=$((i + 2)) ;;
        -*)    i=$((i + 1)) ;;
        *)     break ;;
    esac
done
cmd=${args[i]:-}; rest=("${args[@]:i+1}")
has() { local x; for x in "${rest[@]}"; do [[ $x == "$1" ]] && return 0; done; return 1; }
positional() { local x out=(); for x in "${rest[@]}"; do [[ $x == "--" ]] && break; [[ $x == -* ]] || out+=("$x"); done; echo "${#out[@]}"; }

case $cmd in
    clean)
        refuse "clean would delete every untracked file in your home." \
               "To drop changes to tracked files: restore PATH (or checkout -- PATH)." ;;
    reset)
        { has --hard || has --merge; } && refuse "reset --hard rewrites your live config to that commit." \
               "Undo commits but keep the files: reset --soft / --mixed. Back to a point in time: reset --keep REV." ;;
    switch)
        if { has -c || has -C || has --create || has --force-create; } && [[ $(positional) -le 1 ]]; then :;
        else refuse "switching moves HEAD and rewrites your live config." \
                    "A new branch here: switch -c NAME. To look at an old version: show REV:PATH, or the repo viewer."; fi ;;
    checkout)
        if has --; then :                                             # checkout [REV] -- PATH: targeted
        elif { has -b || has -B; } && [[ $(positional) -le 1 ]]; then :     # new branch at HEAD
        else
            # a bare `checkout X` is a path restore only when X is a tracked path and not a revision
            p=(); for x in "${rest[@]}"; do [[ $x == -* ]] || p+=("$x"); done
            ok=1
            for x in "${p[@]}"; do
                git --git-dir="$GD" --work-tree="$HOME" rev-parse -q --verify "$x^{commit}" >/dev/null 2>&1 && ok=0
            done
            (( ${#p[@]} == 0 )) && ok=0
            (( ok )) || refuse "checkout of a branch or commit rewrites your live config." \
                               "Restore files: checkout REV -- PATH. A new branch here: checkout -b NAME."
        fi ;;
    rm)
        has --cached || refuse "rm without --cached deletes the real file from disk." \
                               "Stop tracking it and keep the file: rm --cached PATH." ;;
    stash)
        { has -u || has --include-untracked || has -a || has --all; } && \
            refuse "stash -u would sweep every untracked file in your home into the stash." \
                   "Stash only tracked changes: stash push (without -u)." ;;
esac
real "$@"
