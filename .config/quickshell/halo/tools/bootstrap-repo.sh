#!/usr/bin/env bash
# bootstrap-repo.sh — create the HALO bare repo, same pattern as ~/dotfiles (2026-11-24).
#   ~/halo  = git dir (bare)     $HOME = work tree     untracked files hidden
# Then commits this folder (~/.config/quickshell/halo: docs, mockups, plan) as the first commit.
# Safe to read before running: it refuses to do anything if ~/halo already exists, and it never
# touches ~/dotfiles or any file outside this folder.
set -euo pipefail

REPO="$HOME/halo"
HERE="$(cd "$(dirname "$(readlink -f "$0")")/.." && pwd)"   # …/quickshell/halo
REL="${HERE#"$HOME"/}"

[[ $HERE == "$HOME"/* ]] || { echo "✗ $HERE is not inside \$HOME"; exit 1; }
[[ -e $REPO ]] && { echo "✗ $REPO already exists — nothing done"; exit 1; }
if [[ -d $HOME/dotfiles ]] && git --git-dir="$HOME/dotfiles" --work-tree="$HOME" ls-files --error-unmatch "$REL" >/dev/null 2>&1; then
  echo "✗ $REL is tracked by ~/dotfiles — a path must live in only one repo"; exit 1
fi

halo() { git --git-dir="$REPO" --work-tree="$HOME" "$@"; }

git init --quiet --bare --initial-branch=main "$REPO"
halo config status.showUntrackedFiles no
cd "$HOME"
halo add -- "$REL"
halo commit --quiet -m "halo: design system, mockups, feature map and plan"

echo "✓ bare repo $REPO (work tree \$HOME)"
halo log --oneline -1
cat <<EOF

Suggested alias (add it next to the dotfiles one in ~/.zshrc):
  alias halo='git --git-dir=\$HOME/halo --work-tree=\$HOME'

Next: cd ~/.config/quickshell/halo && claude
EOF
