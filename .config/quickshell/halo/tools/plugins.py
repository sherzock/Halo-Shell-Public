#!/usr/bin/env python3
"""plugins.py — HALO plugins: your own bar modules and desktop widgets (2026-12-03). `halo plugin …` runs it.

  halo plugin list                 the plugins in ~/.config/halo/plugins, on or off
  halo plugin new NAME [--desktop] a working example to start from (a bar module, or a desktop widget)
  halo plugin enable NAME          a bar module joins the end of the bar; a desktop widget the desktop
  halo plugin disable NAME
  halo plugin cost                 memory with and without your plugins (needs sway: tools/mem-probe.sh)
  plugins.py json                  what the shell reads (common/Plugins.qml): {ok: [valid ones], bad: [{id, error}]}

A plugin is a folder ~/.config/halo/plugins/NAME/ with plugin.json and one QML file:
  {"name": "Load", "kind": "bar" | "desktop", "entry": "Main.qml", "description": "…"}
The QML gets one property, `halo`: halo.theme (HALO's colours, fonts, Theme.s() sizes), halo.vertical,
halo.edge, halo.thick (the bar's thickness), halo.compact, halo.s(n) (a size in HALO's scale). It can import
QtQuick and Quickshell (Process, FileView, Timer…) like any part. A plugin that fails to load leaves an empty
slot; the rest of the shell carries on. Memory: only plugins you enable are loaded, inside the windows the bar
and the desktop already have (no window of their own). A plugin is code: install only what you trust.
"""
import json, os, re, subprocess, sys

HOME = os.path.expanduser("~")
DIR = os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(HOME, ".config"), "halo/plugins")
SETTINGS = os.path.join(HOME, ".config/hypr/settings.json")
HERE = os.path.dirname(os.path.abspath(__file__))
ID = re.compile(r"^[a-z0-9][a-z0-9-]{0,31}$")


def die(msg):
    print(f"halo plugin: {msg}", file=sys.stderr)
    sys.exit(1)


def scan():
    """[(id, manifest | error string)]"""
    out = []
    if not os.path.isdir(DIR):
        return out
    for d in sorted(os.listdir(DIR)):
        p = os.path.join(DIR, d)
        if not os.path.isdir(p) or d.startswith("."):
            continue
        if not ID.match(d):
            out.append((d, "folder name: lowercase letters, digits and - only (32 at most)")); continue
        try:
            m = json.load(open(os.path.join(p, "plugin.json")))
        except (OSError, ValueError) as e:
            out.append((d, f"plugin.json: {e.__class__.__name__}")); continue
        if not isinstance(m, dict):
            out.append((d, "plugin.json is not an object")); continue
        name, kind, entry = m.get("name"), m.get("kind"), m.get("entry", "Main.qml")
        if not isinstance(name, str) or not 0 < len(name) <= 40:
            out.append((d, "name: 1–40 characters")); continue
        if kind not in ("bar", "desktop"):
            out.append((d, 'kind: "bar" or "desktop"')); continue
        if not isinstance(entry, str) or not re.fullmatch(r"[A-Za-z0-9_-]+\.qml", entry) \
                or not os.path.isfile(os.path.join(p, entry)):
            out.append((d, f"entry {entry!r} is not a .qml file in the folder")); continue
        desc = m.get("description", "")
        out.append((d, {"id": d, "name": name, "kind": kind, "entry": entry,
                        "url": "file://" + os.path.join(p, entry),
                        "description": desc if isinstance(desc, str) else ""}))
    return out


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


def enabled(s, pid, kind):
    if kind == "bar":
        b = s.get("bar", {})
        placed = any(f"plugin:{pid}" in (b.get(z) or []) for z in ("start", "end"))
        return placed and f"plugin:{pid}" not in (b.get("hidden") or [])
    return pid in (s.get("desktop", {}).get("plugins") or [])


def rescan():
    subprocess.run(["quickshell", "ipc", "-c", "halo", "call", "halo", "plugins"], capture_output=True)


def cmd_json(_):
    items = scan()
    print(json.dumps({"ok": [m for _, m in items if isinstance(m, dict)],
                      "bad": [{"id": d, "error": m} for d, m in items if isinstance(m, str)]}))


def cmd_list(_):
    items = scan()
    if not items:
        print(f"no plugins yet — halo plugin new NAME   (they live in {DIR.replace(HOME, '~')})")
        return
    s = settings()
    for pid, m in items:
        if isinstance(m, str):
            print(f"  ✗ {pid:<20} {m}")
        else:
            print(f"  {'●' if enabled(s, pid, m['kind']) else '○'} {pid:<20} {m['kind']:<8} {m['name']}"
                  + (f" — {m['description']}" if m['description'] else ""))


BAR_EXAMPLE = '''// {name} (a HALO bar plugin): the load average, every 5 s. Edit freely; `halo plugin list` checks it.
// `halo` comes from the bar: halo.theme (colours, fonts), halo.vertical, halo.thick, halo.s(n).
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
// `halo` comes from the desktop: halo.theme (colours, fonts), halo.s(n) (a size on the desktop's scale).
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
    if os.path.exists(p):
        die(f"{p.replace(HOME, '~')} exists already")
    os.makedirs(p)
    kind = "desktop" if desktop else "bar"
    with open(os.path.join(p, "plugin.json"), "w") as f:
        json.dump({"name": name, "kind": kind, "entry": "Main.qml",
                   "description": "days left in the year" if desktop else "the load average"}, f, indent=2)
        f.write("\n")
    with open(os.path.join(p, "Main.qml"), "w") as f:
        f.write((DESKTOP_EXAMPLE if desktop else BAR_EXAMPLE).format(name=name, upper=name.upper()))
    print(f"made {p.replace(HOME, '~')}/ (plugin.json + Main.qml, a working {kind} example)")
    print(f"turn it on: halo plugin enable {pid}   (or Settings → Plugins)")


def cmd_enable(args, on=True):
    if not args:
        die(("enable" if on else "disable") + " NAME")
    pid = args[0]
    m = dict(scan()).get(pid)
    if m is None:
        die(f"no plugin {pid!r} (halo plugin list)")
    if isinstance(m, str):
        die(f"{pid}: {m}")
    s = settings()
    if m["kind"] == "bar":
        b = s.setdefault("bar", {})
        key = f"plugin:{pid}"
        hidden = [x for x in (b.get("hidden") or []) if x != key]
        if on:
            if not any(key in (b.get(z) or []) for z in ("start", "end")):
                b["end"] = (b.get("end") or ["modes", "volume", "battery", "notifications"]) + [key]
            b["hidden"] = hidden
        else:
            b["hidden"] = hidden + [key]
    else:
        d = s.setdefault("desktop", {})
        lst = [x for x in (d.get("plugins") or []) if x != pid]
        d["plugins"] = lst + [pid] if on else lst
    save(s)
    rescan()
    print(f"{pid}: {'on' if on else 'off'}")


def cmd_cost(_):
    probe = os.path.join(HERE, "mem-probe.sh")
    for label, env in (("without plugins", "HALO_NO_PLUGINS=1"), ("with your plugins", "")):
        subprocess.run([probe, "--label", label] + (["--env", env] if env else []))


def main():
    cmds = {"json": cmd_json, "list": cmd_list, "new": cmd_new, "enable": cmd_enable,
            "disable": lambda a: cmd_enable(a, False), "cost": cmd_cost}
    a = sys.argv[1:]
    if not a or a[0] not in cmds:
        print(__doc__.split("\n\n")[0] + "\n" + __doc__.split("\n\n")[1])
        sys.exit(2)
    cmds[a[0]](a[1:])


if __name__ == "__main__":
    main()
