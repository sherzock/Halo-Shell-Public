#!/usr/bin/env python3
"""startpage.py [--data] — the browser start page (Zen new tab + home), in HALO (2026-11-25).

The old rice's page (Tamzen, the spinning X, the blurred wallpaper) rebuilt in HALO's look — the same
data and keys: a desktop-like composition on the theme's ground (dark ink / light paper, by
~/.local/state/halo/theme), "[go] NEW / TAB." in the corners like GRUB's "CHOOSE / A SYSTEM.", the clock
in Inter Tight 800 with the date in Instrument Serif, the eclipse (it blooms and breathes once on open,
then rests: no endless motion), a "□ search?" box like the lock's, and lettered columns A. sites,
B. next, C. week in JetBrains Mono labels. The accent is the theme's (themes/halo/info.json).

Writes ~/.cache/startpage/:
  index.html  the page (theme colours baked in)
  data.js     window.SP = {weather, agenda, sites}; the page re-reads it every 5 min
  fonts/      HALO's fonts (~/.local/share/fonts/halo): Firefox only lets a file:// page load files
              from its own folder, so they are copied next to it

--data only refreshes data.js (startpage.timer, every 15 min). Without it everything is rebuilt;
wallpaper.sh apply and apply-theme.sh (old and HALO's) call it.

Optional settings.json → "startpage": {"search": "https://duckduckgo.com/?q=%s",
  "links": [{"name": "github", "url": "https://github.com"}, ...]}   (links: else the 8 most
  visited sites from Zen's history)
"""
import datetime, html, json, os, re, shutil, sqlite3, subprocess, sys, tempfile

HOME = os.path.expanduser("~")
BASE = f"{HOME}/.config/hypr"
OUT = f"{HOME}/.cache/startpage"
W = f"{HOME}/.config/quickshell/halo/backends"
HF = f"{HOME}/.local/share/fonts/halo"
FONTS = {
    "InterTight": f"{HF}/InterTight[wght].ttf",
    "JetBrainsMono": f"{HF}/JetBrainsMono[wght].ttf",
    "InstrumentSerif": f"{HF}/InstrumentSerif-Regular.ttf",
}


# demo (2026-11-25, README captures): $XDG_RUNTIME_DIR/halo-demo exists → sample sites instead of the
# history and the user "halo" (the agenda backend shows sample events then too, the weather no city)
DEMO = os.path.exists(os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "halo-demo"))
DEMO_SITES = [{"name": n, "url": "https://" + n} for n in
              ("github.com", "reddit.com/r/unixporn", "wiki.archlinux.org", "youtube.com",
               "news.ycombinator.com", "open.spotify.com", "quickshell.org", "wiki.hypr.land")]


def settings():
    try:
        return json.load(open(f"{BASE}/settings.json")).get("startpage", {})
    except (OSError, json.JSONDecodeError):
        return {}


def run_json(cmd):
    try:
        return json.loads(subprocess.run(cmd, capture_output=True, text=True, timeout=20).stdout)
    except Exception:
        return {}


def palette():
    """HALO's tokens for the theme's mode (common/Theme.qml), the accent from themes/halo/info.json."""
    # the mode (2026-11-25): HALO_MODE from apply-theme.sh first — the theme centre writes
    # ~/.local/state/halo/theme only AFTER the apps, so reading it here raced and the page kept the old mode;
    # then .current_theme (written first by the theme centre), then the state file
    mode = os.environ.get("HALO_MODE", "")
    for f in (f"{BASE}/.current_theme", f"{HOME}/.local/state/halo/theme"):
        if mode in ("dark", "light"):
            break
        try:
            mode = open(f).read().strip().removeprefix("wall-")
        except OSError:
            mode = ""
    if mode not in ("dark", "light"):
        mode = "dark"
    light = mode == "light"
    pal = ({"bg": "e9e9ee", "fg": "141418", "soft": "2a2a33", "dim": "3c3c46", "faint": "6b6b79",
            "peri": "5b5ef0", "lilac": "a9a6ff", "disc": "141418", "ring": "5b5ef0", "mode": "light"} if light else
           {"bg": "040406", "fg": "f4f2ff", "soft": "d6d3f0", "dim": "a9a6c8", "faint": "6f6c8c",
            "peri": "6b6ef5", "lilac": "c9c4ff", "disc": "000000", "ring": "f4f2ff", "mode": "dark"})
    try:
        info = json.load(open(f"{BASE}/themes/halo/info.json"))
        if info.get("mode") == pal["mode"]:
            acc = info.get("accent", {})
            pal["peri"] = acc.get("peri", "#" + pal["peri"]).lstrip("#")
            pal["lilac"] = acc.get("lilac", "#" + pal["lilac"]).lstrip("#")
            if light:
                pal["ring"] = pal["peri"]
    except (OSError, ValueError):
        pass
    return pal


def zen_profile():
    try:
        ini = open(f"{HOME}/.zen/profiles.ini").read()
        m = re.search(r"^\[Install[^\]]*\][^\[]*?^Default=(.+)$", ini, re.M)
        return f"{HOME}/.zen/{m[1].strip()}" if m else None
    except OSError:
        return None


def top_sites(n=8):
    """The most visited hosts in Zen's history (a copy of places.sqlite: Zen keeps it locked)."""
    prof = zen_profile()
    if not prof or not os.path.exists(f"{prof}/places.sqlite"):
        return []
    with tempfile.TemporaryDirectory() as d:
        for ext in ("", "-wal"):
            if os.path.exists(f"{prof}/places.sqlite{ext}"):
                shutil.copy(f"{prof}/places.sqlite{ext}", f"{d}/p.sqlite{ext}")
        try:
            db = sqlite3.connect(f"{d}/p.sqlite")
            rows = db.execute("SELECT url, frecency FROM moz_places WHERE frecency > 0 AND hidden = 0 "
                              "AND url LIKE 'http%' ORDER BY frecency DESC LIMIT 400").fetchall()
            db.close()
        except sqlite3.Error:
            return []
    seen, out = set(), []
    for url, _ in rows:
        host = re.sub(r"^www\.", "", re.sub(r"^https?://([^/:]+).*", r"\1", url))
        if host in seen or host in ("localhost", "127.0.0.1") or re.match(r"(accounts|login|auth)\.", host):
            continue
        seen.add(host)
        out.append({"name": host, "url": f"https://{host}"})
        if len(out) == n:
            break
    return out


def agenda(n=4):
    days = run_json([f"{W}/agenda-backend.py"]).get("days", {})
    today = datetime.date.today().isoformat()
    ev = [e for d in sorted(days) if d >= today for e in sorted(days[d], key=lambda e: e.get("time") or "")]
    return [{"date": e["date"], "time": e.get("time", ""), "title": e.get("title", "")} for e in ev[:n]]


def write_data():
    st = settings()
    w = run_json([f"{W}/weather-backend.py"])
    data = {
        "weather": None if not w or "error" in w else {
            "loc": w.get("loc", ""), "now": w.get("now", {}),
            "days": [{k: d.get(k) for k in ("d", "max", "min", "rain")} for d in w.get("days", [])[:4]]},
        "agenda": agenda(),
        "sites": DEMO_SITES if DEMO else st.get("links") or top_sites(),
        "updated": datetime.datetime.now().strftime("%H:%M"),
    }
    tmp = f"{OUT}/data.js.tmp"
    with open(tmp, "w") as f:
        f.write("window.SP = " + json.dumps(data, ensure_ascii=False) + ";\n")
    os.replace(tmp, f"{OUT}/data.js")


def copy_if_newer(src, dst):
    if os.path.exists(src) and (not os.path.exists(dst) or os.path.getmtime(src) > os.path.getmtime(dst)):
        shutil.copy2(src, dst)


def write_assets():
    os.makedirs(f"{OUT}/fonts", exist_ok=True)
    for name, src in FONTS.items():
        copy_if_newer(src, f"{OUT}/fonts/{name}.ttf")
    for old in ("x.gif", "x.png", "bg.jpg", "bg.src"):          # the old rice's page
        try:
            os.remove(f"{OUT}/{old}")
        except OSError:
            pass
    for old in ("TamzenBar", "Tamzen20", "Tamzen20b", "Tamzen16"):
        try:
            os.remove(f"{OUT}/fonts/{old}.ttf")
        except OSError:
            pass


def write_page(pal):
    st = settings()
    search = st.get("search", "https://duckduckgo.com/?q=%s")
    host = (open("/etc/hostname").read().strip() if os.path.exists("/etc/hostname") else "") or "halo"
    page = TEMPLATE
    for k, v in pal.items():
        page = page.replace(f"@{k.upper()}@", v)
    page = (page.replace("@SEARCH@", json.dumps(search))
                .replace("@HOST@", html.escape(host.lower()))
                .replace("@USER@", html.escape("halo" if DEMO else os.environ.get("USER", ""))))
    tmp = f"{OUT}/index.html.tmp"
    open(tmp, "w").write(page)
    os.replace(tmp, f"{OUT}/index.html")


TEMPLATE = open(os.path.join(os.path.dirname(os.path.realpath(__file__)), "startpage.html")).read()


def main():
    os.makedirs(OUT, exist_ok=True)
    if "--data" not in sys.argv[1:]:
        write_assets()
        write_page(palette())
    write_data()


if __name__ == "__main__":
    main()
