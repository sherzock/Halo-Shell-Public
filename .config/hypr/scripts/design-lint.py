#!/usr/bin/env python3
"""design-lint.py [--fix|--check] — finds values in ~/.config/quickshell that skip the design tokens (common/Theme.qml).

Checks:
  grid   spacing / margins / padding that are not a multiple of 4 (the 8px grid and its half step)
  type   font.pointSize as a raw number (tokens: fsCaption 9, fsBody 12, fsTitle 15, fsDisplay 24)
  motion a duration as a raw number (tokens m*; the decorative / boot ones are allowed, see ALLOW), or an
         animation with no easing.type (Linear by default: reads cheap; loops are exempt) — 2026-11-16
  color  a #hex colour literal in a panel (the palette comes from Theme)
  ink    a raw opacity / Qt.alpha(Theme.fg, N) that is not an ink/line token value (report only)
  keys   a control that only the mouse can use (2026-11-16): a MouseArea with onClicked/onPressed whose
         control takes no keyboard focus (activeFocusOnTab / Keys.on… / focus: true within the 25 lines
         above). Fix: activeFocusOnTab + Enter/Space + FocusMark {} (common/), or, when a key already does
         it, "// a11y:ok <the key>" on the MouseArea line. Right-click-only and drag areas are skipped.

A line ending in "// lint:ok <reason>" is a deliberate exception and is not reported.

--check exits 1 if grid/type/motion/color/keys has findings (ink is report only): rice-check.sh and CI use it.
QS_ROOT overrides the folder (CI runs it on the checkout).

--fix changes only the safe cases: grid values to the nearest multiple of 4 and pointSize values
equal to a token to that token. The rest is listed for review.
"""
import os, re, sys

ROOT = os.environ.get("QS_ROOT") or os.path.expanduser("~/.config/quickshell")
SKIP_DIRS = {"halo",                # HALO (2026-11-25): its own Theme tokens and rules (halo/CLAUDE.md)
             "boot-intro",          # choreographed sequence: its own timings
             "rescue"}              # the crash banner: no Theme on purpose (it must work when the shell is broken)
# --fix leaves these alone: optically tuned by hand (bar alignment, desktop clock) or with their own palette
FIX_SKIP = {"bar", "desktop", "window-switcher", "theme-center"}
TOKENS_FS = {9: "fsCaption", 12: "fsBody", 15: "fsTitle", 24: "fsDisplay"}
GRID = re.compile(r"\b(spacing|columnSpacing|rowSpacing|margins|leftMargin|rightMargin|topMargin|bottomMargin|"
                  r"padding|leftPadding|rightPadding|topPadding|bottomPadding)\s*:\s*(\d+(?:\.\d+)?)\s*(?=[;}\n/])")
FS = re.compile(r"font\.pointSize\s*:\s*(\d+(?:\.\d+)?)\s*(?=[;}\n/])")
ANIM = re.compile(r"\b(?:Number|Color|Rotation)Animation\b[^{\n]*\{")
DUR = re.compile(r"(?:Number|Color|Rotation|Property)Animation\s*\{[^}]*?duration\s*:\s*(\d+)")
HEX = re.compile(r"\"#[0-9A-Fa-f]{6,8}\"")
MOUSE = re.compile(r"\bMouseArea\s*\{")
CLICK = re.compile(r"\bon(?:Clicked|Pressed)\s*:")
FOCUS = re.compile(r"activeFocusOnTab|Keys\.on|\bfocus\s*:\s*true")
INK = re.compile(r"(?:\bopacity\s*:\s*|Qt\.alpha\(Theme\.fg,\s*)(0?\.\d+)")
INK_OK = {1.0, 0.85, 0.58, 0.55, 0.45, 0.35, 0.8, 0.3, 0.25}   # Theme ink*/line*


def files():
    for d, dirs, fs in os.walk(ROOT):
        rel = os.path.relpath(d, ROOT)
        if rel.split(os.sep)[0] in SKIP_DIRS or os.path.islink(d):
            dirs[:] = []
            continue
        dirs[:] = [x for x in dirs if not os.path.islink(os.path.join(d, x))]
        for f in fs:
            if f.endswith(".qml"):
                yield os.path.join(d, f)


def main():
    fix = "--fix" in sys.argv
    issues = {"grid": [], "type": [], "motion": [], "color": [], "keys": [], "ink": []}
    fixed = 0
    for p in files():
        src = open(p).read()
        rel = os.path.relpath(p, ROOT)
        out = src
        if fix and rel.split(os.sep)[0] not in FIX_SKIP:
            def g(m):
                v = float(m[2])
                if v == 0 or v % 4 == 0 or v in (1, 2):   # 1-2 px hairlines are deliberate
                    return m[0]
                return f"{m[1]}: {int((v + 2) // 4 * 4) or 4}"   # half up: 10 → 12, 6 → 8, 5 → 4
            def f(m):
                v = float(m[1])
                return f"font.pointSize: Theme.{TOKENS_FS[int(v)]}" if v == int(v) and int(v) in TOKENS_FS else m[0]
            out = GRID.sub(g, out)
            out = FS.sub(f, out)
            if out != src:
                open(p, "w").write(out)
                fixed += 1
        for i, line in enumerate(out.split("\n"), 1):
            if "lint:ok" in line:
                continue
            for m in GRID.finditer(line + "\n"):
                v = float(m[2])
                if v and v % 4 and v not in (1, 2):
                    issues["grid"].append(f"{rel}:{i}  {m[1]}: {m[2]}")
            for m in FS.finditer(line + "\n"):
                issues["type"].append(f"{rel}:{i}  font.pointSize: {m[1]}")
            for m in INK.finditer(line):
                if float(m[1]) not in INK_OK and "Animation" not in line and "Theme.qml" not in rel:
                    issues["ink"].append(f"{rel}:{i}  {m[0]}")
            if HEX.search(line) and "Theme.qml" not in rel:
                issues["color"].append(f"{rel}:{i}  {line.strip()[:90]}")
        lines = out.split("\n")
        for i, line in enumerate(lines):
            if not MOUSE.search(line):
                continue
            body = "\n".join(lines[i:i + 6])
            if "}" in body:                       # up to the end of the line that closes it (with its comment)
                e = body.find("\n", body.find("}"))
                body = body if e < 0 else body[:e]
            if not CLICK.search(body) or "a11y:ok" in body or "RightButton" in body and "LeftButton" not in body \
               or "drag.target" in body:
                continue
            if not FOCUS.search("\n".join(lines[max(0, i - 25):i + 1])):
                issues["keys"].append(f"{rel}:{i + 1}  {line.strip()[:80]}")
        for m in DUR.finditer(out):
            if int(m[1]) not in (700, 900, 1100, 1500):   # decorative (radar, rain, welcome X)
                ln = out[:m.start(1)].count("\n") + 1
                issues["motion"].append(f"{rel}:{ln}  duration: {m[1]}")
        for m in ANIM.finditer(out):
            i, d = m.end(), 1
            while d and i < len(out):
                d += out[i] == "{"; d -= out[i] == "}"; i += 1
            body = out[m.end():i]
            line_end = out.find("\n", i)
            tail = out[i:line_end if line_end >= 0 else None]
            if "easing" in body or "loops" in body or "lint:ok" in body or "lint:ok" in tail:
                continue
            ln = out[:m.start()].count("\n") + 1
            issues["motion"].append(f"{rel}:{ln}  {m[0].strip()[:40]} without easing.type")
    for k, v in issues.items():
        print(f"== {k}: {len(v)}")
        for x in v[:60]:
            print("  " + x)
    if fix:
        print(f"fixed files: {fixed}")
    if "--check" in sys.argv and any(issues[k] for k in ("grid", "type", "motion", "color", "keys")):
        sys.exit(1)


if __name__ == "__main__":
    main()
