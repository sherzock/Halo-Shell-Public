#!/usr/bin/env bash
# git-askpass.sh PROMPT — SSH_ASKPASS / GIT_ASKPASS for the repo viewer (2026-11-17).
# git-backend.py sets it for fetch/pull/push, so the SSH key passphrase (or an HTTPS user/password) is asked
# in the viewer instead of failing for lack of a terminal. Protocol, all in $REPO_ASKPASS_DIR (0700, tmpfs):
#   this script writes request.json {prompt, fifo, secret} and waits on the FIFO;
#   the viewer shows a field and writes the answer into the FIFO (an empty answer = cancel).
# The answer goes to stdout (that is what ssh/git read) and never touches the disk.
set -u
dir="${REPO_ASKPASS_DIR:-}"
[[ -n $dir && -d $dir && -O $dir ]] || exit 1
prompt="${1:-Password:}"
fifo="$dir/answer.$$"
umask 077
mkfifo "$fifo" || exit 1
trap 'rm -f "$fifo" "$dir/request.json"' EXIT
# ssh's yes/no host-key question is not a secret; everything else is
secret=true
[[ $prompt == *"(yes/no"* || $prompt == Username* ]] && secret=false
jq -cn --arg p "$prompt" --arg f "$fifo" --argjson s "$secret" '{prompt: $p, fifo: $f, secret: $s}' > "$dir/request.tmp" \
    && mv "$dir/request.tmp" "$dir/request.json"
# the viewer has 3 minutes; no answer = cancel
ans=""
IFS= read -r -t 180 ans <> "$fifo" || exit 1
[[ -n $ans ]] || exit 1
printf '%s\n' "$ans"
