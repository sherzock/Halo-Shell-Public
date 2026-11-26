#!/usr/bin/env python3
"""make-fastfetch-logo.py (2026-11-25): fastfetch's logo in HALO — the eclipse (common/Eclipse.qml).
Replaces the old rice's spinning varsity X (dropped by the user) and the floral PNG.

    make-fastfetch-logo.py [dark|light|all]      default: all

Each mode gets a still PNG and an animated one (APNG), the boot's story in small (boot/make-boot.py):
a point of light blooms, the black disc grows over it, the eclipse breathes once and rests. ~3.4 s, at
most 15 fps, played ONCE (kitten icat --loop 1 stays on the last frame = the still one): no animation left
running in every open terminal (CLAUDE.md: decorative motion stops).
  dark   additive light on transparent (kitty's translucent ink shows through): white core, lilac and peri
         glows, black disc, white ring
  light  "orbs stay blue/white" on paper (DESIGN.md): accent light, ink disc, accent ring
The accent is the theme's (~/.config/hypr/themes/halo/info.json: the wallpaper's when the theme centre took
colours from it). Out: ~/.cache/halo/fastfetch/eclipse-{dark,light}.png and eclipse-{dark,light}-anim.png.
tools/apply-theme.sh runs this on every APPLY; ~/.zshrc runs it once if a file is missing.
"""
import json
import math
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

HOME = Path.home()
OUT = HOME / '.cache/halo/fastfetch'
INFO = HOME / '.config/hypr/themes/halo/info.json'
S = 400                      # canvas (square); the disc is 46 % of it, the rest is glow
R = S * 0.23
Y, X = np.mgrid[0:S, 0:S].astype(np.float32)
D = np.hypot(X - S / 2, Y - S / 2)


def rgb(h):
    h = h.lstrip('#')
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], np.float32) / 255


def accent(mode):
    d = {'dark': ('#6b6ef5', '#c9c4ff'), 'light': ('#5b5ef0', '#a9a6ff')}[mode]
    try:
        info = json.loads(INFO.read_text())
        if info.get('mode') == mode:
            return info['accent']['peri'], info['accent']['lilac']
    except (OSError, ValueError, KeyError):
        pass
    return d


def glow(r, reach, strength, hole=False):
    """Soft light around a circle of radius r, fading out over `reach` (hole: nothing inside the circle)."""
    t = np.clip((D - (r if hole else 0)) / max(1e-3, reach + (0 if hole else r)), 0, 1)
    a = (1 - t) ** 2.2 * strength
    return a * (D >= r * 0.98) if hole else a


def frame(mode, bloom, cover, breath=0.0):
    """bloom 0..1 the point opening · cover 0..1 the disc growing over it · breath 0..1 the eclipse's breath."""
    peri, lilac = accent(mode)
    core_c, near_c = (rgb('#ffffff'), rgb('#ebe8ff')) if mode == 'dark' else (rgb(peri), rgb(peri) * 0.6 + rgb(lilac) * 0.4)
    k = 1 if mode == 'dark' else 0.7          # light on paper: a little less
    point = 1 - cover                          # the point's own light fades as the disc covers it
    layers = [
        (glow(S * (0.006 + 0.02 * bloom), S * (0.01 + 0.03 * bloom), 1.0 * point), core_c),
        (glow(0, S * (0.03 + 0.12 * bloom), (0.55 + 0.35 * bloom) * point * k), rgb(lilac)),
        (glow(0, S * (0.06 + 0.22 * bloom), (0.18 + 0.2 * bloom) * point * k), rgb(peri)),
    ]
    r = R * cover
    if cover > 0:
        layers += [(glow(r, S * (0.07 + 0.04 * breath), (0.72 + 0.2 * breath) * cover * k, hole=True), near_c),
                   (glow(r, S * (0.22 + 0.06 * breath), (0.28 + 0.12 * breath) * cover * k, hole=True), rgb(peri))]
    if mode == 'dark':     # additive light: alpha = brightness, colour = the light's hue
        acc = np.clip(sum(a[..., None] * c for a, c in layers), 0, 1)
        alpha = acc.max(axis=2)
        col = np.where(alpha[..., None] > 1e-4, acc / np.maximum(alpha[..., None], 1e-4), 0)
        disc, ring = (0, 0, 0, 255), '#ffffff' if breath > 0.5 else '#f4f2ff'
    else:                  # paper: coloured haze with normal alpha
        alpha = np.clip(sum(a for a, _ in layers), 0, 1)
        col = sum(a[..., None] * c for a, c in layers) / np.maximum(alpha[..., None], 1e-4)
        disc, ring = (20, 20, 24, 255), peri
    im = Image.fromarray(np.dstack([np.clip(col, 0, 1) * 255, alpha * 255]).astype(np.uint8), 'RGBA')
    if cover > 0:          # disc + ring, supersampled
        ss = 4
        big = Image.new('RGBA', (S * ss, S * ss), (0, 0, 0, 0))
        c, rr = S * ss / 2, r * ss
        ImageDraw.Draw(big).ellipse([c - rr, c - rr, c + rr, c + rr], fill=disc, outline=ring,
                                    width=max(1, round(S * 0.008 * ss * min(1, cover * 1.5))))
        im.alpha_composite(big.resize((S, S), Image.LANCZOS))
    return im


def ease(t):
    return 1 - (1 - t) ** 3


def logo(mode):
    OUT.mkdir(parents=True, exist_ok=True)
    frames, ms = [], []
    for i in range(10):                    # bloom · 0.7 s
        frames.append(frame(mode, ease((i + 1) / 10), 0)); ms.append(70)
    for i in range(9):                     # the disc covers it · 0.6 s
        frames.append(frame(mode, 1, ease((i + 1) / 9))); ms.append(67)
    for i in range(20):                    # one breath · 2 s
        frames.append(frame(mode, 1, 1, 0.5 - 0.5 * math.cos(2 * math.pi * (i + 1) / 20))); ms.append(100)
    rest = frames[-1]                      # breath back at 0 = the still logo
    tmp = OUT / f'.eclipse-{mode}.png'
    rest.save(tmp, optimize=True)
    tmp.replace(OUT / f'eclipse-{mode}.png')
    tmp = OUT / f'.eclipse-{mode}-anim.png'
    frames[0].save(tmp, format='PNG', save_all=True, append_images=frames[1:], duration=ms, loop=1, disposal=1, blend=0)
    tmp.replace(OUT / f'eclipse-{mode}-anim.png')


def main():
    what = sys.argv[1] if len(sys.argv) > 1 else 'all'
    if what not in ('dark', 'light', 'all'):
        sys.exit(__doc__.split('\n\n')[1])
    for m in (('dark', 'light') if what == 'all' else (what,)):
        logo(m)
    print(OUT)


if __name__ == '__main__':
    main()
