#!/usr/bin/env bash
# steam-name.sh APPID (2026-12-20): a Steam game's name from its app manifest, in any Steam library
# (libraryfolders.vdf). For activity/Activity.qml: a game window is "steam_app_APPID". Nothing if not found.
set -uo pipefail
[[ ${1:-} =~ ^[0-9]+$ ]] || exit 1
S="$HOME/.local/share/Steam/steamapps"
{ echo "$S"; grep -o '"path"[[:space:]]*"[^"]*"' "$S/libraryfolders.vdf" 2>/dev/null | cut -d'"' -f4 | sed 's|$|/steamapps|'; } |
while IFS= read -r d; do
  f="$d/appmanifest_$1.acf"
  [[ -f $f ]] && { grep -m1 '"name"' "$f" | cut -d'"' -f4; exit 0; }
done
