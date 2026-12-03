#!/usr/bin/env python3
"""theme-share.py — HALO themes as one file you can share (2026-12-03). `halo theme …` runs it.

  halo theme export [NAME] [-o FILE]   your current look → NAME.halotheme (default in ~/Documents)
  halo theme import FILE|URL           check it, keep it in ~/.local/share/halo/themes/NAME/ (does not apply it)
  halo theme list                      the themes you have
  halo theme apply NAME                apply one (tools/theme-apply.sh: wallpaper, apps, HALO)
  halo theme remove NAME

A .halotheme is a tar.gz with theme.json and, unless the theme uses HALO's horizon, one wallpaper image:
  {"format": 1, "name": "…", "mode": "dark"|"light", "colours": "halo"|"wall",
   "palette": {"accent": "#rrggbb", "glow": "#rrggbb"}, "wallpaper": "horizon" | "wallpaper.jpg|png|webp"}
"colours": "wall" = the accent family comes from "palette" (HALO derives it from the wallpaper when you pick
one in the theme centre; a shared theme carries the colours it was made with).

Imports are untrusted: only those two kinds of member are read (no paths, no links), sizes are capped, the JSON
is checked field by field, the image has to be a real image (ImageMagick identify), and nothing runs from it.
"""
import io, json, os, re, shutil, subprocess, sys, tarfile, tempfile, urllib.request

HOME = os.path.expanduser("~")
STATE = os.path.join(HOME, ".local/state/halo")
THEMES = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.join(HOME, ".local/share"), "halo/themes")
HERE = os.path.dirname(os.path.abspath(__file__))
IMG_EXT = {".jpg", ".jpeg", ".png", ".webp"}
MAX_FILE = 40 * 1024 * 1024      # the whole .halotheme
MAX_IMG = 35 * 1024 * 1024
MAX_JSON = 16 * 1024
HEX = re.compile(r"^#[0-9a-fA-F]{6}$")


def die(msg):
    print(f"halo theme: {msg}", file=sys.stderr)
    sys.exit(1)


def slug(name):
    s = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:40]
    return s or "theme"


def read_state(f, default=""):
    try:
        return open(os.path.join(STATE, f)).read().strip() or default
    except OSError:
        return default


def valid(meta):
    """the checked theme.json, or an error string"""
    if not isinstance(meta, dict) or meta.get("format") != 1:
        return "not a HALO theme (format 1)"
    name = meta.get("name")
    if not isinstance(name, str) or not 1 <= len(name.strip()) <= 60 or any(ord(c) < 32 for c in name):
        return "bad name"
    if meta.get("mode") not in ("dark", "light"):
        return "mode must be dark or light"
    if meta.get("colours") not in ("halo", "wall"):
        return "colours must be halo or wall"
    pal = meta.get("palette", {})
    if not isinstance(pal, dict) or any(k not in ("accent", "glow") for k in pal) \
            or any(not isinstance(v, str) or not HEX.match(v) for v in pal.values()):
        return "palette: only accent / glow, as #rrggbb"
    if meta["colours"] == "wall" and "accent" not in pal:
        return "colours wall needs palette.accent"
    w = meta.get("wallpaper")
    if w != "horizon" and not (isinstance(w, str) and re.fullmatch(r"wallpaper\.(jpg|jpeg|png|webp)", w)):
        return "wallpaper must be horizon or wallpaper.jpg|png|webp"
    return {"format": 1, "name": name.strip(), "mode": meta["mode"], "colours": meta["colours"],
            "palette": {k: pal[k] for k in ("accent", "glow") if k in pal}, "wallpaper": w}


def is_image(path):
    try:
        out = subprocess.run(["magick", "identify", "-format", "%m %w %h\n", path + "[0]"],
                             capture_output=True, text=True, timeout=20)
    except (OSError, subprocess.TimeoutExpired):
        return False
    parts = out.stdout.split()
    return out.returncode == 0 and len(parts) >= 3 and parts[0] in ("JPEG", "PNG", "WEBP") \
        and 0 < int(parts[1]) <= 16384 and 0 < int(parts[2]) <= 16384


# ---------- export ----------
def export(args):
    out = None
    if "-o" in args:
        i = args.index("-o")
        out = args[i + 1] if i + 1 < len(args) else die("-o needs a file")
        args = args[:i] + args[i + 2:]
    name = " ".join(args).strip() or "My HALO"
    mode = read_state("theme", "dark")
    wall = read_state("wallpaper", "horizon")
    colours = read_state("colours", "halo")
    try:
        pal = json.load(open(os.path.join(STATE, "palette.json")))
    except (OSError, ValueError):
        pal = {}
    meta = {"format": 1, "name": name, "mode": mode, "colours": colours if wall != "horizon" else "halo",
            "palette": {k: v for k, v in pal.items() if k in ("accent", "glow") and isinstance(v, str) and HEX.match(v)},
            "wallpaper": "horizon"}
    img = None
    if wall != "horizon":
        if not os.path.isfile(wall):
            die(f"the wallpaper ({wall}) is gone: pick one again in the theme centre")
        ext = os.path.splitext(wall)[1].lower()
        if ext not in IMG_EXT or os.path.getsize(wall) > MAX_IMG:
            die("the wallpaper must be a jpg / png / webp under 35 MB")
        img, meta["wallpaper"] = wall, "wallpaper" + (".jpg" if ext == ".jpeg" else ext)
    if meta["colours"] == "wall" and "accent" not in meta["palette"]:
        meta["colours"] = "halo"
    v = valid(meta)
    if isinstance(v, str):
        die(v)
    if not out:
        docs = subprocess.run(["xdg-user-dir", "DOCUMENTS"], capture_output=True, text=True).stdout.strip() \
            or os.path.join(HOME, "Documents")
        os.makedirs(docs, exist_ok=True)
        out = os.path.join(docs, slug(name) + ".halotheme")
    with tarfile.open(out, "w:gz") as t:
        data = json.dumps(v, indent=2).encode()
        ti = tarfile.TarInfo("theme.json"); ti.size = len(data); ti.mode = 0o644
        t.addfile(ti, io.BytesIO(data))
        if img:   # no owner, no times, no path of yours inside
            ti = tarfile.TarInfo(v["wallpaper"]); ti.size = os.path.getsize(img); ti.mode = 0o644
            with open(img, "rb") as f:
                t.addfile(ti, f)
    print(f"exported “{v['name']}” → {out.replace(HOME, '~')}")


# ---------- import ----------
def fetch(src, tmp):
    if re.match(r"^https?://", src):
        if not src.startswith("https://"):
            die("only https links")
        path = os.path.join(tmp, "dl.halotheme")
        req = urllib.request.Request(src, headers={"User-Agent": "halo-theme"})
        with urllib.request.urlopen(req, timeout=30) as r, open(path, "wb") as f:
            n = 0
            while chunk := r.read(65536):
                n += len(chunk)
                if n > MAX_FILE:
                    die("too big (over 40 MB)")
                f.write(chunk)
        return path
    if not os.path.isfile(src):
        die(f"no such file: {src}")
    if os.path.getsize(src) > MAX_FILE:
        die("too big (over 40 MB)")
    return src


def do_import(args):
    if not args:
        die("import FILE|URL")
    with tempfile.TemporaryDirectory() as tmp:
        path = fetch(args[0], tmp)
        try:
            t = tarfile.open(path, "r:gz")
        except (tarfile.TarError, OSError):
            die("not a .halotheme (a tar.gz)")
        with t:
            members = t.getmembers()
            if len(members) > 2:
                die("unexpected files inside")
            by = {}
            for m in members:   # only plain files at the top, with the two names a theme can have
                if not m.isfile() or "/" in m.name or m.name.startswith(".") \
                        or not re.fullmatch(r"theme\.json|wallpaper\.(jpg|jpeg|png|webp)", m.name):
                    die(f"unexpected member: {m.name!r}")
                by[m.name] = m
            if "theme.json" not in by or by["theme.json"].size > MAX_JSON:
                die("no (or an oversized) theme.json")
            try:
                meta = json.loads(t.extractfile(by["theme.json"]).read().decode("utf-8"))
            except (ValueError, UnicodeDecodeError):
                die("theme.json is not valid JSON")
            v = valid(meta)
            if isinstance(v, str):
                die(v)
            w = v["wallpaper"]
            if w != "horizon":
                if w not in by or by[w].size > MAX_IMG:
                    die(f"{w} is missing or over 35 MB")
                img = os.path.join(tmp, w)
                with t.extractfile(by[w]) as src, open(img, "wb") as dst:
                    shutil.copyfileobj(src, dst)
                if not is_image(img):
                    die(f"{w} is not a real jpg / png / webp image")
        dest = os.path.join(THEMES, slug(v["name"]))
        if os.path.exists(dest):
            shutil.rmtree(dest)
        os.makedirs(dest)
        with open(os.path.join(dest, "theme.json"), "w") as f:
            json.dump(v, f, indent=2)
        if w != "horizon":
            shutil.copy(img, os.path.join(dest, w))
    print(f"imported “{v['name']}” ({v['mode']}, {'wallpaper' if w != 'horizon' else 'horizon'}"
          f"{', accent ' + v['palette']['accent'] if v['colours'] == 'wall' else ''})")
    print(f"apply it: halo theme apply {slug(v['name'])}")


# ---------- list / apply / remove ----------
def installed():
    out = []
    if os.path.isdir(THEMES):
        for d in sorted(os.listdir(THEMES)):
            try:
                v = valid(json.load(open(os.path.join(THEMES, d, "theme.json"))))
            except (OSError, ValueError):
                continue
            if not isinstance(v, str):
                out.append((d, v))
    return out


def do_list(_):
    th = installed()
    if not th:
        print("no themes yet — halo theme import FILE|URL, or halo theme export to make one")
    for d, v in th:
        print(f"  {d:<24} {v['name']} · {v['mode']} · "
              f"{'horizon' if v['wallpaper'] == 'horizon' else 'wallpaper'}"
              f"{' · ' + v['palette']['accent'] if v['colours'] == 'wall' else ''}")


def apply(args):
    if not args:
        die("apply NAME (halo theme list)")
    d = os.path.join(THEMES, slug(args[0]))
    try:
        v = valid(json.load(open(os.path.join(d, "theme.json"))))
    except (OSError, ValueError):
        die(f"no theme {args[0]!r} (halo theme list)")
    if isinstance(v, str):
        die(v)
    wall = "horizon" if v["wallpaper"] == "horizon" else os.path.join(d, v["wallpaper"])
    src = "wall" if v["colours"] == "wall" and wall != "horizon" else "halo"
    r = subprocess.run([os.path.join(HERE, "theme-apply.sh"), v["mode"], src, wall, json.dumps(v["palette"])],
                       capture_output=True, text=True)
    if r.returncode != 0 or "done" not in r.stdout:
        die("applying failed: " + (r.stderr.strip().splitlines() or ["?"])[-1])
    print(f"applied “{v['name']}”")


def remove(args):
    if not args:
        die("remove NAME")
    d = os.path.join(THEMES, slug(args[0]))
    if not os.path.isfile(os.path.join(d, "theme.json")):
        die(f"no theme {args[0]!r}")
    shutil.rmtree(d)
    print(f"removed {slug(args[0])}")


def main():
    cmds = {"export": export, "import": do_import, "list": do_list, "apply": apply, "remove": remove}
    a = sys.argv[1:]
    if not a or a[0] not in cmds:
        print(__doc__.split("\n\n")[0] + "\n" + __doc__.split("\n\n")[1])
        sys.exit(2)
    cmds[a[0]](a[1:])


if __name__ == "__main__":
    main()
