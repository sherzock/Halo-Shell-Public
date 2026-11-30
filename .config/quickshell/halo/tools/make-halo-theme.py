#!/usr/bin/env python3
"""make-halo-theme.py (2026-11-24, phase 8): HALO's palettes for the apps, in the old rice's format.

    make-halo-theme.py MODE [SRC [PALETTE_JSON]]      MODE dark|light · SRC halo|wall
    (no SRC: ~/.local/state/halo/colours and palette.json, what the theme centre wrote)

Every app config of the old rice reads its colours from ~/.config/hypr/theme/ (a link to
themes/<name>/palette: kitty.conf, btop.theme, qt.conf, mpv, spicetify, vesktop, hyprlock, hypr.lua …).
This builds themes/halo/ the way make-wall-theme.py builds themes/wall/: it copies the old dark / light
theme and recolours every file — the old greys are a lightness ramp (ink … glow), so each one maps to
the HALO tone at the same lightness: ink → night → haze → muted → soft → glow (dark), text → muted →
ground → panel (light). Blue accents become the HALO accent (peri / lilac). With SRC=wall the accent
family (peri, peri2, lilac, haze) is the wallpaper's, exactly as Theme.qml's accentFamily() does it.
Not recoloured but replaced: kitty's ANSI colours (HALO's own set, soft, never the alarm red) and the
fonts — Tamzen was the old rice's; HALO's are JetBrains Mono (terminal, code, UI) and Inter Tight.

Writes (none of it is applied here — tools/apply-theme.sh does that):
  ~/.config/hypr/themes/halo/palette/*      the per-app palette files
  ~/.config/hypr/themes/halo/{zen,code}/     Zen userChrome, VS Code settings (recoloured)
  ~/.config/hypr/themes/halo/info.json       mode, colours, accent (skips work when unchanged)
  ~/.themes/halo-<mode>/                     GTK 3/4 (sea-dark or adw-gtk3, recoloured)
The token values mirror common/Theme.qml (colour: dark / light, accentFamily) — keep them in step.
"""
import colorsys
import json
import re
import shutil
import sys
from pathlib import Path

HOME = Path.home()
HYPR = HOME / '.config/hypr'
OUT = HYPR / 'themes/halo'
STATE = HOME / '.local/state/halo'
GTK_SRC = {'dark': HOME / '.themes/sea-dark', 'light': Path('/usr/share/themes/adw-gtk3')}

# ---- tokens (common/Theme.qml) ----
DARK = {'ink': '#040406', 'night': '#0b0a16', 'glow': '#f4f2ff', 'soft': '#d6d3f0', 'soft2': '#c9c6e6',
        'muted': '#a9a6c8', 'alarm': '#ff5f57', 'alarmSoft': '#ffb4ae'}
LIGHT = {'ink': '#e9e9ee', 'panel': '#f6f6f9', 'glow': '#141418', 'soft': '#2a2a33', 'soft2': '#33333d',
         'muted': '#3c3c46', 'alarm': '#ff5f57', 'alarmSoft': '#ffb4ae'}
ACCENT = {'dark': {'peri': '#6b6ef5', 'peri2': '#8f8cff', 'lilac': '#c9c4ff', 'haze': '#2e2a63'},
          'light': {'peri': '#5b5ef0', 'peri2': '#5b5ef0', 'lilac': '#a9a6ff', 'haze': '#a9a6ff'}}
# terminal colours: soft pastels in the HALO family (dark) / ink-dark versions (light); [normal, bright]
ANSI = {'dark': {'red': ('#ff8f88', '#ffb4ae'), 'green': ('#9fd8c0', '#b9e6d3'), 'yellow': ('#e8d5a0', '#f1e3b9'),
                 'magenta': ('#c9a4f5', '#dcc0ff'), 'cyan': ('#8ed0e6', '#ace0f0')},
        'light': {'red': ('#c4342c', '#d9534b'), 'green': ('#2f7d5b', '#3a9470'), 'yellow': ('#8a6a10', '#a07c18'),
                  'magenta': ('#8a3fc9', '#9d55d9'), 'cyan': ('#1f7a92', '#2a8fa8')}}
FONT_MONO, FONT_UI = 'JetBrains Mono', 'Inter Tight'


def rgb(h):
    h = h.lstrip('#')
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def hexs(c):
    return '#%02x%02x%02x' % tuple(round(max(0, min(255, x))) for x in c)


def mix(a, b, t):
    a, b = rgb(a), rgb(b)
    return hexs(tuple(a[i] + (b[i] - a[i]) * t for i in range(3)))


def hsv_scale(h, f):   # Qt.lighter / Qt.darker: HSV value × f (or ÷)
    r, g, b = (x / 255 for x in rgb(h))
    H, S, V = colorsys.rgb_to_hsv(r, g, b)
    if f > 1 and V * f > 1:     # Qt.lighter past white: desaturates instead
        S = max(0, S - (V * f - 1)); V = 1
    else:
        V = min(1, V * f)
    return hexs(tuple(x * 255 for x in colorsys.hsv_to_rgb(H, S, V)))


def accents(mode, src, pal):
    if src == 'wall' and pal.get('accent') and pal.get('glow'):
        a = pal['accent']
        if mode == 'dark':
            return {'peri': a, 'peri2': hsv_scale(a, 1.25), 'lilac': pal['glow'], 'haze': hsv_scale(a, 1 / 2.4)}
        return {'peri': a, 'peri2': a, 'lilac': pal['glow'], 'haze': mix(a, '#ffffff', 0.55)}
    return dict(ACCENT[mode])


def ramp(mode, acc):
    """(old lightness, HALO colour) stops; between them the colour is mixed."""
    if mode == 'dark':
        t = DARK
        return [(0.00, '#000000'), (0.03, t['ink']), (0.11, t['night']), (0.17, mix(t['night'], acc['haze'], 0.45)),
                (0.24, mix(t['night'], acc['haze'], 0.8)), (0.28, acc['haze']), (0.42, mix(acc['haze'], t['muted'], 0.45)),
                (0.55, t['muted']), (0.68, t['soft2']), (0.80, t['soft']), (0.88, t['glow']), (1.00, '#ffffff')]
    t = LIGHT
    return [(0.00, t['glow']), (0.11, mix(t['glow'], t['soft'], 0.5)), (0.25, t['soft']), (0.33, t['muted']),
            (0.46, '#6a6a78'), (0.56, '#8a8a98'), (0.75, '#c4c4d0'), (0.87, t['ink']), (0.92, mix(t['ink'], t['panel'], 0.5)),
            (0.96, t['panel']), (1.00, '#ffffff')]


class Tint:
    def __init__(self, mode, acc):
        self.mode, self.acc, self.stops = mode, acc, ramp(mode, acc)

    def at(self, l):
        s = self.stops
        for (l0, c0), (l1, c1) in zip(s, s[1:]):
            if l <= l1:
                return mix(c0, c1, 0 if l1 == l0 else (l - l0) / (l1 - l0))
        return s[-1][1]

    def __call__(self, r, g, b):
        h, l, s = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
        deg = h * 360
        blue = 195 <= deg <= 235
        if self.mode == 'dark':
            if l <= 0.005 or l >= 0.995 or not (blue or s < 0.06):
                return r, g, b                      # black, white and the meaningful colours stay
            if blue and s > 0.33 and 0.6 < l < 0.82:
                return rgb(self.acc['lilac'] if l > 0.72 else self.acc['peri2'])
        else:
            if not (blue or s < 0.2):
                return r, g, b
            if blue and s > 0.25 and l < 0.6:
                return rgb(self.acc['peri'])
        return rgb(self.at(l))


def recolor(text, tint, argb=False):
    """#RRGGBB, #RRGGBBAA (#AARRGGBB with argb), rgb()/rgba() decimals, Hyprland rgba(rrggbbaa) —
    the same forms make-wall-theme.py handles; case and alpha are kept."""
    def hexcol(h6):
        out = hexs(tint(*rgb(h6)))[1:]
        return out.upper() if h6.isupper() else out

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


def fonts(text):
    text = re.sub(r'"Tamzen[^"]*"', f'"{FONT_MONO}"', text)
    return re.sub(r"\bTamzen\w*\b", FONT_MONO, text)


def kitty(text, mode, acc):
    """Recoloured greys + HALO's ANSI colours, URL in the accent, bell in the soft alarm, HALO's mono font."""
    a, t = ANSI[mode], (DARK if mode == 'dark' else LIGHT)
    tint = Tint(mode, acc)
    set_ = {'color1': a['red'][0], 'color9': a['red'][1], 'color2': a['green'][0], 'color10': a['green'][1],
            'color3': a['yellow'][0], 'color11': a['yellow'][1], 'color5': a['magenta'][0], 'color13': a['magenta'][1],
            'color6': a['cyan'][0], 'color14': a['cyan'][1],
            'color4': acc['peri2'] if mode == 'dark' else acc['peri'], 'color12': acc['lilac'] if mode == 'dark' else acc['peri2'],
            'url_color': acc['lilac'] if mode == 'dark' else acc['peri'], 'bell_border_color': t['alarmSoft'] if mode == 'dark' else t['alarm']}
    out = []
    lines = text.splitlines()
    while lines and lines[0].startswith('#'):      # the old theme's header (Spanish, about the sea palette)
        lines.pop(0)
    for line in lines:
        m = re.match(r'^(\s*)(\S+)(\s+)(#[0-9a-fA-F]{6})(.*)$', line)
        if m and m.group(2) in set_:
            out.append(f'{m.group(1)}{m.group(2)}{m.group(3)}{set_[m.group(2)].upper()}{m.group(5)}')
        else:
            out.append(recolor(line, tint))
    out[0:0] = [f'# HALO {mode} (tools/make-halo-theme.py: generated, do not edit) — kitty.conf includes this last,',
                '# so the font here wins over kitty.conf\'s.']
    # HALO's terminal chrome (2026-11-25), last so it wins over the recoloured old lines: the panel fill
    # behind the text, the accent cursor, a haze / lilac selection, tabs as text on the bar (no fills)
    if mode == 'dark':
        bg, fg, dim, cur, sel, hair = '#08070F', t['glow'], t['muted'], acc['lilac'], acc['haze'], '#3A3850'
    else:
        bg, fg, dim, cur, sel, hair = t['ink'], t['glow'], '#6B6B79', acc['peri'], mix(acc['lilac'], t['ink'], 0.5), '#C5C5D1'
    out += ['', "# HALO terminal chrome (make-halo-theme.py)",
            f'background {bg.upper()}', f'foreground {fg.upper()}',
            f'cursor {cur.upper()}', f'cursor_text_color {bg.upper()}',
            f'selection_background {sel.upper()}', f'selection_foreground {fg.upper()}',
            f'tab_bar_background {bg.upper()}', f'active_tab_background {bg.upper()}', f'active_tab_foreground {fg.upper()}',
            f'inactive_tab_background {bg.upper()}', f'inactive_tab_foreground {dim.upper()}',
            f'active_border_color {cur.upper()}', f'inactive_border_color {hair}']
    out += ['', '# HALO type: JetBrains Mono (the old rice\'s Tamzen is not part of HALO)',
            f'font_family      {FONT_MONO}', 'font_size        11', 'disable_ligatures always']
    return '\n'.join(out) + '\n'


def btop(text, mode, acc):
    """Monochrome like the old one, but the graphs climb the accent: peri → lilac → glow (dark),
    lilac → peri → text (light)."""
    t = DARK if mode == 'dark' else LIGHT
    grad = (acc['peri'], acc['lilac'], t['glow']) if mode == 'dark' else (acc['lilac'], acc['peri'], t['glow'])
    for i, part in enumerate(('start', 'mid', 'end')):
        text = re.sub(rf'^(theme\[\w+_{part}\]=)"#[0-9A-Fa-f]{{6}}"', rf'\g<1>"{grad[i].upper()}"', text, flags=re.M)
    return text


def write(dst, text):
    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(text)


def build(mode, acc):
    tint = Tint(mode, acc)
    src = HYPR / 'themes' / mode
    shutil.rmtree(OUT / 'palette', ignore_errors=True)
    for f in sorted((src / 'palette').iterdir()):
        text = f.read_text()
        if f.name == 'kitty.conf':
            text = kitty(text, mode, acc)
        else:
            text = fonts(recolor(text, tint, argb=f.name == 'quickshell.json'))
            if f.name == 'btop.theme':
                text = btop(text, mode, acc)
            text = re.sub(r'(?:Paleta (?:oscura|clara|dark|light)|(?:Dark|Light) palette)\b', f'HALO {mode} palette (make-halo-theme.py)', text, count=1)
        write(OUT / 'palette' / f.name, text)
    for rel in ('code/settings.json', 'zen/userChrome.css'):
        if (src / rel).is_file():
            write(OUT / rel, fonts(recolor((src / rel).read_text(), tint)))
    # the shared shape / content templates (square corners; about: pages) with HALO fonts
    for rel in ('zen-shape.css', 'zen-content.css'):
        if (HYPR / 'themes' / rel).is_file():
            write(OUT / rel, fonts((HYPR / 'themes' / rel).read_text()))


def build_gtk(mode, acc):
    tint = Tint(mode, acc)
    src = GTK_SRC[mode]
    dst = HOME / '.themes' / f'halo-{mode}'
    shutil.rmtree(dst, ignore_errors=True)
    dst.mkdir(parents=True)
    for sub in ('gtk-3.0', 'gtk-4.0'):
        if not (src / sub).is_dir():
            continue
        shutil.copytree(src / sub, dst / sub, symlinks=True)
        for f in list((dst / sub).rglob('*.css')) + list((dst / sub).rglob('*.svg')):
            if not f.is_symlink():
                f.write_text(recolor(f.read_text(), tint))
    (dst / 'index.theme').write_text(
        f'[Desktop Entry]\nType=X-GNOME-Metatheme\nName=halo-{mode}\n'
        f'Comment={src.name} in the HALO palette (halo/tools/make-halo-theme.py)\nEncoding=UTF-8\n\n'
        f'[X-GNOME-Metatheme]\nGtkTheme=halo-{mode}\nIconTheme=Adwaita\n')


def main():
    args = sys.argv[1:]
    force = '--force' in args
    args = [a for a in args if a != '--force']
    if not args or args[0] not in ('dark', 'light'):
        sys.exit(__doc__.split('\n\n')[1])
    mode = args[0]
    src = args[1] if len(args) > 1 else ((STATE / 'colours').read_text().strip() if (STATE / 'colours').is_file() else 'halo')
    try:
        pal = json.loads(args[2]) if len(args) > 2 else json.loads((STATE / 'palette.json').read_text())
    except (OSError, ValueError):
        pal = {}
    acc = accents(mode, src, pal)
    info = {'mode': mode, 'colours': src if src == 'wall' and pal.get('accent') else 'halo', 'accent': acc,
            'generator': Path(__file__).stat().st_mtime}
    try:
        old = json.loads((OUT / 'info.json').read_text())
    except (OSError, ValueError):
        old = {}
    if old == info and not force and (HOME / '.themes' / f'halo-{mode}').is_dir():
        print('unchanged')
        return
    build(mode, acc)
    build_gtk(mode, acc)
    write(OUT / 'info.json', json.dumps(info, indent=2) + '\n')
    print(json.dumps(info))


if __name__ == '__main__':
    main()
