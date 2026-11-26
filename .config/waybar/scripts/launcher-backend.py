#!/usr/bin/env python3
# launcher-backend.py — fuentes "lentas" del lanzador (~/.config/quickshell/launcher), una línea JSON por llamada:
#   launcher-backend.py files QUERY      / archivos y carpetas de $HOME (índice propio, sin plocate/fd)
#   launcher-backend.py projects QUERY   ~ repos git (recientes primero)
#   launcher-backend.py zen QUERY        @ pestañas abiertas, marcadores e historial de Zen
#   launcher-backend.py glyphs QUERY     : emojis + glyphs Nerd Font (por nombre)
#   launcher-backend.py event TEXT       + vista previa de "mañana 10 dentista" → {ok, date, time, title, human}
#   launcher-backend.py event-add TEXT   + lo guarda como evento local (agenda-backend.py add)
#   launcher-backend.py index            reconstruye el índice de archivos/repos si tiene > 15 min
# Salida: {"q": QUERY, "items": [{type, glyph, title, sub, ...}]}; el lanzador descarta respuestas viejas por "q".
# Índice: ~/.cache/hypr-launcher/files.idx (una ruta por línea, "/" final = carpeta) + repos.idx.
# Solo lee: places.sqlite se abre en modo immutable (Zen puede tenerlo bloqueado) y las sesiones .jsonlz4 con
# un descompresor LZ4 propio (no hay python-lz4).
import datetime as dt, json, os, re, sqlite3, subprocess, sys, time, unicodedata

HOME = os.path.expanduser("~")
CACHE = os.path.join(HOME, ".cache/hypr-launcher")
FIDX, RIDX, GIDX = (os.path.join(CACHE, n) for n in ("files.idx", "repos.idx", "glyphs.tsv"))
SKIP = {"node_modules", "__pycache__", "venv", "target", "build", "dist", "Android", "snap", "go", "miniconda3",
        "micromamba", "anaconda3"}
DOT_OK = {".config"}                  # carpetas ocultas que sí se indexan (para ~/.config/…)
DOT_SKIP_IN_CONFIG = {"zen", "chromium", "Code", "Code - OSS", "discord", "vesktop", "spotify", "Electron",
                      "google-chrome", "BraveSoftware", "unity3d", "JetBrains", "pulse", "libreoffice", "obsidian"}
AGENDA = os.path.join(HOME, ".config/waybar/scripts/agenda-backend.py")


def out(q, items):
    print(json.dumps({"q": q, "items": items}, ensure_ascii=False))


# ---------- índice de archivos y repos ----------
def build_index():
    os.makedirs(CACHE, exist_ok=True)
    files, repos = [], []
    for r, ds, fs in os.walk(HOME):
        rel = os.path.relpath(r, HOME)
        if ".git" in ds:
            repos.append(r)
        top = rel.split(os.sep)[0]
        keep = []
        for d in ds:
            if d in SKIP or d.endswith(".egg-info"):
                continue
            if d.startswith(".") and not (rel == "." and d in DOT_OK):
                continue
            if top == ".config" and rel == ".config" and d in DOT_SKIP_IN_CONFIG:
                continue
            keep.append(d)
        ds[:] = keep
        if rel != ".":
            files.append(rel + "/")
        files.extend(os.path.join(rel, f) if rel != "." else f for f in fs if not f.startswith("."))
        if len(files) > 400000:
            break
    # bare repos at the top of HOME (~/halo, ~/dotfiles: work tree = HOME) have no .git folder, so the walk
    # never sees them (2026-11-25: the repo viewer's picker missed ~/halo). First in the list: they are the
    # desktop's own config
    bare = []
    for d in sorted(os.listdir(HOME)):
        p = os.path.join(HOME, d)
        if (os.path.isdir(p) and os.path.isfile(os.path.join(p, "HEAD"))
                and os.path.isdir(os.path.join(p, "objects")) and os.path.isdir(os.path.join(p, "refs"))):
            bare.append(p)
    repos = bare + repos
    for path, data in ((FIDX, files), (RIDX, repos)):
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8", errors="surrogateescape") as f:
            f.write("\n".join(data) + "\n")
        os.replace(tmp, path)


def stale(p, age=900):
    try:
        return time.time() - os.path.getmtime(p) > age
    except OSError:
        return True


def ensure_index():
    if not os.path.exists(FIDX) or not os.path.exists(RIDX):
        build_index()


def score(q, s):
    """Mayor = mejor; -1 = no encaja. q en minúsculas, palabras separadas por espacio (todas deben estar)."""
    s = s.lower()
    tot = 0
    for w in q.split():
        i = s.find(w)
        if i < 0:
            return -1
        tot += 100 - min(60, i) + (40 if i == 0 or not s[i - 1].isalnum() else 0)
    return tot


def files(q):
    ensure_index()
    words = q.lower().strip()
    if not words:
        return []
    res = []
    with open(FIDX, encoding="utf-8", errors="surrogateescape") as f:
        for line in f:
            p = line.rstrip("\n")
            is_dir = p.endswith("/")
            base = os.path.basename(p.rstrip("/"))
            sb = score(words, base)
            if sb < 0:
                if score(words, p) < 0:
                    continue
                sc = 50 - p.count("/") * 3
            else:
                sc = sb * 3 - p.count("/") * 4 + (15 if is_dir else 0)
            res.append((sc, p, is_dir, base))
    res.sort(key=lambda x: (-x[0], len(x[1])))
    items = []
    for sc, p, is_dir, base in res[:40]:
        full = os.path.join(HOME, p.rstrip("/"))
        parent = os.path.dirname(p.rstrip("/"))
        items.append({"type": "file", "glyph": "󰉋" if is_dir else glyph_for(base), "title": base,
                      "sub": "~/" + parent if parent else "~", "path": full, "dir": is_dir})
    return items


def glyph_for(name):
    ext = name.rsplit(".", 1)[-1].lower() if "." in name else ""
    return {"pdf": "󰈦", "png": "󰈟", "jpg": "󰈟", "jpeg": "󰈟", "webp": "󰈟", "gif": "󰈟", "svg": "󰜡",
            "mp4": "󰈫", "mkv": "󰈫", "webm": "󰈫", "mp3": "󰈣", "flac": "󰈣", "ogg": "󰈣", "wav": "󰈣",
            "zip": "󰗄", "tar": "󰗄", "gz": "󰗄", "xz": "󰗄", "7z": "󰗄", "py": "󰌠", "js": "󰌞", "ts": "󰛦",
            "qml": "󰈮", "lua": "󰢱", "sh": "󰆍", "md": "󰍔", "txt": "󰈙", "json": "󰘦", "docx": "󰈬",
            "odt": "󰈬", "xlsx": "󰈛", "ods": "󰈛", "pptx": "󰈧", "c": "󰙱", "cpp": "󰙲", "rs": "󱘗",
            "java": "󰬷", "kt": "󱈙", "html": "󰌝", "css": "󰌜"}.get(ext, "󰈔")


# ---------- proyectos ----------
def projects(q):
    ensure_index()
    with open(RIDX, encoding="utf-8", errors="surrogateescape") as f:
        repos = [l.rstrip("\n") for l in f if l.strip()]
    for extra in (os.path.join(HOME, ".config/nvim"), os.path.join(HOME, "dotfiles")):
        if os.path.isdir(extra) and extra not in repos:
            repos.append(extra)
    q = q.lower().strip()
    res = []
    for r in repos:
        if not os.path.isdir(r):
            continue
        name = os.path.basename(r)
        rel = "~/" + os.path.relpath(r, HOME)
        sc = 0 if not q else max(score(q, name) * 2, score(q, rel))
        if q and sc < 0:
            continue
        mt = 0
        for p in (".git/index", ".git/HEAD", ".git/FETCH_HEAD", "HEAD"):
            try:
                mt = max(mt, os.path.getmtime(os.path.join(r, p)))
            except OSError:
                pass
        res.append((sc, mt, name, rel, r))
    res.sort(key=lambda x: (-x[0], -x[1]))
    return [{"type": "project", "glyph": "󰊢", "title": n, "sub": rel + "   " + ago(mt), "path": r}
            for sc, mt, n, rel, r in res[:30]]


def ago(t):
    if not t:
        return ""
    d = time.time() - t
    return "now" if d < 3600 else f"{int(d // 3600)} h ago" if d < 86400 else f"{int(d // 86400)} d ago"


# ---------- Zen ----------
def zen_profile():
    base = os.path.join(HOME, ".zen")
    try:
        txt = open(os.path.join(base, "profiles.ini")).read()
    except OSError:
        return None
    m = re.search(r"^\[Install[^\]]*\][^\[]*?^Default=(.+)$", txt, re.M)
    if m and os.path.isdir(os.path.join(base, m.group(1).strip())):
        return os.path.join(base, m.group(1).strip())
    m = re.search(r"^Path=(.+)\n(?:.*\n)*?Default=1", txt, re.M)
    return os.path.join(base, m.group(1).strip()) if m else None


def lz4_block(src, size):
    dst = bytearray()
    i, n = 0, len(src)
    while i < n:
        tok = src[i]; i += 1
        lit = tok >> 4
        if lit == 15:
            while True:
                b = src[i]; i += 1; lit += b
                if b != 255:
                    break
        dst += src[i:i + lit]; i += lit
        if i >= n:
            break
        off = src[i] | (src[i + 1] << 8); i += 2
        ml = tok & 15
        if ml == 15:
            while True:
                b = src[i]; i += 1; ml += b
                if b != 255:
                    break
        ml += 4
        start = len(dst) - off
        for k in range(ml):
            dst.append(dst[start + k])
    return bytes(dst[:size])


def mozlz4(path):
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] != b"mozLz40\0":
        raise ValueError("not mozlz4")
    return json.loads(lz4_block(data[12:], int.from_bytes(data[8:12], "little")))


def zen_tabs(prof):
    # la sesión (~300 KB comprimidos) cuesta ~150 ms en Python puro: se cachea por mtime
    srcs = [os.path.join(prof, n) for n in ("sessionstore-backups/recovery.jsonlz4", "zen-sessions.jsonlz4")]
    key = [os.path.getmtime(p) if os.path.exists(p) else 0 for p in srcs]
    cache = os.path.join(CACHE, "zen-tabs.json")
    try:
        c = json.load(open(cache))
        if c["key"] == key:
            return c["tabs"]
    except Exception:
        pass
    tabs = _zen_tabs(srcs)
    try:
        os.makedirs(CACHE, exist_ok=True)
        with open(cache + ".tmp", "w") as f:
            json.dump({"key": key, "tabs": tabs}, f)
        os.chmod(cache + ".tmp", 0o600)
        os.replace(cache + ".tmp", cache)
    except OSError:
        pass
    return tabs


def _zen_tabs(srcs):
    tabs = []
    for p in srcs:
        if not os.path.exists(p):
            continue
        try:
            s = mozlz4(p)
        except Exception:
            continue
        wins = s.get("windows") or []
        cand = [t for w in wins for t in (w.get("tabs") or [])] or (s.get("tabs") or [])
        for t in cand:
            ents = t.get("entries") or []
            if not ents:
                continue
            e = ents[max(0, min(len(ents), t.get("index", len(ents))) - 1)]
            url = e.get("url", "")
            if url.startswith(("about:", "chrome:", "moz-extension:")):
                continue
            tabs.append({"url": url, "title": e.get("title") or url, "last": t.get("lastAccessed", 0)})
        if tabs:
            break
    seen, uniq = set(), []
    for t in sorted(tabs, key=lambda t: -t["last"]):
        if t["url"] not in seen:
            seen.add(t["url"]); uniq.append(t)
    return uniq


def zen(q):
    prof = zen_profile()
    if not prof:
        return []
    ql = q.lower().strip()
    items = []
    seen = set()
    for t in zen_tabs(prof):
        sc = 2000 if not ql else max(score(ql, t["title"]) * 2, score(ql, t["url"]))
        if sc < 0:
            continue
        seen.add(t["url"])
        items.append((sc + 300, {"type": "zen", "glyph": "󰓩", "title": t["title"], "sub": "Tab · " + host(t["url"]),
                                 "url": t["url"], "tab": True}))
    try:
        db = sqlite3.connect("file:" + os.path.join(prof, "places.sqlite").replace("?", "%3f") + "?immutable=1",
                             uri=True, timeout=0.5)
        bm = db.execute("""SELECT b.title, p.url, p.title, p.frecency FROM moz_bookmarks b
                           JOIN moz_places p ON p.id = b.fk WHERE b.type = 1""").fetchall()
        for bt, url, pt, fr in bm:
            title = bt or pt or url
            if url in seen or url.startswith("place:"):
                continue
            sc = (fr or 0) / 100 if not ql else max(score(ql, title) * 2, score(ql, url))
            if sc < 0:
                continue
            seen.add(url)
            items.append((sc + 150, {"type": "zen", "glyph": "󰃀", "title": title, "sub": "Bookmark · " + host(url), "url": url}))
        if ql:
            like = "%" + ql.split()[0].replace("%", "") + "%"
            hist = db.execute("""SELECT url, title, frecency FROM moz_places WHERE (url LIKE ? OR title LIKE ?)
                                 AND hidden = 0 AND frecency > 0 ORDER BY frecency DESC LIMIT 200""", (like, like)).fetchall()
            for url, title, fr in hist:
                if url in seen:
                    continue
                sc = max(score(ql, title or ""), score(ql, url))
                if sc < 0:
                    continue
                seen.add(url)
                items.append((sc + min(100, (fr or 0) / 50), {"type": "zen", "glyph": "󰋚", "title": title or url,
                                                               "sub": "History · " + host(url), "url": url}))
        db.close()
    except sqlite3.Error:
        pass
    items.sort(key=lambda x: -x[0])
    return [i for _, i in items[:40]]


def host(url):
    m = re.match(r"^\w+://([^/]+)", url)
    return m.group(1) if m else url[:40]


# ---------- emojis + Nerd Font ----------
EMOJI_RANGES = [(0x1F300, 0x1F5FF), (0x1F600, 0x1F64F), (0x1F680, 0x1F6FF), (0x1F900, 0x1F9FF),
                (0x1FA70, 0x1FAFF), (0x2600, 0x26FF), (0x2700, 0x27BF), (0x2190, 0x21FF), (0x2200, 0x22FF),
                (0x2300, 0x23FF), (0x25A0, 0x25FF), (0x2500, 0x257F), (0x2580, 0x259F)]


def build_glyphs():
    os.makedirs(CACHE, exist_ok=True)
    rows = []
    for a, b in EMOJI_RANGES:
        kind = "emoji" if a >= 0x1F000 or 0x2600 <= a <= 0x27BF else "symbol"
        for c in range(a, b + 1):
            n = unicodedata.name(chr(c), "")
            if n:
                rows.append(f"{chr(c)}\t{n.lower()}\t{kind}")
    try:
        from fontTools.ttLib import TTFont
        font = next((p for p in ("/usr/share/fonts/TTF/JetBrainsMonoNerdFontMono-Regular.ttf",
                                 "/usr/share/fonts/TTF/JetBrainsMonoNerdFont-Regular.ttf") if os.path.exists(p)), None)
        if font:
            for c, n in TTFont(font, lazy=True).getBestCmap().items():
                if 0xE000 <= c <= 0xF8FF or c >= 0xF0000:
                    rows.append(f"{chr(c)}\t{n.replace('_', ' ').replace('-', ' ')}\tnf {n.split('-')[0]}")
    except Exception:
        pass
    with open(GIDX, "w", encoding="utf-8") as f:
        f.write("\n".join(rows) + "\n")


def glyphs(q):
    if not os.path.exists(GIDX):
        build_glyphs()
    ql = q.lower().strip()
    if not ql:
        return []
    res = []
    with open(GIDX, encoding="utf-8") as f:
        for line in f:
            ch, name, kind = line.rstrip("\n").split("\t")
            sc = score(ql, name)
            if sc < 0:
                continue
            sc += 30 if kind == "emoji" else 0
            res.append((sc - len(name) / 4, ch, name, kind))
    res.sort(key=lambda x: -x[0])
    return [{"type": "glyph", "glyph": ch, "title": name, "text": ch,
             "sub": ("Emoji" if kind == "emoji" else "Symbol" if kind == "symbol" else "Nerd Font " + kind[3:])
                    + "   U+%04X" % ord(ch), "emoji": kind == "emoji"} for _, ch, name, kind in res[:60]]


# ---------- eventos en lenguaje natural ----------
DOW = {"lunes": 0, "martes": 1, "miercoles": 2, "miércoles": 2, "jueves": 3, "viernes": 4, "sabado": 5, "sábado": 5,
       "domingo": 6, "monday": 0, "tuesday": 1, "wednesday": 2, "thursday": 3, "friday": 4, "saturday": 5, "sunday": 6,
       "lun": 0, "mar": 1, "mie": 2, "mié": 2, "jue": 3, "vie": 4, "sab": 5, "sáb": 5, "dom": 6,
       "mon": 0, "tue": 1, "wed": 2, "thu": 3, "fri": 4, "sat": 5, "sun": 6}
MONTHS = {m: i + 1 for i, ms in enumerate([("enero", "january", "jan", "ene"), ("febrero", "february", "feb"),
          ("marzo", "march"), ("abril", "april", "apr", "abr"), ("mayo", "may"), ("junio", "june", "jun"),
          ("julio", "july", "jul"), ("agosto", "august", "aug", "ago"), ("septiembre", "september", "sep", "sept"),
          ("octubre", "october", "oct"), ("noviembre", "november", "nov"), ("diciembre", "december", "dec", "dic")])
          for m in ms}
FILLER = {"el", "la", "a", "las", "de", "del", "on", "at", "the", "this", "este", "esta", "próximo", "proximo",
          "next", "que", "viene"}


def parse_event(text, today=None):
    today = today or dt.date.today()
    toks = text.strip().split()
    date, time_, used = None, "", set()
    low = [t.lower().strip(",.") for t in toks]
    i = 0
    while i < len(low):
        w = low[i]
        nxt = low[i + 1] if i + 1 < len(low) else ""
        if date is None:
            if w in ("hoy", "today"):
                date = today; used.add(i)
            elif w in ("mañana", "manana", "tomorrow") and not (i > 0 and low[i - 1] in ("por", "de", "la")):
                date = today + dt.timedelta(days=1); used.add(i)
            elif w == "pasado" and nxt in ("mañana", "manana"):
                date = today + dt.timedelta(days=2); used |= {i, i + 1}; i += 1
            elif w in DOW:
                d = (DOW[w] - today.weekday()) % 7 or 7
                if i > 0 and low[i - 1] in ("next", "próximo", "proximo") and d < 7:
                    d += 0
                date = today + dt.timedelta(days=d); used.add(i)
            elif re.fullmatch(r"\d{1,2}[/.-]\d{1,2}([/.-]\d{2,4})?", w):
                p = re.split(r"[/.-]", w)
                y = int(p[2]) + (2000 if len(p) > 2 and len(p[2]) == 2 else 0) if len(p) > 2 else today.year
                try:
                    date = dt.date(y, int(p[1]), int(p[0]))
                    if len(p) == 2 and date < today:
                        date = date.replace(year=y + 1)
                    used.add(i)
                except ValueError:
                    pass
            elif re.fullmatch(r"\d{4}-\d{2}-\d{2}", w):
                try:
                    date = dt.date.fromisoformat(w); used.add(i)
                except ValueError:
                    pass
            elif re.fullmatch(r"\d{1,2}", w) and (nxt in MONTHS or (nxt == "de" and i + 2 < len(low) and low[i + 2] in MONTHS)):
                mi = i + 1 if nxt in MONTHS else i + 2
                try:
                    date = dt.date(today.year, MONTHS[low[mi]], int(w))
                    if date < today:
                        date = date.replace(year=today.year + 1)
                    used |= set(range(i, mi + 1)); i = mi
                except ValueError:
                    pass
            elif w in MONTHS and re.fullmatch(r"\d{1,2}", nxt):
                try:
                    date = dt.date(today.year, MONTHS[w], int(nxt))
                    if date < today:
                        date = date.replace(year=today.year + 1)
                    used |= {i, i + 1}; i += 1
                except ValueError:
                    pass
        if not time_ and i not in used:
            m = re.fullmatch(r"(\d{1,2})(?::|h|\.)?(\d{2})?(am|pm|h)?", w)
            prev = low[i - 1] if i > 0 else ""
            explicit = prev in ("a", "las", "at", "@") or (m and (m.group(2) or m.group(3)))
            # un número suelto cuenta como hora si va tras la fecha o con "a las"/"at" (no "3 libros")
            # …o al final del todo con fecha ya puesta ("hoy gym 19")
            if m and (explicit or (date is not None and ((i - 1) in used or i == len(low) - 1))):
                h, mi_ = int(m.group(1)), int(m.group(2) or 0)
                if m.group(3) == "pm" and h < 12:
                    h += 12
                if m.group(3) == "am" and h == 12:
                    h = 0
                if h < 24 and mi_ < 60:
                    time_ = f"{h:02d}:{mi_:02d}"; used.add(i)
                    if prev in ("a", "las", "at", "@"):
                        used.add(i - 1)
                        if prev == "las" and i > 1 and low[i - 2] == "a":
                            used.add(i - 2)
        i += 1
    title_toks = [t for k, t in enumerate(toks) if k not in used]
    while title_toks and title_toks[0].lower() in FILLER:
        title_toks.pop(0)
    while title_toks and title_toks[-1].lower() in FILLER:
        title_toks.pop()
    title = " ".join(title_toks).strip(" ,.-")
    if date is None:
        date = today if not time_ or dt.datetime.now().strftime("%H:%M") < time_ else today + dt.timedelta(days=1)
        guessed = True
    else:
        guessed = False
    ok = bool(title)
    names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    rel = {0: "Today", 1: "Tomorrow"}.get((date - today).days, names[date.weekday()] + " " + date.strftime("%-d %b"))
    human = rel + (" " + time_ if time_ else " · all day")
    return {"ok": ok, "date": date.isoformat(), "time": time_, "title": title, "human": human, "guessed": guessed}


def event(text):
    if not text.strip():
        return []
    e = parse_event(text)
    if not e["ok"]:
        return [{"type": "none", "glyph": "󰃭", "title": "Add a title", "sub": e["human"]}]
    return [{"type": "event", "glyph": "󰃭", "title": e["title"], "text": text,
             "sub": "Add event · " + e["human"] + (" (no date given)" if e["guessed"] else "")}]


def event_add(text):
    e = parse_event(text)
    if not e["ok"]:
        return 1
    arg = (e["time"] + " " if e["time"] else "") + e["title"]
    r = subprocess.run([sys.executable, AGENDA, "add", e["date"], arg], capture_output=True, text=True)
    subprocess.Popen(["notify-send", "-a", "Calendar", "-i", "x-office-calendar", "Event added",
                      e["title"] + " — " + e["human"]], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return r.returncode


def main():
    if len(sys.argv) < 2:
        print(__doc__ or open(__file__).read().split("\nimport")[0]); return 2
    cmd, arg = sys.argv[1], " ".join(sys.argv[2:])
    if cmd == "index":
        if stale(FIDX) or stale(RIDX):
            build_index()
        if not os.path.exists(GIDX) or stale(GIDX, 7 * 86400):
            build_glyphs()
        return 0
    if cmd == "event-add":
        return event_add(arg)
    fn = {"files": files, "projects": projects, "zen": zen, "glyphs": glyphs, "event": event}.get(cmd)
    if not fn:
        sys.stderr.write("usage: launcher-backend.py files|projects|zen|glyphs|event|event-add|index QUERY\n"); return 2
    try:
        out(arg, fn(arg))
    except Exception as e:
        out(arg, [{"type": "none", "glyph": "󰀦", "title": "Error", "sub": str(e)[:120]}])
    return 0


if __name__ == "__main__":
    sys.exit(main())
