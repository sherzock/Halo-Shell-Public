#!/usr/bin/env python3
# game-scan.py (2026-12-20): which open windows are games, for activity/Activity.qml (game mode on its own).
#   game-scan.py [REGEX]   one JSON line: {"focused": class, "games": [{cls, title, pid, appid, fullscreen}]}
# A window is a game when:
#   - its process (or a parent, up to 6 levels) was started by Steam for a game: SteamAppId / SteamGameId in its
#     environment (Proton and native Linux games alike; class names vary: steam_app_N, "DOOM", "VVVVVV"…), or
#     the same for Lutris (LUTRIS_GAME_UUID) and Heroic (HEROIC_APP_NAME), or
#   - its class matches REGEX (settings power.game_match; default steam_app_N and gamescope).
# The Steam client itself is never one (it has no SteamAppId of a game; its id 0 / 769 overlay helpers neither).
import json, os, re, subprocess, sys

NOT_GAMES = {"0", "769", "7"}   # Steam's own: none / overlay / client


def environ(pid):
    try:
        with open(f"/proc/{pid}/environ", "rb") as f:
            out = {}
            for kv in f.read().split(b"\0"):
                k, _, v = kv.partition(b"=")
                if k:
                    out[k.decode(errors="replace")] = v.decode(errors="replace")
            return out
    except OSError:
        return {}


def parent(pid):
    try:
        with open(f"/proc/{pid}/stat") as f:
            return int(f.read().rsplit(")", 1)[1].split()[1])
    except (OSError, ValueError, IndexError):
        return 0


def game_id(pid):
    for _ in range(6):
        if pid <= 1:
            return None
        env = environ(pid)
        for k in ("SteamAppId", "SteamGameId"):
            v = env.get(k, "")
            if v and v not in NOT_GAMES:
                return "steam:" + v
        if env.get("LUTRIS_GAME_UUID"):
            return "lutris:" + env["LUTRIS_GAME_UUID"]
        if env.get("HEROIC_APP_NAME"):
            return "heroic:" + env["HEROIC_APP_NAME"]
        pid = parent(pid)
    return None


def main():
    try:
        rx = re.compile(sys.argv[1] if len(sys.argv) > 1 and sys.argv[1] else r"^(steam_app_[0-9]+|gamescope)$", re.I)
    except re.error:
        rx = re.compile(r"^(steam_app_[0-9]+|gamescope)$", re.I)
    try:
        clients = json.loads(subprocess.run(["hyprctl", "clients", "-j"], capture_output=True, text=True, timeout=5).stdout or "[]")
    except (OSError, ValueError, subprocess.TimeoutExpired):
        clients = []
    focused, games, seen = "", [], set()
    for c in clients:
        cls, pid = c.get("class") or "", int(c.get("pid") or 0)
        if c.get("focusHistoryID") == 0:
            focused = cls
        if not cls or cls in seen or cls == "steam":
            continue
        gid = game_id(pid)
        if not gid and not rx.search(cls):
            continue
        seen.add(cls)
        m = re.match(r"^steam_app_([0-9]+)$", cls)
        appid = gid.split(":", 1)[1] if gid and gid.startswith("steam:") else (m.group(1) if m else "")
        games.append({"cls": cls, "title": c.get("title") or "", "pid": pid, "appid": appid,
                      "fullscreen": bool(c.get("fullscreen"))})
    print(json.dumps({"focused": focused, "games": games}))


if __name__ == "__main__":
    main()
