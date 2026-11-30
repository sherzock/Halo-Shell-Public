#!/usr/bin/env python3
"""Luminance map of the wallpaper on screen now (awww), so the desktop widgets
(quickshell/desktop: clock, X, radar) pick light or dark ink by what's under them.

Output (JSON): {"path": ..., "w": 64, "h": 40, "l": [WCAG relative luminance 0..1, row by row]}
The grid covers the whole screen (the wallpaper already cropped the way awww draws it: "crop", centred).
Cached by path + mtime + aspect in ~/.cache/wall-luma/, so repeating it only costs the `awww query`.
"""
import hashlib
import json
import os
import re
import subprocess
import sys

GW, GH = 64, 40
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME", os.path.expanduser("~/.cache")), "wall-luma")


def lin(c):
    c /= 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def current():
    try:
        out = subprocess.run(["awww", "query"], capture_output=True, text=True, timeout=3).stdout
    except Exception:
        out = ""
    for line in out.splitlines():   # ": eDP-1: 2048x1280, scale: 1.25, currently displaying: image: /ruta"
        m = re.search(r":\s*(\d+)x(\d+),.*currently displaying:\s*(image|color):\s*(.+)$", line)
        if m:
            return int(m[1]), int(m[2]), m[3], m[4].strip()
    return None


def main():
    cur = current()
    if not cur:
        print("{}")
        return
    sw, sh, kind, what = cur
    if kind == "color":   # plain colour: "RRGGBB"
        h = what.lstrip("#")[:6]
        try:
            r, g, b = (int(h[i:i + 2], 16) for i in (0, 2, 4))
        except ValueError:
            print("{}")
            return
        l = round(0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b), 4)
        print(json.dumps({"path": what, "w": 1, "h": 1, "l": [l]}))
        return
    try:
        mtime = os.path.getmtime(what)
    except OSError:
        print("{}")
        return
    key = hashlib.sha1(f"{what}|{mtime}|{sw}x{sh}|{GW}x{GH}".encode()).hexdigest()[:16]
    cf = os.path.join(CACHE, key + ".json")
    try:
        with open(cf) as f:
            sys.stdout.write(f.read())
            return
    except OSError:
        pass

    from PIL import Image
    im = Image.open(what).convert("RGB")
    iw, ih = im.size
    # awww's "crop": scale to cover and centre
    s = max(sw / iw, sh / ih)
    cw, ch = sw / s, sh / s
    box = ((iw - cw) / 2, (ih - ch) / 2, (iw + cw) / 2, (ih + ch) / 2)
    small = im.resize((GW * 4, GH * 4), Image.BOX, box=box)
    px = small.load()
    grid = []
    for gy in range(GH):
        for gx in range(GW):
            acc = 0.0
            for dy in range(4):
                for dx in range(4):
                    r, g, b = px[gx * 4 + dx, gy * 4 + dy]
                    acc += 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
            grid.append(round(acc / 16, 4))
    out = json.dumps({"path": what, "w": GW, "h": GH, "l": grid})
    os.makedirs(CACHE, exist_ok=True)
    with open(cf, "w") as f:
        f.write(out)
    print(out)


if __name__ == "__main__":
    main()
