#!/usr/bin/env python3
"""settings-migrate.py — moves an older ~/.config/hypr/settings.json to the current format (2026-11-30).

  settings-migrate.py [FILE]            migrate in place (a copy of the old file goes to
                                        ~/.local/state/halo/settings-backups/ first); quiet when nothing to do
  settings-migrate.py --check [FILE]    say what would change, write nothing (exit 0 either way)

Why: a HALO update that renames or reshapes a key would otherwise leave your value behind silently (the code
reads the new key, gets the default, and settings.json still holds the old one). settings.json carries
"version"; each step below takes it one version forward. install.sh (so `halo update`), startup.sh (login) and
Settings → Import run this.

Rules for a new step: bump LATEST, add STEPS[LATEST] = function(cfg) that edits the dict in place and returns
a list of human lines ("hypr.blur → hypr.decoration.blur"). Steps must be safe to run on a file that is
already in the new shape (a hand-edited file may have no "version" yet): only act when the old key is there.
Then update settings.schema.json (the key's new name / values) in the same commit.
"""
import datetime
import json
import os
import sys

LATEST = 2
SETTINGS = os.path.expanduser("~/.config/hypr/settings.json")
BACKUPS = os.path.join(os.environ.get("XDG_STATE_HOME") or os.path.expanduser("~/.local/state"),
                       "halo", "settings-backups")


# ---- helpers for steps ----
def _walk(cfg, dotted, create=False):
    *path, last = dotted.split(".")
    o = cfg
    for p in path:
        if not isinstance(o.get(p), dict):
            if not create:
                return None, last
            o[p] = {}
        o = o[p]
    return o, last


def rename(cfg, old, new):
    """Move the value at dotted key OLD to NEW (unless NEW is already set). Empty parents are removed."""
    src, k = _walk(cfg, old)
    if src is None or k not in src:
        return []
    v = src.pop(k)
    dst, k2 = _walk(cfg, new, create=True)
    note = f"{old} → {new}"
    if k2 in dst:
        note = f"{old} dropped ({new} already set)"
    else:
        dst[k2] = v
    _prune(cfg, old.rsplit(".", 1)[0] if "." in old else "")
    return [note]


def drop(cfg, key, why=""):
    """Remove dotted key KEY (a setting HALO no longer has)."""
    src, k = _walk(cfg, key)
    if src is None or k not in src:
        return []
    del src[k]
    _prune(cfg, key.rsplit(".", 1)[0] if "." in key else "")
    return [f"{key} removed" + (f" ({why})" if why else "")]


def _prune(cfg, dotted):
    while dotted:
        o, k = _walk(cfg, dotted)
        if o is None or o.get(k) != {}:
            return
        del o[k]
        dotted = dotted.rsplit(".", 1)[0] if "." in dotted else ""


# ---- the steps: STEPS[n] takes a version n-1 file to version n ----
def to_1(cfg):
    # v1 = the format of HALO 0.1.0, the first public release: nothing to change, the file only gets "version".
    return []


def to_2(cfg):
    # v2 (2026-12-03): the cava module, the desktop clock, now playing and the commit grid became plugins
    # (quickshell/halo/plugins; plugins.py migrate installs them). Their on/off switches move to plugins.off, the
    # cava module's place in the bar becomes the visualizer plugin's, desktop.plugins (v1 plugins) goes.
    notes, off = [], []
    bar, desk = cfg.get("bar"), cfg.get("desktop")
    if isinstance(bar, dict):
        if bar.get("cava") is False:
            off.append("visualizer")
        for z in ("start", "end", "hidden"):
            if isinstance(bar.get(z), list) and "cava" in bar[z]:
                bar[z] = ["plugin:visualizer" if x == "cava" else x for x in bar[z]]
                notes.append(f"bar.{z}: cava → plugin:visualizer")
        notes += drop(cfg, "bar.cava", "the visualizer plugin")
    if isinstance(desk, dict):
        for key, pid in (("commits", "commits"), ("clock", "clock"), ("playing", "nowplaying")):
            if desk.get(key) is False:
                off.append(pid)
            notes += drop(cfg, "desktop." + key, f"the {pid} plugin")
        notes += drop(cfg, "desktop.plugins", "plugins switch in Settings → Plugins now")
    if off:
        pl = cfg.setdefault("plugins", {}) if isinstance(cfg.get("plugins", {}), dict) else {}
        cfg["plugins"] = pl
        pl["off"] = sorted(set((pl.get("off") if isinstance(pl.get("off"), list) else []) + off))
        notes.append("plugins.off: " + ", ".join(sorted(set(off))))
    return notes


STEPS = {1: to_1, 2: to_2}


def migrate(cfg):
    """→ (new cfg, lines, from_version). Leaves cfg untouched."""
    cfg = json.loads(json.dumps(cfg))
    v = cfg.get("version", 0)
    if not isinstance(v, int) or v < 0:
        v = 0
    notes = []
    for n in range(v + 1, LATEST + 1):
        notes += STEPS[n](cfg)
    if v < LATEST:
        cfg["version"] = LATEST
    return cfg, notes, v


def main(argv):
    check = "--check" in argv
    args = [a for a in argv if a != "--check"]
    path = args[0] if args else SETTINGS
    if not os.path.exists(path):
        return 0
    try:
        with open(path) as f:
            cfg = json.load(f)
        if not isinstance(cfg, dict):
            raise ValueError("not a JSON object")
    except (OSError, ValueError) as e:
        print(f"settings-migrate: {path} unreadable ({e}); left as it is", file=sys.stderr)
        return 1
    v = cfg.get("version", 0)
    if isinstance(v, int) and v > LATEST:
        print(f"settings-migrate: settings.json is version {v}, this HALO knows {LATEST} (a newer HALO wrote it); "
              "left as it is", file=sys.stderr)
        return 0
    new, notes, frm = migrate(cfg)
    if new == cfg:
        return 0
    if check:
        print(f"settings.json: version {frm} → {LATEST}" + "".join(f"\n  {n}" for n in notes))
        return 0
    os.makedirs(BACKUPS, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    with open(os.path.join(BACKUPS, f"settings-v{frm}-{stamp}.json"), "w") as f:
        json.dump(cfg, f, indent=2)
        f.write("\n")
    # written in place, not replaced: Quickshell's FileView watches this inode (Sys.qml, Settings)
    with open(path, "w") as f:
        json.dump(new, f, indent=2, ensure_ascii=False)
        f.write("\n")
    if notes:   # only worth saying when a value actually moved
        print(f"settings.json: version {frm} → {LATEST}" + "".join(f"\n  {n}" for n in notes))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
