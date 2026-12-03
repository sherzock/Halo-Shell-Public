#!/usr/bin/env bash
# rice-check.sh — commit gate for the dotfiles (2026-11-14).
#   rice-check.sh            → check the staged files (the pre-commit hook of ~/halo and ~/dotfiles runs this)
#   rice-check.sh --all      → check every tracked file (GitHub Actions runs this on the checkout)
#   rice-check.sh FILE...    → check just those files
#   rice-check.sh install    → link the hook into ~/dotfiles and ~/halo (hooks/pre-commit)
# Skip once with `config commit --no-verify` (or RICE_CHECK=0).
#
# Checks (only real errors block; style lives in design-lint):
#   qml     syntax (Qt6 qmllint, [syntax] only: the /usr/bin/qmllint is another tool)
#   lua     luac5.4 -p      sh   bash -n + shellcheck -S error (if installed)
#   python  py_compile      json jq empty
#   design  design-lint.py --check when a quickshell .qml is involved
set -uo pipefail
ROOT="${RICE_ROOT:-$HOME}"            # CI: the checkout
SELF="$(readlink -f "$0")"
# the repo: a CI checkout, else the bare repo whose hook runs this (git exports GIT_DIR to hooks: ~/dotfiles
# or ~/halo since the HALO cut-over, 2026-11-25), else — run by hand — both bare repos (2026-11-30: it used to
# fall back to ~/dotfiles alone, so a hand-run --all never looked at HALO's files)
git_() {
  if [[ -d $ROOT/.git ]]; then git -C "$ROOT" "$@"; return; fi
  if [[ -n ${GIT_DIR:-} ]]; then git --git-dir="$GIT_DIR" --work-tree="$HOME" "$@"; return; fi
  local r; for r in "$HOME/halo" "$HOME/dotfiles"; do
    [[ -d $r ]] && git --git-dir="$r" --work-tree="$HOME" "$@"
  done | sort -u
}

if [[ ${1:-} == install ]]; then
  for r in "$HOME/dotfiles" "$HOME/halo"; do
    [[ -d $r/hooks ]] && ln -sf "$SELF" "$r/hooks/pre-commit" && echo "hook → $r/hooks/pre-commit"
  done
  exit 0
fi
[[ ${RICE_CHECK:-1} == 0 ]] && exit 0
cd "$ROOT" || exit 1                  # git paths are relative to the work tree root

if [[ ${1:-} == --all ]]; then
  mapfile -t files < <(git_ ls-files)
elif [[ $# -gt 0 ]]; then
  files=(); for a in "$@"; do [[ $a == /* ]] || a="$OLDPWD/$a"; a="$(readlink -f "$a")"; files+=("${a#"$ROOT"/}"); done
else
  mapfile -t files < <(git_ diff --cached --name-only --diff-filter=ACMR)
fi

QMLLINT=""
for q in /usr/lib/qt6/bin/qmllint /usr/lib/x86_64-linux-gnu/qt6/bin/qmllint; do [[ -x $q ]] && { QMLLINT=$q; break; }; done
LUAC="$(command -v luac5.4 || command -v luac || true)"
SC="$(command -v shellcheck || true)"
# vendored / generated / not ours
skip() { [[ $1 =~ /sddm/silent|/nvim/lazy-lock|/texstudio/|/torbrowser/|/netlify/|\.github/assets/ ]]; }

fail=0; n=0; qml=(); out=""
err() { out+="  $1"$'\n'; fail=1; }
for f in "${files[@]}"; do
  [[ -f $f ]] || continue
  skip "$f" && continue
  case "$f" in
    *.qml)  qml+=("$f") ;;
    *.lua)  n=$((n+1)); [[ -n $LUAC ]] && { m=$("$LUAC" -p "$f" 2>&1) || err "lua     $m"; } ;;
    *.py)   n=$((n+1)); m=$(python3 -c 'import ast,sys; ast.parse(open(sys.argv[1]).read(), sys.argv[1])' "$f" 2>&1) || err "python  $f: ${m##*$'\n'}" ;;
    *.json) n=$((n+1)); m=$(jq empty "$f" 2>&1) || { err "json    $f: $m"; continue; }
            case "$f" in   # settings.json against its schema (2026-11-16)
              */.config/hypr/settings.json|*/.config/hypr/settings.schema.json)
                m=$(python3 "$ROOT/.config/hypr/scripts/settings-schema.py" validate "$ROOT/.config/hypr/settings.json" 2>&1 | grep '^error') \
                  && err "settings ${m//$'\n'/$'\n'          }" ;;
            esac ;;
    *.sh|*/system-sleep/*)
            n=$((n+1)); head -1 "$f" | grep -q zsh && continue
            m=$(bash -n "$f" 2>&1) || { err "sh      $m"; continue; }
            if [[ -n $SC ]]; then m=$("$SC" -S error -f gcc "$f" 2>&1) || err "sh      ${m//$'\n'/$'\n'          }"; fi ;;
  esac
done

if [[ ${#qml[@]} -gt 0 ]]; then
  n=$((n+${#qml[@]}))
  if [[ -n $QMLLINT ]]; then
    m=$(printf '%s\0' "${qml[@]}" | xargs -0 -P8 -n8 "$QMLLINT" 2>&1 | grep -F '[syntax]' | sed "s|^Warning: ||; s|$ROOT/||; s| \[syntax\]||")
    [[ -n $m ]] && err "qml     ${m//$'\n'/$'\n'          }"
  else
    echo "rice-check: no Qt6 qmllint, QML syntax not checked" >&2
  fi
  # design-lint only when a checked .qml lives outside halo/ (HALO has its own tokens; 2026-12-03: an untracked
  # folder of your own in ~/.config/quickshell must not block a HALO commit)
  if printf '%s\n' "${qml[@]}" | grep -q '/\.config/quickshell/' && printf '%s\n' "${qml[@]}" | grep '/\.config/quickshell/' | grep -vq '/quickshell/halo/'; then
    m=$(QS_ROOT="$ROOT/.config/quickshell" python3 "$ROOT/.config/hypr/scripts/design-lint.py" --check 2>&1) \
      || err "design  ${m//$'\n'/$'\n'          }"
  fi
fi

if [[ $fail -ne 0 ]]; then
  printf 'rice-check: commit blocked\n%s' "$out" >&2
  [[ -z ${GITHUB_ACTIONS:-} ]] && echo "  (fix it, or skip once with --no-verify)" >&2
  exit 1
fi
echo "rice-check: $n files OK$([[ -z $SC ]] && echo " (shellcheck not installed: bash -n only)")"
