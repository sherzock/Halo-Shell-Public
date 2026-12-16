#!/usr/bin/env python3
# downloads-sort.py — keeps the Downloads folder tidy (2026-12-11, the user asked for it).
#   downloads-sort.py sort PATH      moves one finished download (a file right in Downloads) into its kind's
#                                    subfolder there (Images, Documents, Archives, Installers, Videos, Audio;
#                                    Spanish names when LANG is es_*). Prints where it ended up (PATH itself if
#                                    it stays: unknown kinds, hidden files, anything outside Downloads).
#   downloads-sort.py old [DAYS]     JSON {count, bytes, files}: downloads older than DAYS (30) never opened
#   downloads-sort.py remind         at most once a week (shelf.old_downloads days, 0 = off): if there are old
#                                    unopened downloads, one notice — "move to trash" (gio trash: recoverable)
#                                    or "show" (the folder)
# Who calls it: the shelf (shelf/Shelf.qml) — sort a minute after a download finishes (so the browser's own
# "open" still finds it), remind every hour (it decides itself whether a week has passed).
# "Never opened": the home is mounted relatime, so the first read after the download moves the access time past
# the modification time; a file whose atime is still <= its mtime was never read since it arrived. A file
# manager's thumbnailer reading it counts as opened (better to keep a file than to offer one that was used).
import json, os, subprocess, sys, time

HOME = os.path.expanduser("~")
STATE = os.path.join(HOME, ".local/state/halo/downloads-old-check")
SETTINGS = os.path.join(HOME, ".config/hypr/settings.json")
ES = os.environ.get("LANG", "").startswith("es")
KINDS = [
    ("Imágenes" if ES else "Images", "jpg jpeg png gif webp svg avif heic bmp tif tiff ico"),
    ("Documentos" if ES else "Documents", "pdf doc docx odt rtf txt md csv xls xlsx ods ppt pptx odp epub ipynb tex"),
    ("Comprimidos" if ES else "Archives", "zip tar gz tgz xz bz2 7z rar zst"),
    ("Instaladores" if ES else "Installers", "appimage deb rpm exe msi iso flatpakref"),
    ("Vídeos" if ES else "Videos", "mp4 mkv webm mov avi m4v"),
    ("Audio", "mp3 flac ogg opus wav m4a aac"),
]
SUBDIRS = {name for name, _ in KINDS}


def downloads():
    try:
        d = subprocess.run(["xdg-user-dir", "DOWNLOAD"], capture_output=True, text=True, timeout=5).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        d = ""
    d = os.path.realpath(d) if d else ""
    # a user-dirs.dirs that points Downloads at ~ itself (it happened here): never sort the home folder
    if not d or d == os.path.realpath(HOME):
        d = next((os.path.join(HOME, n) for n in ("Descargas", "Downloads") if os.path.isdir(os.path.join(HOME, n))), "")
    return d


def kind(name):
    low = name.lower()
    if low.endswith(".pkg.tar.zst"):
        return KINDS[3][0]
    ext = low.rsplit(".", 1)[-1] if "." in low else ""
    return next((k for k, exts in KINDS if ext in exts.split()), None)


def free_name(folder, name):
    base, dot, ext = name.rpartition(".")
    if not dot or not base:
        base, ext = name, ""
    cand, n = name, 2
    while os.path.exists(os.path.join(folder, cand)):
        cand = f"{base} ({n}).{ext}" if ext else f"{name} ({n})"
        n += 1
    return cand


def sort(path):
    d = downloads()
    path = os.path.realpath(path)
    name = os.path.basename(path)
    k = kind(name)
    if not d or os.path.dirname(path) != d or name.startswith(".") or not os.path.isfile(path) or not k:
        print(path)
        return
    dest = os.path.join(d, k)
    os.makedirs(dest, exist_ok=True)
    new = os.path.join(dest, free_name(dest, name))
    os.rename(path, new)   # same folder tree: a rename, the file's times stay
    print(new)


def old_files(days):
    d = downloads()
    if not d:
        return []
    cutoff = time.time() - days * 86400
    out = []
    folders = [d] + [os.path.join(d, s) for s in sorted(SUBDIRS) if os.path.isdir(os.path.join(d, s))]
    for f in folders:
        try:
            names = os.listdir(f)
        except OSError:
            continue
        for n in names:
            p = os.path.join(f, n)
            if n.startswith(".") or not os.path.isfile(p) or os.path.islink(p):
                continue
            st = os.stat(p)
            if st.st_mtime < cutoff and st.st_atime <= st.st_mtime + 2:
                out.append((p, st.st_size))
    return out


def setting_days():
    try:
        with open(SETTINGS) as f:
            v = (json.load(f).get("shelf") or {}).get("old_downloads", 30)
        return max(0, int(v))
    except (OSError, ValueError, TypeError, AttributeError):
        return 30


def human(b):
    for u in ("B", "KB", "MB", "GB"):
        if b < 1024 or u == "GB":
            return f"{b:.0f} {u}" if u in ("B", "KB") else f"{b:.1f} {u}"
        b /= 1024


def remind():
    days = setting_days()
    if not days or os.path.exists(os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "halo-demo")):
        return
    try:
        if time.time() - os.path.getmtime(STATE) < 7 * 86400:
            return
    except OSError:
        pass
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE, "w") as f:
        f.write(time.strftime("%Y-%m-%d\n"))
    files = old_files(days)
    if not files:
        return
    total = sum(s for _, s in files)
    title = f"{len(files)} old download{'s' if len(files) != 1 else ''} never opened"
    body = f"{human(total)} · more than {days} days in {os.path.basename(downloads())}"
    lst = os.path.join(HOME, ".cache/halo/old-downloads.txt")   # the list goes by file, not argv
    os.makedirs(os.path.dirname(lst), exist_ok=True)
    with open(lst, "w") as f:
        f.write("".join(p + "\0" for p, _ in files))
    # in its own session, not waited for: --wait holds until a button or the close
    subprocess.Popen(["sh", "-c",
                      'a=$(notify-send -a Downloads -i folder-download -A trash="move to trash" -A show=show --wait "$1" "$2"); '
                      'case $a in trash) xargs -0 -r gio trash -- < "$4" ;; show) xdg-open "$3" ;; esac; rm -f "$4"',
                      "sh", title, body, downloads(), lst],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def main():
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "sort" and len(sys.argv) > 2:
        sort(sys.argv[2])
    elif cmd == "old":
        files = old_files(int(sys.argv[2]) if len(sys.argv) > 2 else 30)
        print(json.dumps({"count": len(files), "bytes": sum(s for _, s in files), "files": [p for p, _ in files]},
                         ensure_ascii=False))
    elif cmd == "remind":
        remind()
    else:
        sys.exit(__doc__ or "downloads-sort.py sort PATH | old [DAYS] | remind")


if __name__ == "__main__":   # tests/ import it (2026-12-16)
    main()
