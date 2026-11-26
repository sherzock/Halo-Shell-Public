#!/usr/bin/env bash
# build-shaders.sh — compile every common/shaders/*.frag to .qsb (Qt 6 shader bake), 2026-11-24.
# The .qsb files are committed: the shell never compiles at runtime. Run after editing a .frag.
set -euo pipefail
cd "$(dirname "$(readlink -f "$0")")/../common/shaders"
QSB=${QSB:-/usr/lib/qt6/bin/qsb}
for f in *.frag *.vert; do
  [[ -e $f ]] || continue
  "$QSB" --glsl "100 es,120,150" --hlsl 50 --msl 12 -o "$f.qsb" "$f"
  echo "✓ $f.qsb"
done
