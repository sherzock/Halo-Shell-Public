#!/usr/bin/env bash
# tests/run.sh (2026-12-16): HALO's unit tests — the logic that can break quietly, without a screen.
#   tests/test_*.py      Python, unittest: settings migration, the weather backend (canned Open-Meteo answer),
#                        downloads sorting, theme files, plugin manifests (every shipped plugin must pass)
#   tests/qml/tst_*.qml  QML, qmltestrunner: common/Logic.js (timer steps, mm:ss, hub tab order, settings sections)
# Runs in the CI's check job and by hand: tests/run.sh. Nothing touches your home (tests/halotest.py fakes it).
set -uo pipefail
cd "$(dirname "$(readlink -f "$0")")" || exit 2
fail=0
echo "== python"
if out="$(python3 -m unittest discover -s . -p 'test_*.py' 2>&1)"; then tail -n 3 <<<"$out" | head -n 1
else echo "$out"; fail=1; fi
echo "== qml"
runner=""
# Qt 6's first: /usr/bin/qmltestrunner may be Qt 5's (qt5-declarative), which can't load these tests
for r in /usr/lib/qt6/bin/qmltestrunner qmltestrunner6 qmltestrunner; do command -v "$r" >/dev/null && { runner=$r; break; }; done
if [[ -z $runner ]]; then echo "qmltestrunner not found (qt6-declarative)"; fail=1
else
  if out="$(QT_QPA_PLATFORM=offscreen "$runner" -input qml 2>&1)"; then grep '^Totals' <<<"$out"
  else grep -vE '^(PASS|\*\*\*|Config)' <<<"$out"; fail=1; fi
fi
((fail)) && echo "✗ tests failed" || echo "✓ tests passed"
exit $fail
