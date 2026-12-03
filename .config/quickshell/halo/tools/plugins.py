#!/usr/bin/env python3
"""plugins.py — HALO plugins (2026-12-03, v2 the same day). `halo plugin …` runs it.

  halo plugin list                  installed plugins (on / off) and the ones HALO ships that aren't installed
  halo plugin install ID|--defaults one HALO ships (halo/plugins/ID) → a link in ~/.config/halo/plugins
  halo plugin uninstall ID          remove that link (your own plugins: delete their folder yourself)
  halo plugin enable|disable ID     on / off without uninstalling (settings.json plugins.off)
  halo plugin new NAME [--desktop]  a working example of your own to start from
  halo plugin run ID                start a plugin's app (its own process)
  halo plugin cost                  memory with and without your plugins (needs sway: tools/mem-probe.sh)
  plugins.py json                   what the shell reads (common/Plugins.qml)
  plugins.py sync                   rewrite ~/.config/hypr/plugins.lua (keys, window rules, panels) and tell
                                    Hyprland and the shell; every command above that changes something runs it
  plugins.py migrate [--only A,B]   once per user (startup.sh): the pieces that became plugins get installed;
                                    --only (install.sh's chooser): just those, "" = none
  plugins.py shipped                id, default 1/0, name, description of each plugin HALO ships (tab-separated)
  plugins.py needs A,B              what those plugins need (check-deps.sh --plugins reads it)

A plugin is a folder ~/.config/halo/plugins/ID/ (lowercase id) with plugin.json and its files. Everything a
plugin adds lives there and goes when it is uninstalled or off: nothing of it stays in the shell.
  {"name": "…", "description": "…",
   "bar":     {"qml": "Bar.qml", "zone": "start" | "end"}          a bar module (bar.start / bar.end: plugin:ID)
   "desktop": {"qml": "Clock.qml", "x": 64, "y": 92, "delay": 0}   a desktop widget; x / y in the 1440 × 900
              ("right" / "bottom" instead measure from that edge)  mockup frame; none = bottom-left stack
   "panel":   {"qml": "Panel.qml", "layer": "plugin-ID"}           a panel in the shell, loaded on first use;
              IPC: quickshell ipc -c halo call plugin toggle ID ARG | close ID; its layer closes on a click outside
   "app":     {"qml": "shell.qml"} | {"run": "script.sh"}          its own process: halo plugin run ID
   "keys":    [{"desc": "Tools: …", "keys": "$MOD + K", "run": "app" | "panel" | "script.sh", "args": ["word"]}]
              (Settings → Keys can change them like HALO's own)
   "rules":   [{"title": "^(Repo.*)$", "class": "^(org.quickshell)$", "float": true, "size": "1760 1060", "center": true}]  for its app's window
   "settings":[{"key": "lyrics", "type": "bool"|"seg"|"text"|"slider", "default": …, "label": "…",
                "values": […], "labels": {…}, "min": 0, "max": 10, "step": 1}]
              → shown in Settings → Plugins while installed and on; saved as plugins.ID.KEY
   "handles": ["island-music"],                                    jobs the shell hands to whoever has them
   "needs":   [{"cmd": "cava", "pkg": "cava", "what": "the bars"},  what it needs that HALO itself doesn't (2026-12-03):
               {"write": "/dev/uinput", "what": "…", "fix": "…"}]   a command (Arch's package name) or a device to
              write; install.sh asks for them in its plugin step, check-deps.sh --plugins=A,B lists them, halo
              plugin install / list and Settings → Plugins say what's missing}
A bar item may set `away: true` (nothing to show now): its slot takes no room.
Old manifests ({"kind": "bar"|"desktop", "entry": "Main.qml"}) still load.
QML: bar / desktop items get `halo` (theme, sizes, `cfg` = this plugin's settings, …); the plugins HALO ships
also import ../../common, since their real folder is inside the shell. A plugin is code: install only what you
trust.
"""
import json, os, re, subprocess, sys

HOME = os.path.expanduser("~")
DIR = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config"), "halo/plugins")
SETTINGS = os.path.join(HOME, ".config/hypr/settings.json")
HYPR_OUT = os.path.join(HOME, ".config/hypr/plugins.lua")
HERE = os.path.dirname(os.path.abspath(__file__))
SHIPPED = os.path.realpath(os.path.join(HERE, "..", "plugins"))
STATE = os.path.join(HOME, ".local/state/halo")
DEFAULTS = ["visualizer", "clock", "nowplaying", "commits", "repo"]
ID = re.compile(r"^[a-z0-9][a-z0-9-]{0,31}$")
FILE = re.compile(r"^[A-Za-z0-9_-]+\.(qml|sh|py)$")
TYPES = {"bool", "seg", "text", "slider"}


def die(msg):
    print(f"halo plugin: {msg}", file=sys.stderr)
    sys.exit(1)


# ---------- manifests ----------
def check(d, path):
    """the manifest, normalised, or an error string"""
    try:
        m = json.load(open(os.path.join(path, "plugin.json")))
    except (OSError, ValueError) as e:
        return f"plugin.json: {e.__class__.__name__}"
    if not isinstance(m, dict):
        return "plugin.json is not an object"
    name = m.get("name")
    if not isinstance(name, str) or not 0 < len(name) <= 40:
        return "name: 1–40 characters"
    if m.get("kind") in ("bar", "desktop"):   # v1
        m = dict(m, **{m["kind"]: {"qml": m.get("entry", "Main.qml")}})
    real = os.path.realpath(path)
    url = lambda f: "file://" + os.path.join(real, f)

    def qml(spec, field):
        if isinstance(spec, str):
            spec = {"qml": spec}
        if not isinstance(spec, dict) or not isinstance(spec.get("qml"), str) or not FILE.match(spec["qml"]) \
                or not spec["qml"].endswith(".qml") or not os.path.isfile(os.path.join(path, spec["qml"])):
            raise ValueError(f"{field}: a .qml file of the folder")
        return spec

    def script(f, field):
        if not isinstance(f, str) or not FILE.match(f) or not os.path.isfile(os.path.join(path, f)):
            raise ValueError(f"{field}: a script of the folder")
        return os.path.join(real, f)

    desc = m.get("description", "")
    out = {"id": d, "name": name, "description": desc if isinstance(desc, str) else "",
           "bundled": real.startswith(SHIPPED + os.sep), "dir": real}
    try:
        if "bar" in m:
            b = qml(m["bar"], "bar")
            out["bar"] = {"url": url(b["qml"]), "zone": "start" if b.get("zone") == "start" else "end"}
        if "desktop" in m:
            s = qml(m["desktop"], "desktop")
            out["desktop"] = {"url": url(s["qml"])}
            for k in ("x", "y", "right", "bottom", "delay", "lofiDim"):
                if isinstance(s.get(k), (int, float)) and not isinstance(s.get(k), bool):
                    out["desktop"][k] = s[k]
        if "panel" in m:
            p = qml(m["panel"], "panel")
            layer = p.get("layer", "plugin-" + d)
            if not isinstance(layer, str) or not re.fullmatch(r"[a-z0-9-]{1,40}", layer):
                raise ValueError("panel.layer: lowercase letters, digits, -")
            out["panel"] = {"url": url(p["qml"]), "layer": layer}
        if "app" in m:
            a = m["app"]
            if isinstance(a, dict) and "run" in a:
                out["app"] = {"run": script(a["run"], "app.run")}
            else:
                out["app"] = {"qml": os.path.join(real, qml(a, "app")["qml"])}
        keys = m.get("keys", [])
        if not isinstance(keys, list):
            raise ValueError("keys: a list")
        out["keys"] = []
        for k in keys:
            if not isinstance(k, dict) or not isinstance(k.get("desc"), str) or not 0 < len(k["desc"]) <= 80 \
                    or not isinstance(k.get("keys"), str) or not re.fullmatch(r"[$A-Za-z0-9_ +]{1,40}", k["keys"]):
                raise ValueError("keys: {desc, keys, run}")
            run = k.get("run", "app")
            if run in ("app", "panel") and run not in out:
                raise ValueError(f"keys: run {run!r} but the plugin has no {run}")
            args = k.get("args", [])
            if not isinstance(args, list) or not all(isinstance(a, str) and re.fullmatch(r"[A-Za-z0-9_.:=-]{1,40}", a) for a in args):
                raise ValueError("keys.args: plain words")
            out["keys"].append({"desc": k["desc"], "keys": k["keys"],
                                "run": run if run in ("app", "panel") else " ".join([script(run, "keys.run")] + args)})
        out["rules"] = []
        for r in m.get("rules", []) if isinstance(m.get("rules", []), list) else []:
            if isinstance(r, dict) and isinstance(r.get("title"), str) and len(r["title"]) < 120:
                rr = {"title": r["title"], "float": r.get("float") is True, "center": r.get("center") is True}
                if isinstance(r.get("class"), str) and len(r["class"]) < 120:
                    rr["class"] = r["class"]
                if isinstance(r.get("size"), str) and re.fullmatch(r"\d{2,5} \d{2,5}", r["size"]):
                    rr["size"] = r["size"]
                out["rules"].append(rr)
        out["settings"] = []
        for s in m.get("settings", []) if isinstance(m.get("settings", []), list) else []:
            if not isinstance(s, dict) or not isinstance(s.get("key"), str) \
                    or not re.fullmatch(r"[a-z][a-zA-Z0-9_]{0,30}", s["key"]) or s.get("type") not in TYPES or "default" not in s:
                raise ValueError("settings: {key, type, default, label}")
            out["settings"].append({k: s[k] for k in ("key", "type", "default", "label", "values", "labels",
                                                      "min", "max", "step", "unit") if k in s})
        out["needs"] = []
        for n in m.get("needs", []) if isinstance(m.get("needs", []), list) else []:
            if not isinstance(n, dict) or not isinstance(n.get("what"), str):
                raise ValueError("needs: {cmd, pkg, what} or {write, what, fix}")
            if isinstance(n.get("cmd"), str) and re.fullmatch(r"[A-Za-z0-9_.+-]{1,40}", n["cmd"]) \
                    and isinstance(n.get("pkg"), str) and re.fullmatch(r"[A-Za-z0-9_.+-]{1,60}", n["pkg"]):
                out["needs"].append({"cmd": n["cmd"], "pkg": n["pkg"], "what": n["what"][:80]})
            elif isinstance(n.get("write"), str) and re.fullmatch(r"/dev/[a-z0-9/_-]{1,40}", n["write"]):
                out["needs"].append({"write": n["write"], "what": n["what"][:80], "fix": str(n.get("fix", ""))[:200]})
            else:
                raise ValueError("needs: {cmd, pkg, what} or {write, what, fix}")
        h = m.get("handles", [])
        out["handles"] = [x for x in h if isinstance(x, str)] if isinstance(h, list) else []
    except ValueError as e:
        return str(e)
    if not any(k in out for k in ("bar", "desktop", "panel", "app")):
        return "nothing to load: bar, desktop, panel or app"
    return out


def missing(m):
    """what of a manifest's needs isn't there now: ["cava (package cava)", …]"""
    import shutil
    out = []
    for n in m.get("needs", []):
        if "cmd" in n and not shutil.which(n["cmd"]):
            out.append(f"{n['cmd']} (package {n['pkg']}) — {n['what']}")
        elif "write" in n and not os.access(n["write"], os.W_OK):
            out.append(f"{n['write']} isn't writable for you — {n['what']}" + (f"; {n['fix']}" if n["fix"] else ""))
    return out


def scan():
    """[(id, manifest | error string)] of the installed ones"""
    out = []
    if not os.path.isdir(DIR):
        return out
    for d in sorted(os.listdir(DIR)):
        p = os.path.join(DIR, d)
        if d.startswith(".") or not os.path.isdir(p):
            continue
        out.append((d, check(d, p) if ID.match(d) else "folder name: lowercase letters, digits and - only (32 at most)"))
    return out


def shipped():
    """{id: manifest} that HALO ships"""
    out = {}
    if os.path.isdir(SHIPPED):
        for d in sorted(os.listdir(SHIPPED)):
            m = check(d, os.path.join(SHIPPED, d)) if ID.match(d) else None
            if isinstance(m, dict):
                out[d] = m
    return out


# ---------- settings.json ----------
def settings():
    try:
        return json.load(open(SETTINGS))
    except (OSError, ValueError):
        return {}


def save(s):
    tmp = SETTINGS + ".tmp"
    with open(tmp, "w") as f:
        json.dump(s, f, indent=2); f.write("\n")
    os.replace(tmp, SETTINGS)


def off_list(s):
    o = (s.get("plugins") if isinstance(s.get("plugins"), dict) else {}).get("off")
    return [x for x in o if isinstance(x, str)] if isinstance(o, list) else []


# ---------- telling the others ----------
def lua(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=False)   # "…" with \" and \\ escaped: a valid Lua string too
    if isinstance(v, list):
        return "{ " + ", ".join(lua(x) for x in v) + " }"
    return "{ " + ", ".join(f"{k} = {lua(x)}" for k, x in v.items()) + " }"


def sync():
    """plugins.lua for Hyprland (only installed + on), then Hyprland and the shell read it again"""
    off = off_list(settings())
    me = os.path.join(HERE, "plugins.py")
    binds, rules, layers = [], [], []
    for pid, m in scan():
        if isinstance(m, str) or pid in off:
            continue
        for k in m["keys"]:
            cmd = (f"python3 {me} run {pid}" if k["run"] == "app"
                   else f"quickshell ipc -c halo call plugin toggle {pid} ''" if k["run"] == "panel" else k["run"])
            binds.append({"desc": k["desc"], "keys": k["keys"], "cmd": cmd})
        for i, r in enumerate(m["rules"]):
            rules.append(dict(r, name=f"plugin-{pid}-{i}"))
        if "panel" in m:
            layers.append({"namespace": m["panel"]["layer"], "close": f"quickshell ipc -c halo call plugin close {pid}"})
    text = ("-- Generated by quickshell/halo/tools/plugins.py sync from the installed plugins: do not edit by hand\n"
            "return " + lua({"binds": binds, "rules": rules, "layers": layers}) + "\n")
    try:
        old = open(HYPR_OUT).read()
    except OSError:
        old = None
    if old != text:
        with open(HYPR_OUT + ".tmp", "w") as f:
            f.write(text)
        os.replace(HYPR_OUT + ".tmp", HYPR_OUT)
    for cmd in (["hyprctl", "eval", "apply_plugins()"] if os.environ.get("HYPRLAND_INSTANCE_SIGNATURE") else None,
                ["quickshell", "ipc", "-c", "halo", "call", "halo", "plugins"]):
        if cmd:
            try:
                subprocess.run(cmd, capture_output=True, timeout=5)
            except (OSError, subprocess.TimeoutExpired):
                pass


# ---------- commands ----------
def cmd_json(_):
    items = scan()
    off = off_list(settings())
    have = {pid for pid, _ in items}
    print(json.dumps({
        "ok": [dict(m, enabled=pid not in off, missing=missing(m)) for pid, m in items if isinstance(m, dict)],
        "bad": [{"id": d, "error": m} for d, m in items if isinstance(m, str)],
        "available": [{"id": k, "name": m["name"], "description": m["description"]}
                      for k, m in shipped().items() if k not in have]}))


def cmd_list(_):
    items, off = scan(), off_list(settings())
    have = {pid for pid, _ in items}
    for pid, m in items:
        if isinstance(m, str):
            print(f"  ✗ {pid:<14} {m}")
        else:
            parts = "+".join(k for k in ("bar", "desktop", "panel", "app") if k in m)
            print(f"  {'○' if pid in off else '●'} {pid:<14} {parts:<16} {m['name']}"
                  + (f" — {m['description']}" if m['description'] else "") + (" · HALO" if m["bundled"] else ""))
            for x in missing(m):
                print(f"      ! needs {x}")
    rest = [(k, m) for k, m in shipped().items() if k not in have]
    if rest:
        print("  not installed (halo plugin install ID):")
        for k, m in rest:
            print(f"    {k:<14} {m['name']} — {m['description']}")
    if not items and not rest:
        print(f"no plugins — halo plugin new NAME   (they live in {DIR.replace(HOME, '~')})")


def install(pid, quiet=False):
    src = os.path.join(SHIPPED, pid)
    if not ID.match(pid) or not isinstance(check(pid, src), dict):
        die(f"HALO doesn't ship a plugin {pid!r} (halo plugin list)")
    dst = os.path.join(DIR, pid)
    if os.path.lexists(dst):
        if os.path.islink(dst) and os.path.realpath(dst) == src:
            return False
        die(f"{dst.replace(HOME, '~')} exists already (one of your own?)")
    os.makedirs(DIR, exist_ok=True)
    os.symlink(src, dst)
    if not quiet:
        print(f"{pid}: installed")
        for x in missing(shipped()[pid]):
            print(f"  ! it needs {x}")
    return True


def cmd_install(args):
    if not args:
        die("install ID | --defaults")
    for pid in (DEFAULTS if args[0] == "--defaults" else args[:1]):
        install(pid, quiet=args[0] == "--defaults")
    sync()


def cmd_uninstall(args):
    if not args:
        die("uninstall ID")
    pid = args[0]
    p = os.path.join(DIR, pid)
    if not ID.match(pid) or not os.path.lexists(p):
        die(f"{pid} is not installed")
    if not os.path.islink(p):
        die(f"{pid} is your own plugin: delete {p.replace(HOME, '~')} yourself if you want it gone")
    m = check(pid, p)
    descs = {k["desc"] for k in m["keys"]} if isinstance(m, dict) else set()
    os.unlink(p)
    s = settings()
    if isinstance(s.get("plugins"), dict):   # its settings, its place in the bar and its changed keys go with it
        s["plugins"].pop(pid, None)
        s["plugins"]["off"] = [x for x in off_list(s) if x != pid]
    kb = (s.get("keys") if isinstance(s.get("keys"), dict) else {}).get("binds")
    if isinstance(kb, dict):   # keys you gave its binds in Settings → Keys
        for d in descs:
            kb.pop(d, None)
    b = s.get("bar") if isinstance(s.get("bar"), dict) else None
    if b:
        for z in ("start", "end", "hidden"):
            if isinstance(b.get(z), list):
                b[z] = [x for x in b[z] if x != f"plugin:{pid}"]
    save(s)
    sync()
    print(f"{pid}: uninstalled")


def cmd_enable(args, on=True):
    if not args:
        die(("enable" if on else "disable") + " ID")
    pid = args[0]
    if pid not in dict(scan()):
        die(f"{pid!r} is not installed (halo plugin list)")
    s = settings()
    if not isinstance(s.get("plugins"), dict):
        s["plugins"] = {}
    off = [x for x in off_list(s) if x != pid]
    s["plugins"]["off"] = off if on else off + [pid]
    save(s)
    sync()
    print(f"{pid}: {'on' if on else 'off'}")


def cmd_run(args):
    if not args:
        die("run ID")
    pid = args[0]
    m = dict(scan()).get(pid)
    if not isinstance(m, dict) or "app" not in m:
        die(f"{pid}: no app to run")
    if pid in off_list(settings()):
        die(f"{pid} is off (halo plugin enable {pid})")
    a = m["app"]
    cmd = [a["run"]] + args[1:] if "run" in a else ["quickshell", "-n", "-p", a["qml"]]
    subprocess.Popen(cmd, start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


BAR_EXAMPLE = '''// {name} (a HALO bar plugin): the load average, every 5 s. Edit freely; `halo plugin list` checks it.
// `halo` comes from the bar: halo.theme (colours, fonts), halo.vertical, halo.thick, halo.s(n), halo.cfg.
import QtQuick
import Quickshell.Io

Text {{
    id: m
    property var halo
    readonly property var t: halo ? halo.theme : null
    property string load: "…"
    text: (halo && halo.vertical ? "L\\n" : "LOAD ") + load
    horizontalAlignment: Text.AlignHCenter
    font.family: t ? t.mono : "monospace"
    font.pixelSize: halo ? halo.s(t.fsMeta) : 11
    color: t ? t.glow : "white"
    FileView {{ id: f; path: "/proc/loadavg"; onLoaded: m.load = text().split(" ")[0] }}   // reads are async
    Timer {{ interval: 5000; running: true; repeat: true; onTriggered: f.reload() }}
}}
'''

DESKTOP_EXAMPLE = '''// {name} (a HALO desktop plugin): days left in the year. Edit freely; `halo plugin list` checks it.
// `halo` comes from the desktop: halo.theme (colours, fonts), halo.s(n) (a size on the desktop's scale), halo.cfg.
// The desktop takes no clicks: a desktop plugin shows, it doesn't ask.
import QtQuick

Column {{
    property var halo
    readonly property var t: halo ? halo.theme : null
    spacing: halo ? halo.s(2) : 2
    readonly property int days: Math.ceil((new Date(new Date().getFullYear() + 1, 0, 1) - new Date()) / 86400000)
    Text {{ text: "[··] {upper}"; font.family: t ? t.mono : "monospace"; font.pixelSize: halo ? halo.s(10.5) : 10; font.letterSpacing: 2; color: t ? t.muted : "gray" }}
    Text {{ text: parent.days + " days left"; font.family: t ? t.display : "sans"; font.weight: Font.ExtraBold; font.pixelSize: halo ? halo.s(34) : 34; color: t ? t.glow : "white" }}
}}
'''


def cmd_new(args):
    desktop = "--desktop" in args
    args = [a for a in args if a != "--desktop"]
    if not args:
        die("new NAME [--desktop]")
    name = " ".join(args)
    pid = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")[:32]
    if not pid or not ID.match(pid):
        die("give it a name with letters or digits")
    p = os.path.join(DIR, pid)
    if os.path.lexists(p):
        die(f"{p.replace(HOME, '~')} exists already")
    os.makedirs(p)
    kind = "desktop" if desktop else "bar"
    with open(os.path.join(p, "plugin.json"), "w") as f:
        json.dump({"name": name, "description": "days left in the year" if desktop else "the load average",
                   kind: {"qml": "Main.qml"}}, f, indent=2)
        f.write("\n")
    with open(os.path.join(p, "Main.qml"), "w") as f:
        f.write((DESKTOP_EXAMPLE if desktop else BAR_EXAMPLE).format(name=name, upper=name.upper()))
    sync()
    print(f"made {p.replace(HOME, '~')}/ (plugin.json + Main.qml, a working {kind} example) — it is on")
    print("Settings → Plugins switches it off and on")


def cmd_cost(_):
    probe = os.path.join(HERE, "mem-probe.sh")
    for label, env in (("without plugins", "HALO_NO_PLUGINS=1"), ("with your plugins", "")):
        subprocess.run([probe, "--label", label] + (["--env", env] if env else []))


def cmd_migrate(args):
    """once per user: install the default plugins (the pieces that were part of the shell until 2026-12-03). Their
    settings (cava's place in the bar, what was switched off) are moved by hypr/scripts/settings-migrate.py v2.
    --only A,B (2026-12-03, install.sh): the ones the person picked instead of the defaults"""
    mark = os.path.join(STATE, "plugins-migrated")
    if os.path.exists(mark):
        return
    pick = DEFAULTS
    if args[:1] == ["--only"]:
        pick = [x for x in (args[1] if len(args) > 1 else "").split(",") if x]
        bad = [x for x in pick if x not in shipped()]
        if bad:
            die(f"HALO doesn't ship {', '.join(bad)} (plugins.py shipped)")
    for pid in pick:
        if os.path.isdir(os.path.join(SHIPPED, pid)) and not os.path.lexists(os.path.join(DIR, pid)):
            install(pid, quiet=True)
    os.makedirs(STATE, exist_ok=True)
    open(mark, "w").close()
    sync()


def cmd_needs(args):
    """needs of plugins A,B (installed or shipped), for check-deps.sh: "cmd pkg what" lines, "!PATH<tab>what<tab>fix"
    for devices; each command once"""
    have = dict((pid, m) for pid, m in scan() if isinstance(m, dict))
    ship, seen = shipped(), set()
    for pid in [x for a in args for x in a.split(",") if x]:
        m = have.get(pid) or ship.get(pid)
        if not m:
            die(f"no plugin {pid!r}")
        for n in m["needs"]:
            k = n.get("cmd") or n.get("write")
            if k in seen:
                continue
            seen.add(k)
            if "cmd" in n:
                print(f"{n['cmd']} {n['pkg']} {n['what']} ({m['name']})")
            else:
                print(f"!{n['write']}\t{n['what']} ({m['name']})\t{n['fix']}")


def cmd_shipped(_):
    for k, m in shipped().items():
        print("\t".join([k, "1" if k in DEFAULTS else "0", m["name"], m["description"] or ""]))


def main():
    cmds = {"json": cmd_json, "list": cmd_list, "install": cmd_install, "uninstall": cmd_uninstall,
            "enable": cmd_enable, "disable": lambda a: cmd_enable(a, False), "new": cmd_new, "run": cmd_run,
            "cost": cmd_cost, "sync": lambda a: sync(), "migrate": cmd_migrate, "shipped": cmd_shipped, "needs": cmd_needs}
    a = sys.argv[1:]
    if not a or a[0] not in cmds:
        print(__doc__.split("\n\n")[0] + "\n" + __doc__.split("\n\n")[1])
        sys.exit(2)
    cmds[a[0]](a[1:])


if __name__ == "__main__":
    main()
