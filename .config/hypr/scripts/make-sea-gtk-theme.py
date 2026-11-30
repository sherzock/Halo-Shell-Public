#!/usr/bin/env python3
"""Builds ~/.themes/sea-dark: a copy of the Catppuccin Mocha (blue) GTK theme with the
dark theme's "sea" palette (wallpaper sea2.jpg). Steel-blue monochrome; the warning
colours (red, yellow, green, orange) are kept.

Run it again if the Catppuccin theme package is updated:
    python3 ~/.config/hypr/scripts/make-sea-gtk-theme.py
"""
import colorsys
import re
import shutil
from pathlib import Path

SRC = Path('/usr/share/themes/catppuccin-mocha-blue-standard+default')
DST = Path.home() / '.themes' / 'sea-dark'
HUE = 212 / 360          # sea hue

# Catppuccin Mocha palette -> sea (same values as the dark theme's waybar/rofi/kitty)
EXPLICIT = {
    '1e1e2e': '111a25',   # base     -> background
    '181825': '0d141d',   # mantle   -> darkest background (sidebars)
    '11111b': '090e15',   # crust    -> shadows
    '313244': '1f2b3a',   # surface0 -> surface / selection
    'cdd6f4': 'd3e0ee',   # text     -> text
    '89b4fa': '8fabc9',   # blue accent -> muted steel blue (monochrome)
}


def to_hex(rgb):
    return '%02x%02x%02x' % tuple(round(max(0, min(1, x)) * 255) for x in rgb)


def remap(hexcol):
    """Returns the new colour (hex without #) or None if it stays the same."""
    h6 = hexcol.lower()
    if h6 in EXPLICIT:
        return EXPLICIT[h6]
    r, g, b = (int(h6[i:i + 2], 16) / 255 for i in (0, 2, 4))
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    hue = h * 360
    if 225 <= hue <= 262 and s < 0.6:            # Catppuccin's lavender greys
        if l < 0.35:                              # dark backgrounds/surfaces
            return to_hex(colorsys.hls_to_rgb(HUE, l * 0.8, 0.35))
        return to_hex(colorsys.hls_to_rgb(HUE, l, s * 0.7))
    if 205 <= hue < 225 and s > 0.35 and l > 0.35:   # variants of the blue accent
        return to_hex(colorsys.hls_to_rgb(HUE, l, s * 0.35))
    return None


def recolor(css):
    def sub_hex(m):
        new = remap(m.group(1))
        return '#' + new if new else m.group(0)

    def sub_rgba(m):
        r, g, b = int(m.group(2)), int(m.group(3)), int(m.group(4))
        new = remap('%02x%02x%02x' % (r, g, b))
        if not new:
            return m.group(0)
        nr, ng, nb = (int(new[i:i + 2], 16) for i in (0, 2, 4))
        return '%s(%d, %d, %d%s' % (m.group(1), nr, ng, nb, m.group(5))

    css = re.sub(r'#([0-9a-fA-F]{6})\b', sub_hex, css)
    css = re.sub(r'(rgba?)\((\d+),\s*(\d+),\s*(\d+)(\s*(?:,\s*[\d.]+)?\))', sub_rgba, css)
    return css


def main():
    if DST.exists():
        shutil.rmtree(DST)
    DST.mkdir(parents=True)
    for sub in ('gtk-3.0', 'gtk-4.0'):
        shutil.copytree(SRC / sub, DST / sub)
        # The CSS and the SVG icons in assets/ (checkboxes, buttons...) carry the colours inside
        for f in list((DST / sub).glob('*.css')) + list((DST / sub).rglob('*.svg')):
            if f.is_symlink():
                continue
            f.write_text(recolor(f.read_text()))
    (DST / 'index.theme').write_text(
        '[Desktop Entry]\nType=X-GNOME-Metatheme\nName=sea-dark\n'
        'Comment=Catppuccin Mocha recoloured with the sea palette (dark theme)\nEncoding=UTF-8\n\n'
        '[X-GNOME-Metatheme]\nGtkTheme=sea-dark\nIconTheme=Adwaita\n')
    print('Theme built in', DST)


if __name__ == '__main__':
    main()
