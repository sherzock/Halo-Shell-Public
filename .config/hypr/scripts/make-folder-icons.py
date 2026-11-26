#!/usr/bin/env python3
"""Carpetas de Adwaita con el tono del tema (lo que hace papirus-folders, pero sin Papirus).

make-folder-icons.py HUE [SAT]
Crea ~/.local/share/icons/Adwaita-tinted: hereda todo de Adwaita y solo sustituye las
carpetas (scalable/places), con sus azules pasados al tono HUE (0-360). SAT multiplica la
saturación original (1 = la de Adwaita). apply-theme.sh lo llama en todos los temas.
"""
import colorsys
import re
import sys
from pathlib import Path

SRC = Path('/usr/share/icons/Adwaita/scalable/places')
OUT = Path.home() / '.local/share/icons/Adwaita-tinted'
ICONS = ['folder', 'folder-documents', 'folder-download', 'folder-drag-accept', 'folder-music',
         'folder-pictures', 'folder-projects', 'folder-publicshare', 'folder-remote',
         'folder-templates', 'folder-videos', 'user-home', 'user-desktop']

INDEX = """[Icon Theme]
Name=Adwaita-tinted
Comment=Adwaita con las carpetas del color del tema (hypr/scripts/make-folder-icons.py)
Inherits=Adwaita,hicolor
Directories=scalable/places

[scalable/places]
Context=Places
Size=128
MinSize=8
MaxSize=512
Type=Scalable
"""


def tint(hue, sat):
    def sub(m):
        r, g, b = (int(m.group(1)[i:i + 2], 16) / 255 for i in (0, 2, 4))
        h, l, s = colorsys.rgb_to_hls(r, g, b)
        # Solo los azules de la carpeta: los grises de folder-remote se quedan
        if s < 0.2 or not 190 <= h * 360 <= 240:
            return m.group(0)
        r, g, b = colorsys.hls_to_rgb(hue / 360, l, min(1.0, s * sat))
        return '#%02x%02x%02x' % tuple(round(x * 255) for x in (r, g, b))
    return sub


def main():
    hue = float(sys.argv[1])
    sat = float(sys.argv[2]) if len(sys.argv) > 2 else 1.0
    dst = OUT / 'scalable/places'
    dst.mkdir(parents=True, exist_ok=True)
    sub = tint(hue, sat)
    for name in ICONS:
        src = SRC / f'{name}.svg'
        if not src.exists():
            continue
        text = re.sub(r'#([0-9a-fA-F]{6})\b', sub, src.read_text())
        # Fichero nuevo + rename: cambia el mtime del directorio y GTK vuelve a leer los iconos
        tmp = dst / f'.{name}.svg.tmp'
        tmp.write_text(text)
        tmp.replace(dst / f'{name}.svg')
    (OUT / 'index.theme').write_text(INDEX)
    (OUT / 'scalable').touch()


if __name__ == '__main__':
    main()
