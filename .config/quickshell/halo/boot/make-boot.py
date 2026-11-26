#!/usr/bin/env python3
"""make-boot.py (2026-11-24, phase 8): HALO's boot chain — GRUB → Plymouth → SDDM as one picture.

    make-boot.py [grub|plymouth|sddm|all] [--preview]

DESIGN.md's boot: "a point of light blooms, an eclipse covers it", then the lock (mockup 09) is the login.
All three share one geometry (the lock's, mockup px × 2560/1440) and pure black, so nothing jumps:
  GRUB      the point of light where the eclipse will be; "[go] CHOOSE / A SYSTEM." in the top corners,
            the menu where the lock's box sits, the selected entry in the box's 1 px outline
  Plymouth  the point blooms (peri → lilac → white), the black disc grows over it until it is the lock's
            eclipse, which then breathes until SDDM takes over
  SDDM      the lock as a login screen (boot/sddm/Main.qml): clock, date, eclipse, "□ love?" box
GRUB and SDDM follow the theme's mode (2026-11-25, the user's call; ~/.local/state/halo/theme): light = paper
ground, ink text, the point of light and the eclipse in the accent on it (as fastfetch's light logo).
Plymouth stays dark — it lives in the initramfs, and following the mode would rebuild it on every toggle.
The accent is the theme's (themes/halo/info.json: the wallpaper's when the theme centre took colours from it).
Not the old chain: no Tamzen, no spinning X (dropped by the user), no blurred wallpaper.

Out: ~/.cache/halo/boot/{grub,plymouth,sddm}/ — installed only by the root helper (boot/halo-boot-root.sh,
see boot/install-root.sh), which apply-theme.sh calls when it is installed. --preview also writes
grub/preview.png and plymouth/preview.png + preview.gif (SDDM: boot/preview-sddm.sh).
Fonts: static instances of HALO's variable fonts (fontTools), GRUB's .pf2 made from them (grub-mkfont).
"""
import json
import math
import shutil
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFont

HOME = Path.home()
HERE = Path(__file__).resolve().parent
OUT = HOME / '.cache/halo/boot'
FONTS = HOME / '.local/share/fonts/halo'
INFO = HOME / '.config/hypr/themes/halo/info.json'
W, H = 2560, 1600                      # the panel (GRUB_GFXMODE 2560x1600)
K = W / 1440                           # mockup px → panel px
CX, CY = W / 2, 455 * K                # the lock's eclipse centre
R = 85 * K                             # its radius (170 mockup px disc)



def mode():
    try:
        m = (HOME / '.local/state/halo/theme').read_text().strip()
    except OSError:
        m = ''
    return m if m in ('dark', 'light') else 'dark'


MODE = mode()
LIGHT = MODE == 'light'
GLOW, SOFT, MUTED, BLACK = '#f4f2ff', '#d6d3f0', '#8e8ba8', '#000000'
if LIGHT:   # GRUB's tokens on paper (common/Theme.qml light: glow = ink, soft, muted)
    GLOW, SOFT, MUTED, BLACK = '#141418', '#2a2a33', '#6b6b79', '#e9e9ee'


def accent():
    try:
        a = json.loads(INFO.read_text())['accent']
        return a['peri'], a['lilac']
    except (OSError, ValueError, KeyError):
        return '#6b6ef5', '#c9c4ff'


PERI, LILAC = accent()


def rgb(h):
    h = h.lstrip('#')
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32)


# ---------- fonts ----------
def static_font(src, wght, name):
    """A static instance of a variable font (GRUB and SDDM want plain files)."""
    dst = OUT / 'fonts' / name
    if dst.is_file() and dst.stat().st_mtime > src.stat().st_mtime:
        return dst
    from fontTools.ttLib import TTFont
    from fontTools.varLib import instancer
    dst.parent.mkdir(parents=True, exist_ok=True)
    f = TTFont(src)
    if 'fvar' in f:
        try:
            f = instancer.instantiateVariableFont(f, {'wght': wght}, updateFontNames=True)
        except Exception:
            f = instancer.instantiateVariableFont(TTFont(src), {'wght': wght})
    f.save(dst)
    return dst


def fonts():
    return {
        'display': static_font(FONTS / 'InterTight[wght].ttf', 800, 'InterTight-ExtraBold.ttf'),
        'bold': static_font(FONTS / 'InterTight[wght].ttf', 700, 'InterTight-Bold.ttf'),
        'mono': static_font(FONTS / 'JetBrainsMono[wght].ttf', 400, 'JetBrainsMono-Regular.ttf'),
        'serif': FONTS / 'InstrumentSerif-Regular.ttf',
    }


# ---------- light ----------
def radial(size, cx, cy):
    y, x = np.mgrid[0:size[1], 0:size[0]].astype(np.float32)
    return np.hypot(x - cx, y - cy)


def glow_layer(d, radius, reach, colour, strength, hole=0.0):
    """Soft light around a circle of `radius`, fading to 0 at radius + reach (like common/Glow.qml)."""
    t = np.clip((d - radius * hole) / max(1e-3, radius + reach - radius * hole), 0, 1)
    a = (1 - t) ** 2.2 * strength
    return a[..., None] * rgb(colour)[None, None, :] / 255, a


def composite(layers, size):
    """Additive light on black → RGBA (alpha = brightness, so it lays on any black)."""
    acc = np.zeros((size[1], size[0], 3), np.float32)
    for c, _ in layers:
        acc += c
    acc = np.clip(acc, 0, 1)
    a = acc.max(axis=2)
    out = np.zeros((size[1], size[0], 4), np.uint8)
    nz = a > 1e-4
    out[..., :3][nz] = (acc[nz] / a[nz][:, None] * 255).astype(np.uint8)
    out[..., 3] = (a * 255).astype(np.uint8)
    return Image.fromarray(out, 'RGBA')


def light(size, cx, cy, bloom, cover, breath=0.0):
    """bloom 0..1 = the point of light opening; cover 0..1 = the black disc growing over it (1 = the lock's
    eclipse, ring + two glows); breath 0..1 = the eclipse's 4 s breath."""
    d = radial(size, cx, cy)
    layers = []
    # the point: a tiny white core, its lilac halo and the wide peri light — all grow with bloom
    core = (3 + 10 * bloom) * K
    layers.append(glow_layer(d, core * 0.4, core * 1.6, '#ffffff', 1.0))
    layers.append(glow_layer(d, 0, (14 + 70 * bloom) * K, LILAC, 0.55 + 0.35 * bloom))
    layers.append(glow_layer(d, 0, (30 + (150 + 40 * breath) * bloom) * K, PERI, 0.18 + 0.2 * bloom + 0.1 * breath))
    if cover > 0:
        r = R * cover
        # the eclipse's two glows (Eclipse.qml): close lilac/white, wide peri — they live outside the disc
        near = (8 + 34 * 0.6 + (6 + 18 * 0.6) * breath) * K
        far = (40 + 70 + (20 + 20) * breath) * K
        layers.append(glow_layer(d, r, near, '#ebe8ff', (0.6 + 0.2 * breath) * cover, hole=1))
        layers.append(glow_layer(d, r, far, PERI, (0.22 + 0.12 * breath) * cover, hole=1))
    im = composite(layers, size)
    if cover > 0:
        r = R * cover
        dr = ImageDraw.Draw(im)
        dr.ellipse([cx - r, cy - r, cx + r, cy + r], fill=(0, 0, 0, 255))
        ring = max(1, round(1.5 * K * min(1, cover * 1.5)))
        col = '#ffffff' if breath > 0.5 else GLOW
        # supersampled ring
        ss = 4
        big = Image.new('RGBA', (size[0] * ss, size[1] * ss), (0, 0, 0, 0))
        ImageDraw.Draw(big).ellipse([(cx - r) * ss, (cy - r) * ss, (cx + r) * ss, (cy + r) * ss], outline=col, width=ring * ss)
        im.alpha_composite(big.resize(size, Image.LANCZOS))
    return im


# ---------- GRUB ----------
def text(dr, xy, s, font, fill, anchor='la', tracking=0.0):
    if not tracking:
        dr.text(xy, s, font=font, fill=fill, anchor=anchor)
        return
    # letter spacing (negative for the display face, as in the shell)
    widths = [font.getlength(ch) + tracking for ch in s]
    total = sum(widths) - tracking
    x, y = xy
    if anchor[0] == 'r':
        x -= total
    elif anchor[0] == 'm':
        x -= total / 2
    for ch, w in zip(s, widths):
        dr.text((x, y), ch, font=font, fill=fill, anchor='l' + anchor[1])
        x += w


def pf2_name(path):
    """The font name GRUB matches theme.txt against (the pf2 NAME section)."""
    b = Path(path).read_bytes()
    i = b.index(b'NAME')
    n = int.from_bytes(b[i + 4:i + 8], 'big')
    return b[i + 8:i + 8 + n].rstrip(b'\0').decode()


def grub(f, preview):
    out = OUT / 'grub'
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    bg = Image.new('RGBA', (W, H), tuple(int(BLACK[i:i + 2], 16) for i in (1, 3, 5)) + (255,))
    pt = light((W, H), CX, CY, 0.1, 0)
    if LIGHT:   # on paper the point is the accent's light (its brightness as alpha), not white
        a = np.asarray(pt, dtype=np.float32)
        al = (a[..., 3] / 255) ** 1.4 * 235   # a soft falloff: paper shows a glow, not a flat dot
        col = np.broadcast_to(rgb(PERI), al.shape + (3,))
        pt = Image.fromarray(np.dstack([col, al]).astype(np.uint8), 'RGBA')
    bg.alpha_composite(pt)
    dr = ImageDraw.Draw(bg)
    disp, mono = ImageFont.truetype(str(f['display']), round(96 * K)), ImageFont.truetype(str(f['mono']), round(11 * K))
    small = ImageFont.truetype(str(f['display']), round(20 * K))
    text(dr, (40 * K, 34 * K), '[go]', small, GLOW)
    text(dr, (36 * K, 46 * K), 'CHOOSE', disp, GLOW, tracking=-96 * K * 0.06)
    text(dr, (W - 40 * K, 34 * K), '[go]', small, GLOW, anchor='ra')
    text(dr, (W - 38 * K, 46 * K), 'A SYSTEM.', disp, GLOW, anchor='ra', tracking=-96 * K * 0.06)
    host = (Path('/etc/hostname').read_text().strip() if Path('/etc/hostname').is_file() else '') or 'halo'
    for i, line in enumerate(['BOOT · GRUB', 'HOST ' + host]):
        text(dr, (40 * K, (186 + 16 * i) * K), line, mono, SOFT)
    for i, line in enumerate(['↑ ↓ choose · enter boot', 'e edit · c console']):
        text(dr, (W - 40 * K, (186 + 16 * i) * K), line, mono, SOFT, anchor='ra')
    bg.convert('RGB').save(out / 'background.png')
    # the selected entry: the lock box's 1 px outline (9-slice)
    n = 8
    for part, box in {'nw': (0, 0), 'n': (1, 0), 'ne': (2, 0), 'w': (0, 1), 'c': (1, 1), 'e': (2, 1), 'sw': (0, 2), 's': (1, 2), 'se': (2, 2)}.items():
        im = Image.new('RGBA', (n, n), (0, 0, 0, 0))
        d = ImageDraw.Draw(im)
        bx, by = box
        if bx == 0: d.line([(0, 0), (0, n)], fill=GLOW, width=2)
        if bx == 2: d.line([(n - 2, 0), (n - 2, n)], fill=GLOW, width=2)
        if by == 0: d.line([(0, 0), (n, 0)], fill=GLOW, width=2)
        if by == 2: d.line([(0, n - 2), (n, n - 2)], fill=GLOW, width=2)
        im.save(out / f'select_{part}.png')
    # console (e / c): plain black box
    for part in ('nw', 'n', 'ne', 'w', 'c', 'e', 'sw', 's', 'se'):
        Image.new('RGBA', (n, n), (0, 0, 0, 255)).save(out / f'terminal_{part}.png')   # black in both modes: GRUB's console text is light grey
    # fonts: grub-mkfont from the static instances (names are what theme.txt asks for)
    sizes = {'bold': [round(19 * K)], 'mono': [round(11 * K), round(14 * K)]}
    names = {}
    for key, ss in sizes.items():
        for sz in ss:
            pf = out / f'halo-{key}-{sz}.pf2'
            subprocess.run(['grub-mkfont', '-s', str(sz), '-o', str(pf), str(f[key])], check=True, capture_output=True)
            names[(key, sz)] = pf2_name(pf)
    item, meta, cons = names[('bold', sizes['bold'][0])], names[('mono', sizes['mono'][0])], names[('mono', sizes['mono'][1])]
    box_w, box_h = round(600 * K), round(104 * K)
    top = round(610 * K) - round(14 * K)
    (out / 'theme.txt').write_text(f'''# GRUB theme HALO — generated by halo/boot/make-boot.py, do not edit
title-text: ""
desktop-image: "background.png"
desktop-color: "{BLACK}"
terminal-font: "{cons}"
terminal-box: "terminal_*.png"
terminal-left: "50%-{round(W * 0.35)}"
terminal-top: "50%-{round(H * 0.3)}"
terminal-width: "{round(W * 0.7)}"
terminal-height: "{round(H * 0.6)}"
terminal-border: "0"

+ boot_menu {{
    left = 50%-{box_w // 2}
    top = {top}
    width = {box_w}
    height = {round(box_h * 2.6)}
    item_font = "{item}"
    item_color = "{MUTED}"
    selected_item_font = "{item}"
    selected_item_color = "{GLOW}"
    selected_item_pixmap_style = "select_*.png"
    item_height = {round(48 * K)}
    item_padding = {round(22 * K)}
    item_spacing = {round(6 * K)}
    icon_width = 0
    icon_height = 0
    item_icon_space = 0
    scrollbar = false
}}

+ label {{
    id = "__timeout__"
    left = 0
    top = {round(820 * K)}
    width = 100%
    height = {round(16 * K)}
    align = "center"
    text = "auto boot in %d s"
    font = "{meta}"
    color = "{MUTED}"
}}
''')
    if preview:
        pv = bg.copy()
        d = ImageDraw.Draw(pv)
        it = ImageFont.truetype(str(f['bold']), round(19 * K))
        ih = round(48 * K); sp = round(6 * K)
        for i, name in enumerate(['Arch Linux', 'Advanced options for Arch Linux', 'UEFI Firmware Settings']):
            y = top + i * (ih + sp)
            if i == 0:
                d.rectangle([CX - box_w / 2, y, CX + box_w / 2, y + ih], outline=GLOW, width=2)
            d.text((CX - box_w / 2 + 22 * K, y + ih / 2), name, font=it, fill=GLOW if i == 0 else MUTED, anchor='lm')
        d.text((CX, 820 * K), 'auto boot in 5 s', font=mono, fill=MUTED, anchor='ma')
        pv.convert('RGB').resize((1440, 900), Image.LANCZOS).save(out / 'preview.png')


# ---------- Plymouth ----------
def plymouth(preview):
    out = OUT / 'plymouth'
    shutil.rmtree(out, ignore_errors=True)
    out.mkdir(parents=True)
    S = int(2 * (R + 160 * K))          # the canvas around the eclipse
    S += S % 2
    c = S / 2
    frames = []
    BLOOM, COVER, BREATH = 18, 12, 24   # 60 ms a frame: 1.1 s bloom, .7 s cover, a 1.4 s breath loop
    for i in range(BLOOM):
        e = 1 - (1 - (i + 1) / BLOOM) ** 3
        frames.append(light((S, S), c, c, e, 0))
    for i in range(COVER):
        e = 1 - (1 - (i + 1) / COVER) ** 3
        frames.append(light((S, S), c, c, 1, e))
    loop = [light((S, S), c, c, 1, 1, 0.5 - 0.5 * math.cos(2 * math.pi * i / BREATH)) for i in range(BREATH)]
    for i, im in enumerate(frames + loop):
        # on black (the background always is): RGB, no alpha — quantising RGBA crushed the soft light into rings
        flat = Image.new('RGBA', im.size, (0, 0, 0, 255)); flat.alpha_composite(im)
        flat.convert('RGB').save(out / f'h{i:02d}.png', optimize=True)
    n_intro, n_loop = len(frames), len(loop)
    (out / 'halo.script').write_text(f'''// HALO boot — generated by halo/boot/make-boot.py, do not edit.
// The point of light blooms ({BLOOM} frames), the black disc covers it ({COVER}), then the eclipse breathes
// ({BREATH}, looping) until the login screen takes over. One frame every 3 refreshes (50 Hz → 60 ms).
Window.SetBackgroundTopColor(0, 0, 0);
Window.SetBackgroundBottomColor(0, 0, 0);
NI = {n_intro}; NL = {n_loop};
i = 0;
while (i < NI + NL) {{
    if (i < 10) f[i] = Image("h0" + i + ".png");
    else f[i] = Image("h" + i + ".png");
    i = i + 1;
}}
// the panel may not be 2560 wide: scale the frames by the same factor, centre on the lock's eclipse
k = Window.GetWidth() / {W};
if (k != 1) {{
    i = 0;
    while (i < NI + NL) {{ f[i] = f[i].Scale(Math.Int(f[i].GetWidth() * k), Math.Int(f[i].GetHeight() * k)); i = i + 1; }}
}}
x = Window.GetX() + Window.GetWidth() / 2 - f[0].GetWidth() / 2;
y = Window.GetY() + Window.GetHeight() * {CY / H:.4f} - f[0].GetHeight() / 2;
spr = Sprite(f[0]);
spr.SetPosition(x, y, 1);
t = 0;
fun refresh_callback() {{
    global.t = global.t + 1;
    n = Math.Int(t / 3);
    if (n < NI) spr.SetImage(f[n]);
    else {{ m = n - NI; spr.SetImage(f[NI + m - Math.Int(m / NL) * NL]); }}
}}
Plymouth.SetRefreshFunction(refresh_callback);

// a disk password, if one is ever asked: one dot per character under the eclipse
pw = Sprite(); pw.SetPosition(Window.GetX() + Window.GetWidth() / 2, Window.GetY() + Window.GetHeight() * 0.7, 2);
fun display_password_callback(prompt, bullets) {{
    s = ""; j = 0;
    while (j < bullets) {{ s = s + "* "; j = j + 1; }}
    img = Image.Text(prompt + "   " + s, 0.96, 0.95, 1);
    pw.SetImage(img); pw.SetX(Window.GetX() + Window.GetWidth() / 2 - img.GetWidth() / 2);
    pw.SetOpacity(1);
}}
fun display_normal_callback() {{ pw.SetOpacity(0); }}
Plymouth.SetDisplayPasswordFunction(display_password_callback);
Plymouth.SetDisplayNormalFunction(display_normal_callback);
''')
    if preview:
        def screen(fr):
            im = Image.new('RGBA', (W, H), (0, 0, 0, 255))
            im.alpha_composite(fr.convert('RGBA'), (round(CX - S / 2), round(CY - S / 2)))
            return im.convert('RGB').resize((W // 2, H // 2), Image.LANCZOS)
        all_ = [Image.open(out / f'h{i:02d}.png') for i in range(n_intro + n_loop)]
        screen(all_[n_intro + n_loop // 2]).save(out / 'preview.png')
        seq = [screen(fr) for fr in all_] + [screen(fr) for fr in all_[n_intro:]]
        seq[0].save(out / 'preview.gif', save_all=True, append_images=seq[1:], duration=60, loop=0)


# ---------- SDDM ----------
def sddm(f):
    out = OUT / 'sddm/halo'
    shutil.rmtree(out, ignore_errors=True)
    (out / 'fonts').mkdir(parents=True)
    shutil.copy(HERE / 'sddm/Main.qml', out / 'Main.qml')
    for key in ('display', 'bold', 'mono', 'serif'):
        shutil.copy(f[key], out / 'fonts' / Path(f[key]).name)
    (out / 'metadata.desktop').write_text(
        '[SddmGreeterTheme]\nName=HALO\nDescription=The HALO lock as the login screen (halo/boot/sddm)\n'
        'Type=sddm-theme\nVersion=1.0\nMainScript=Main.qml\nConfigFile=theme.conf\nTheme-Id=halo\nTheme-API=2.0\nQtVersion=6\n')
    try:
        clock24 = json.loads((HOME / '.config/hypr/settings.json').read_text()).get('bar', {}).get('clock24', False)
    except (OSError, ValueError):
        clock24 = False
    (out / 'theme.conf').write_text(f'[General]\nmode={MODE}\nperi={PERI}\nlilac={LILAC}\nclock24={"true" if clock24 else "false"}\n')


def main():
    args = [a for a in sys.argv[1:] if not a.startswith('--')]
    what = args[0] if args else 'all'
    preview = '--preview' in sys.argv
    if what not in ('grub', 'plymouth', 'sddm', 'all'):
        sys.exit(__doc__.split('\n\n')[1])
    f = fonts()
    if what in ('grub', 'all'):
        grub(f, preview)
    if what in ('plymouth', 'all'):
        plymouth(preview)
    if what in ('sddm', 'all'):
        sddm(f)
    print(OUT)


if __name__ == '__main__':
    main()
