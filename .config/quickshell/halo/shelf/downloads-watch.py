#!/usr/bin/env python3
"""HALO copy (2026-11-26): copied from the old shelf (~/.config/quickshell/shelf, dotfiles repo) so HALO
works without the old rice installed; the original stays there for the fallback shell (rice.service).

Vigila la carpeta de descargas y escribe una línea por cada archivo que termina de llegar.

Lo usa la balda (shell.qml) para meter las descargas nuevas. Sin dependencias (inotify con ctypes).
Uso: downloads-watch.py DIR
Ignora los temporales de los navegadores (.part, .crdownload…), los ocultos y las carpetas. Zen/Firefox
crean primero un archivo vacío con el nombre final y otro .part: se espera a que el .part desaparezca.
"""
import ctypes
import os
import select
import struct
import sys
import time

IN_CLOSE_WRITE, IN_MOVED_TO, IN_ISDIR = 0x8, 0x80, 0x40000000
TEMP = (".part", ".crdownload", ".tmp", ".download", ".partial", ".!qb", ".opdownload")
SETTLE = 1.5   # segundos sin cambios antes de darlo por terminado

libc = ctypes.CDLL("libc.so.6", use_errno=True)
d = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/Downloads")
fd = libc.inotify_init1(os.O_NONBLOCK | os.O_CLOEXEC)
if fd < 0 or libc.inotify_add_watch(fd, d.encode(), IN_CLOSE_WRITE | IN_MOVED_TO) < 0:
    sys.exit(f"downloads-watch: no se puede vigilar {d}")

pending = {}   # ruta -> hora del último evento


def ready(p):
    try:
        st = os.stat(p)
    except OSError:
        return None   # ya no existe: se olvida
    if not os.path.isfile(p):
        return None
    if any(os.path.exists(p + ext) for ext in TEMP):
        return False  # el navegador aún está bajando
    return st.st_size > 0 or None


while True:
    r, _, _ = select.select([fd], [], [], 0.5)
    if r:
        try:
            buf = os.read(fd, 65536)
        except BlockingIOError:
            buf = b""
        i = 0
        while i + 16 <= len(buf):
            _wd, mask, _cookie, ln = struct.unpack_from("iIII", buf, i)
            name = buf[i + 16:i + 16 + ln].rstrip(b"\0").decode(errors="replace")
            i += 16 + ln
            if mask & IN_ISDIR or not name or name.startswith(".") or name.lower().endswith(TEMP):
                continue
            pending[os.path.join(d, name)] = time.monotonic()
    now = time.monotonic()
    for p, t in list(pending.items()):
        if now - t < SETTLE:
            continue
        ok = ready(p)
        if ok is False:
            pending[p] = now
            continue
        del pending[p]
        if ok:
            print(p, flush=True)
