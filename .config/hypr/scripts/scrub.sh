#!/usr/bin/env bash
# Quita los metadatos (EXIF, GPS, cámara, autor, software…) de archivos antes de compartirlos, con mat2.
# El original no se toca: deja "nombre.cleaned.ext" al lado.
#   scrub.sh [--print] ARCHIVO...    (--print: escribe la ruta de cada copia limpia, para la balda)
# Lo usan la balda (botón 󰃢) y la acción "Remove metadata" de Thunar (clic derecho).
set -uo pipefail
print=0
[[ "${1:-}" == --print ]] && { print=1; shift; }
(( $# )) || { echo "uso: $0 [--print] ARCHIVO..." >&2; exit 1; }
notify() { notify-send -a "Scrub" -h boolean:suppress-sound:true -h string:x-canonical-private-synchronous:scrub "$@" || true; }

if ! command -v mat2 >/dev/null; then
    notify "mat2 isn't installed" "Run privacy-root-setup.sh (or: sudo pacman -S mat2)"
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
