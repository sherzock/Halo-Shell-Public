#!/usr/bin/env python3
"""Builds the "wall" theme (themes/wall/) from the wallpaper's colours.

    make-wall-theme.py <dark|light> WALLPAPER [--force]

It doesn't invent a new palette: it copies the predefined theme (themes/dark or themes/light) and
re-tints its colours with the wallpaper's hue, so everything stays monochrome with the same
contrast. The dark "sea" theme is exactly that for sea2.jpg (hue 212°), and with sea2.jpg
this script gives almost the same. kitty's accents (red, green...) aren't touched.

Writes:
  themes/wall/palette/*            hyprland, hyprlock, rofi, kitty, quickshell
  themes/wall/{code,zen}/, grub.env (read by make-grub-theme.sh wall)
  themes/wall/sddm/silent-wall/    a copy of the SDDM theme with configs/default.conf re-tinted
  ~/.themes/wall-<mode>/           GTK theme (Thunar...): sea-dark or adw-gtk3 re-tinted
  themes/wall/info.json            mode, wallpaper, hue and strength (if nothing changed, it doesn't
                                   rebuild unless --force)
apply-theme.sh wall-<mode> calls it and then applies themes/wall like any other theme.
"""
import colorsys
import json
import math
import re
import shutil
import subprocess
import sys
from pathlib import Path

from PIL import Image

BASE = Path.home() / '.config/hypr'
OUT = BASE / 'themes/wall'
GTK_SRC = {'dark': Path.home() / '.themes/sea-dark', 'light': Path('/usr/share/themes/adw-gtk3')}
SDDM_NAME = {'dark': 'silent-dark', 'light': 'silent'}
REF_SAT = 0.045      # sea2.jpg's mean saturation: with it the colours stay like the dark theme
MAX_K = 1.15


def analyse(path):
    """Dominant hue (degrees) and tint strength k (0 = grey, 1 = like sea2.jpg)."""
    im = Image.open(path).convert('RGB')
    im.thumbnail((160, 160))
    data = im.tobytes()
    sx = sy = wsum = sv = 0.0
    n = len(data) // 3
    for i in range(0, len(data), 3):
        r, g, b = data[i] / 255, data[i + 1] / 255, data[i + 2] / 255
        h, s, v = colorsys.rgb_to_hsv(r, g, b)
        l = (max(r, g, b) + min(r, g, b)) / 2
        w = s * v * (1 - abs(2 * l - 1))   # pixels with real colour (neither black nor white)
        sx += w * math.cos(2 * math.pi * h)
        sy += w * math.sin(2 * math.pi * h)
        wsum += w
        sv += s * v
    if not wsum:
        return 212.0, 0.0
    hue = math.degrees(math.atan2(sy, sx)) % 360
    concentration = math.hypot(sx, sy) / wsum          # 1 = a single hue, 0 = opposite hues
    k = (sv / n / REF_SAT) ** 0.6 * min(1.0, concentration / 0.8)
    return hue, min(MAX_K, k)


class Tint:
    """Re-tints a colour of the base theme. Dark: the sea's blue family (180-245°) takes the
    wallpaper's hue. Light: the greys take a little of the hue, and adw-gtk3's blue accent
    becomes a muted accent of the same hue. Black, white and the other colours stay."""

    def __init__(self, mode, hue, k):
        self.mode, self.h, self.k = mode, hue / 360, k

    def __call__(self, r, g, b):
        h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
        deg = h * 360
        if l <= 0.02 or l >= 0.98:
            return r, g, b
        if self.mode == 'dark':
            if s < 0.02 or not 180 <= deg <= 245:
                return r, g, b
            new = (self.h, l, min(1.0, s * self.k))
        elif s <= 0.2:
            new = (self.h, l, 0.22 * self.k)
        elif 195 <= deg <= 230 and s > 0.5:
            new = (self.h, l, 0.45 * min(1.0, self.k))
        else:
            return r, g, b
        return tuple(round(max(0, min(1, x)) * 255) for x in colorsys.hls_to_rgb(*new))


def recolor(text, tint, argb=False):
    """Changes #RGB6, 8-digit # (RRGGBBAA, or AARRGGBB with argb), decimal rgb()/rgba()
    and Hyprland's rgba(rrggbbaa). Keeps upper/lower case and the alpha."""
    def hexcol(hex6):
        out = '%02x%02x%02x' % tint(*(int(hex6[i:i + 2], 16) for i in (0, 2, 4)))
        return out.upper() if hex6.isupper() else out

    def sub_hex(m):
        v = m.group(1)
        if len(v) == 6:
            return '#' + hexcol(v)
        return '#' + (v[:2] + hexcol(v[2:]) if argb else hexcol(v[:6]) + v[6:])

    def sub_dec(m):
        r, g, b = tint(int(m.group(2)), int(m.group(4)), int(m.group(6)))
        return f'{m.group(1)}{r}{m.group(3)}{g}{m.group(5)}{b}'

    text = re.sub(r'rgba\(([0-9a-fA-F]{8})\)', lambda m: f'rgba({hexcol(m.group(1)[:6])}{m.group(1)[6:]})', text)
    text = re.sub(r'#([0-9a-fA-F]{8}|[0-9a-fA-F]{6})\b', sub_hex, text)
    return re.sub(r'(rgba?\(\s*)(\d+)(\s*,\s*)(\d+)(\s*,\s*)(\d+)', sub_dec, text)


def recolor_kitty(text, tint):
    # ANSI colours with a meaning (errors, diffs, ls) stay as in the base theme
    keep = re.compile(r'^\s*(color(1[0-4]|[1-69])|bell_border_color)\s')
    return ''.join(l if keep.match(l) else recolor(l, tint) for l in text.splitlines(True))


def write(dst, text):
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(text)


def build_files(mode, tint):
    src = BASE / 'themes' / mode
    for f in sorted((src / 'palette').iterdir()):
        text = f.read_text()
        if f.name == 'kitty.conf':
            text = recolor_kitty(text, tint)
        else:
            text = recolor(text, tint, argb=f.name == 'quickshell.json')
        write(OUT / 'palette' / f.name, text.replace(f'{mode.capitalize()} palette', f'wall-{mode} palette (generated from {mode})', 1))
    for rel in ('code/settings.json', 'zen/userChrome.css', 'grub.env'):
        if (src / rel).is_file():
            write(OUT / rel, recolor((src / rel).read_text(), tint))


def build_sddm(mode, tint, info_old):
    """SDDM = the lock screen (sddm/rice): make-sddm-config.py builds it with themes/wall/palette."""
    subprocess.run([str(BASE / 'scripts/make-sddm-config.py'), 'wall'], check=False)


def build_gtk(mode, tint):
    src = GTK_SRC[mode]
    dst = Path.home() / '.themes' / f'wall-{mode}'
    shutil.rmtree(dst, ignore_errors=True)
    dst.mkdir(parents=True)
    for sub in ('gtk-3.0', 'gtk-4.0'):
        shutil.copytree(src / sub, dst / sub, symlinks=True)
        for f in list((dst / sub).rglob('*.css')) + list((dst / sub).rglob('*.svg')):
            if not f.is_symlink():
                f.write_text(recolor(f.read_text(), tint))
    (dst / 'index.theme').write_text(
        f'[Desktop Entry]\nType=X-GNOME-Metatheme\nName=wall-{mode}\n'
        f'Comment={src.name} in the wallpaper colours (make-wall-theme.py)\nEncoding=UTF-8\n\n'
        f'[X-GNOME-Metatheme]\nGtkTheme=wall-{mode}\nIconTheme=Adwaita\n')


def main():
    args = [a for a in sys.argv[1:] if a != '--force']
    if len(args) != 2 or args[0] not in ('dark', 'light') or not Path(args[1]).is_file():
        sys.exit('uso: make-wall-theme.py <dark|light> FONDO [--force]')
    mode, wall = args[0], str(Path(args[1]).resolve())
    info_path = OUT / 'info.json'
    try:
        info_old = json.loads(info_path.read_text())
    except (OSError, ValueError):
        info_old = {}
    stamp = Path(wall).stat().st_mtime
    if ('--force' not in sys.argv and info_old.get('mode') == mode and info_old.get('wallpaper') == wall
            and info_old.get('mtime') == stamp):
        print('no changes')
        return
    hue, k = analyse(wall)
    tint = Tint(mode, hue, k)
    build_files(mode, tint)
    build_sddm(mode, tint, info_old)
    build_gtk(mode, tint)
    info = {'mode': mode, 'wallpaper': wall, 'mtime': stamp, 'hue': round(hue, 1), 'k': round(k, 2)}
    info_path.write_text(json.dumps(info, indent=2) + '\n')
    print(json.dumps(info))


if __name__ == '__main__':
    main()
