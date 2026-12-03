#!/usr/bin/env bash
# Strips metadata (EXIF, GPS, camera, author, software…) from files before sharing them, with mat2.
# The original isn't touched: it leaves "name.cleaned.ext" next to it.
#   scrub.sh [--print] FILE...    (--print: writes the path of each clean copy, for the shelf)
# Used by the shelf (󰃢 button) and Thunar's "Remove metadata" action (right click).
set -uo pipefail
print=0
[[ "${1:-}" == --print ]] && { print=1; shift; }
(( $# )) || { echo "uso: $0 [--print] ARCHIVO..." >&2; exit 1; }
notify() { notify-send -a "Scrub" -h boolean:suppress-sound:true -h string:x-canonical-private-synchronous:scrub "$@" || true; }

if ! command -v mat2 >/dev/null; then
    notify "mat2 isn't installed" "Run privacy-root-setup.sh (or install the mat2 package)"
    exit 1
fi

ok=0 fail=()
for f in "$@"; do
    [[ -f "$f" ]] || { fail+=("$(basename -- "$f")"); continue; }
    base="${f%.*}" ext="${f##*.}"
    [[ "$base" == "$f" ]] && out="$f.cleaned" || out="$base.cleaned.$ext"
    if mat2 -- "$f" >/dev/null 2>&1 && [[ -f "$out" ]]; then
        ok=$((ok + 1)); (( print )) && echo "$out"
    else
        fail+=("$(basename -- "$f")")
    fi
done

if (( ${#fail[@]} )); then
    notify "Couldn't clean ${#fail[@]} file(s)" "$(printf '%s\n' "${fail[@]}" | head -n 5)
mat2 doesn't support this format"
fi
(( ok )) && notify "Metadata removed" "$ok clean cop$( ((ok == 1)) && echo y || echo ies) next to the original$( ((ok == 1)) && echo "" || echo s)"
(( ${#fail[@]} == 0 ))
