#!/usr/bin/env python3
"""setup.py ID | list — opens a setup from ~/.config/hypr/setups.json (menu Super+U, quickshell setups-menu).

Each setup has "groups": the first is the main workspace (where you end up), the rest go to the next
free workspaces in order of importance, and a group with "special": "magic" goes to the scratchpad
(Super+X). Within a group the apps are placed in order (dwindle: 1st left, 2nd right, 3rd under the 2nd).

Reuse: an app with "match" ({"class": regex, "title": regex}) that is already open is MOVED to its
place instead of opening another one ("all": true moves every matching window, e.g. Steam's). Apps
without "match" (a fresh shell) always open a new one. "modes": game | focus | pomodoro.

Free workspaces = 1-9 that are empty once the windows this setup is going to move are taken out
(those are parked in a hidden special workspace first, so they re-enter the tiling in order).
While it runs, dwindle always splits right/down (force_split 2) and each window gets focus so the next
one splits from it; the user's force_split is restored at the end.
"""
import json, os, re, subprocess, sys, time

HOME = os.path.expanduser("~")
CFG = f"{HOME}/.config/hypr/setups.json"
W = f"{HOME}/.config/waybar/scripts"


def hypr(*args):
    return subprocess.run(["hyprctl", *args], capture_output=True, text=True).stdout


def clients():
    try:
        return json.loads(hypr("clients", "-j"))
    except json.JSONDecodeError:
        return []


def disp(lua):
    hypr("dispatch", lua)


# Portable commands (2026-11-27): setups.json names kitty / zen-browser / thunar / code. When the first word
# isn't installed, the user's own app of that kind runs instead (scripts/app.sh: Settings → Apps, else the
# first installed). "kitty -d DIR CMD…" becomes "app.sh run --cwd DIR CMD…" (or "app.sh terminal" with none).
KINDS = {"kitty": "terminal", "zen-browser": "browser", "thunar": "files", "code": "editor"}
APP = os.path.expanduser("~/.config/hypr/scripts/app.sh")


def portable(cmd):
    import shlex
    import shutil
    try:
        w = shlex.split(cmd)
    except ValueError:
        return cmd
    if not w or w[0] not in KINDS or shutil.which(w[0]):
        return cmd
    kind, rest = KINDS[w[0]], w[1:]
    if kind != "terminal":
        return shlex.join([APP, kind, *rest])
    cwd = None
    if rest[:1] in (["-d"], ["--directory"]) and len(rest) > 1:
        cwd, rest = os.path.expanduser(rest[1]), rest[2:]
    if not rest:
        return (f"cd {shlex.quote(cwd)} && " if cwd else "") + shlex.join([APP, "terminal"])
    return shlex.join([APP, "run", *(["--cwd", cwd] if cwd else []), *rest])


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def matches(c, m):
    return (re.search(m.get("class", ".*"), c.get("class", ""), re.I) is not None
            and re.search(m.get("title", ".*"), c.get("title", ""), re.I) is not None)


def ws_target(g):
    return f"special:{g['special']}" if g.get("special") else None


def main():
    setups = json.load(open(CFG))["setups"]
    if len(sys.argv) > 1 and sys.argv[1] == "list":
        print(json.dumps(setups))
        return
    sid = sys.argv[1] if len(sys.argv) > 1 else ""
    setup = next((s for s in setups if s["id"] == sid), None)
    if not setup:
        sys.exit(f"No such setup: {sid}")

    # 1. qué ventanas existentes se reutilizan (cada una solo una vez)
    cl = clients()
    claimed = set()
    plan = []   # [(group, [(app, [addresses])])]
    for g in setup["groups"]:
        items = []
        for app in g["apps"]:
            found = []
            if app.get("match"):
                for c in cl:
                    if c["address"] not in claimed and matches(c, app["match"]):
                        found.append(c["address"]); claimed.add(c["address"])
                        if not app.get("all"):
                            break
            items.append((app, found))
        plan.append((g, items))

    # 2. workspaces libres (sin contar las ventanas que se van a mover)
    busy = {c["workspace"].get("id", -1) for c in cl if c["address"] not in claimed and c["workspace"].get("id", -1) > 0}
    free = [n for n in range(1, 10) if n not in busy]
    normal = [g for g, _ in plan if not g.get("special")]
    if len(free) < len(normal):
        subprocess.run(["notify-send", "-a", "Setups", "Not enough free workspaces",
                        f"{setup['name']} needs {len(normal)}, there are {len(free)}"])
        sys.exit(1)
    target = {}
    for g in normal:
        target[id(g)] = str(free.pop(0))

    if os.environ.get("SETUP_DRY"):   # SETUP_DRY=1 setup.py ID → solo enseña el plan
        for g, items in plan:
            print(ws_target(g) or target[id(g)], [(a["name"], f) for a, f in items])
        return
    try:
        old_split = json.loads(hypr("getoption", "dwindle:force_split", "-j")).get("int", 0)
    except json.JSONDecodeError:
        old_split = 0
    hypr("eval", "hl.config({ dwindle = { force_split = 2 } })")
    try:
        # las ventanas que se reutilizan se apartan primero a un workspace especial oculto: así,
        # aunque ya estuvieran en su workspace de destino, vuelven a entrar en el orden del mosaico
        for g, items in plan:
            if g.get("special"):
                continue
            for _, found in items:
                for a in found:
                    disp(f'hl.dsp.window.move({{workspace="special:setuphold", follow=false, window="address:{a}"}})')
        # 3. grupo a grupo; los workspaces normales se visitan para que el mosaico salga en orden
        for g, items in plan:
            ws = ws_target(g) or target[id(g)]
            special = ws.startswith("special:")
            if not special:
                disp(f"hl.dsp.focus({{workspace={ws}}})")
            for app, found in items:
                if found:
                    for a in found:
                        disp(f'hl.dsp.window.move({{workspace="{ws}", follow=false, window="address:{a}"}})')
                    if not special:
                        disp(f'hl.dsp.focus({{window="address:{found[-1]}"}})')
                    time.sleep(0.15)
                    continue
                before = {c["address"] for c in clients()}
                disp(f'hl.dsp.exec_cmd({lua_str(portable(app["cmd"]))}, {{ workspace = "{ws} silent" }})')
                # espera a su ventana (Steam/Spotify tardan) antes de la siguiente
                limit = 25 if re.match(r"(steam|spotify)", app["cmd"]) else 10
                t0 = time.time()
                new = None
                while time.time() - t0 < limit:
                    now = [c for c in clients() if c["address"] not in before]
                    if now:
                        new = now[0]["address"]; break
                    time.sleep(0.1)
                if new and not special:
                    disp(f'hl.dsp.focus({{window="address:{new}"}})')
        # 4. termina en el workspace principal
        main_ws = target[id(normal[0])] if normal else None
        if main_ws:
            disp(f"hl.dsp.focus({{workspace={main_ws}}})")
    finally:
        hypr("eval", f"hl.config({{ dwindle = {{ force_split = {old_split} }} }})")

    # 5. modos
    for m in setup.get("modes", []):
        if m == "game":
            if subprocess.run([f"{W}/game-mode.sh", "status"], capture_output=True, text=True).stdout.strip() != "on":
                subprocess.run([f"{W}/game-mode.sh", "on"])
        elif m in ("focus", "pomodoro"):
            script = "focus-mode.sh" if m == "focus" else "timer.sh"
            st = subprocess.run([f"{W}/{script}", "status"], capture_output=True, text=True).stdout
            try:
                active = json.loads(st).get("active")
            except json.JSONDecodeError:
                active = False
            if not active:
                subprocess.run([f"{W}/{script}", "on" if m == "focus" else "pomodoro"])


if __name__ == "__main__":
    main()
