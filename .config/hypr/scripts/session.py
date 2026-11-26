#!/usr/bin/env python3
"""session.py save | rotate | status | restore — restore the last session (2026-11-14).

save     what's open now (app command + workspace, NO window titles) → ~/.local/state/hypr-session/current.json
         (session-save.timer, every 2 min; only if there is at least one app, so an empty desktop at login
         doesn't wipe it)
rotate   at login (hyprland.lua autostart, before the first save): current.json → previous.json
status   JSON {count, apps:[{name, ws}], time} of previous.json (the welcome panel and the launcher read it)
restore  reopens previous.json: one launch per app (the browser restores its own tabs), each on its
         workspace ("silent": you stay where you are); apps that are already open are skipped.

The command comes from /proc/PID/cmdline of the window's process; the same process with several windows
is launched once, on the workspace of its first window.
"""
import json, os, re, shlex, subprocess, sys, time

STATE = os.path.expanduser("~/.local/state/hypr-session")
CUR, PREV = f"{STATE}/current.json", f"{STATE}/previous.json"
# ventanas que no son "apps" del usuario
SKIP = re.compile(r"^$|polkit|xdg-desktop-portal|hyprland-share-picker|hyprpolkitagent|pinentry|quickshell", re.I)


def hypr(*a):
    return subprocess.run(["hyprctl", *a], capture_output=True, text=True).stdout


def clients():
    try:
        return json.loads(hypr("clients", "-j"))
    except json.JSONDecodeError:
        return []


def cmdline(pid):
    try:
        raw = open(f"/proc/{pid}/cmdline", "rb").read().split(b"\0")
        return [p.decode(errors="replace") for p in raw if p]
    except OSError:
        return []


def snapshot():
    apps, seen = [], set()
    for c in sorted(clients(), key=lambda c: (c["workspace"].get("id", 99), c.get("focusHistoryID", 0))):
        cls, ws, pid = c.get("class", ""), c["workspace"].get("name", ""), c.get("pid", -1)
        if SKIP.search(cls) or not c.get("mapped", True) or pid <= 0 or pid in seen:
            continue
        if not (ws.isdigit() or ws == "special:magic"):
            continue
        argv = cmdline(pid)
        if not argv:
            continue
        seen.add(pid)
        apps.append({"class": cls, "ws": ws, "cmd": shlex.join(argv)})
    return apps


def load(path):
    try:
        return json.load(open(path))
    except (OSError, json.JSONDecodeError):
        return None


def main():
    act = sys.argv[1] if len(sys.argv) > 1 else "status"
    os.makedirs(STATE, exist_ok=True)
    if act == "save":
        apps = snapshot()
        if apps:
            tmp = CUR + ".tmp"
            json.dump({"time": int(time.time()), "apps": apps}, open(tmp, "w"), indent=1)
            os.replace(tmp, CUR)
    elif act == "rotate":
        if os.path.exists(CUR):
            os.replace(CUR, PREV)
    elif act == "status":
        s = load(PREV) or {"apps": [], "time": 0}
        print(json.dumps({"count": len(s["apps"]), "time": s.get("time", 0),
                          "apps": [{"name": a["class"], "ws": a["ws"]} for a in s["apps"]]}))
    elif act == "restore":
        s = load(PREV)
        if not s or not s["apps"]:
            subprocess.run(["notify-send", "-a", "Session", "Nothing to restore"])
            return
        running = {c.get("class", "").lower() for c in clients()}
        n = 0
        for a in s["apps"]:
            if a["class"].lower() in running:
                continue
            ws = a["ws"]
            cmd = a["cmd"].replace("\\", "\\\\").replace('"', '\\"')
            hypr("dispatch", f'hl.dsp.exec_cmd("{cmd}", {{ workspace = "{ws} silent" }})')
            running.add(a["class"].lower())
            n += 1
            time.sleep(0.3)
        subprocess.run(["notify-send", "-a", "Session", "Session restored",
                        f"{n} app{'s' if n != 1 else ''} reopened" if n else "Everything was already open"])
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
