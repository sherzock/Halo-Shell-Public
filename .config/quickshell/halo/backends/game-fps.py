#!/usr/bin/env python3
# game-fps.py (2026-12-20): a frame-rate limit per Steam game, through DXVK's own limiter — the safe way after
# MangoHud (loaded into every Vulkan program through MANGOHUD=1, it crashed games: see activity/Activity.qml).
# DXVK (Proton's Direct3D 8-11 → Vulkan) reads dxvk.conf in the game's folder; this keeps a marked block there:
#   # HALO fps limit (Settings → Games) …
#   dxgi.maxFrameRate = 60
#   d3d9.maxFrameRate = 60
# Anything else in the file is left as it is; with no limit the block goes (and the file, if it was all).
# Works for Proton games on Direct3D 8-11 (most); not for native Linux games, Direct3D 12 (VKD3D) or games
# with their own Vulkan/OpenGL renderer — `info` tells which kind it is. Takes effect at the next launch.
#   game-fps.py set APPID FPS|0      game-fps.py info APPID   → {"kind": "proton"|"native"|"missing", "fps", "dir"}
import json, os, re, sys

STEAM = os.path.expanduser("~/.local/share/Steam/steamapps")
BEGIN, END = "# HALO fps limit (Settings → Games) — begin", "# HALO fps limit — end"


def libraries():
    out = [STEAM]
    try:
        txt = open(os.path.join(STEAM, "libraryfolders.vdf")).read()
        out += [os.path.join(p, "steamapps") for p in re.findall(r'"path"\s*"([^"]*)"', txt)]
    except OSError:
        pass
    return list(dict.fromkeys(out))


def find(appid):
    """(steamapps folder, game folder) or (None, None)."""
    for lib in libraries():
        try:
            txt = open(os.path.join(lib, f"appmanifest_{appid}.acf")).read()
        except OSError:
            continue
        m = re.search(r'"installdir"\s*"([^"]*)"', txt)
        if m:
            return lib, os.path.join(lib, "common", m.group(1))
    return None, None


def strip(text):
    return re.sub(rf"\n?{re.escape(BEGIN)}.*?{re.escape(END)}\n?", "\n", text, flags=re.S).strip("\n")


def current(conf):
    try:
        m = re.search(rf"{re.escape(BEGIN)}.*?dxgi\.maxFrameRate = (\d+)", open(conf).read(), re.S)
        return int(m.group(1)) if m else 0
    except OSError:
        return 0


def info(appid):
    lib, d = find(appid)
    if not d or not os.path.isdir(d):
        return {"kind": "missing", "fps": 0, "dir": ""}
    proton = os.path.isdir(os.path.join(lib, "compatdata", appid))
    return {"kind": "proton" if proton else "native", "fps": current(os.path.join(d, "dxvk.conf")), "dir": d}


def set_fps(appid, fps):
    i = info(appid)
    if i["kind"] == "missing":
        return i
    conf = os.path.join(i["dir"], "dxvk.conf")
    try:
        old = open(conf).read()
    except OSError:
        old = ""
    rest = strip(old)
    if fps > 0:
        block = f"{BEGIN}\n# DXVK's own limiter, read at the game's start; remove the limit in Settings\n" \
                f"dxgi.maxFrameRate = {fps}\nd3d9.maxFrameRate = {fps}\n{END}"
        new = (rest + "\n\n" if rest else "") + block + "\n"
    else:
        new = rest + "\n" if rest else ""
    if new != old:
        if new:
            with open(conf + ".tmp", "w") as f:
                f.write(new)
            os.replace(conf + ".tmp", conf)
        elif os.path.exists(conf):
            os.remove(conf)
    return info(appid)


def main():
    a = sys.argv[1:]
    if len(a) >= 2 and a[0] == "info" and a[1].isdigit():
        print(json.dumps(info(a[1])))
    elif len(a) == 3 and a[0] == "set" and a[1].isdigit() and a[2].isdigit():
        print(json.dumps(set_fps(a[1], min(int(a[2]), 1000))))
    else:
        print("usage: game-fps.py set APPID FPS|0 | info APPID", file=sys.stderr)
        sys.exit(2)


if __name__ == "__main__":
    main()
