#!/usr/bin/env python3
"""Watches who uses the microphone, the camera and the screen (privacy-watch.service).

- Microphone: at once, with `pactl subscribe` events (source-output); counts a stream recording
  from a source that isn't an output's monitor (cava listens to a monitor and doesn't count).
- Camera and screen: a `pw-dump` every 4 s (~25 ms): a video stream linked to a camera (v4l2/libcamera)
  or to a screen capture (xdg-desktop-portal-hyprland); plus the fds in /proc in case an app opens
  /dev/video* without PipeWire. (live `pw-dump -m` pours out ~400 KB/s of JSON: too much for the battery.)
- Writes $XDG_RUNTIME_DIR/hypr-privacy.json {mic: [apps], cam: [apps], screen: [apps], since: {...}}
  (the bar watches it: MIC/CAM/SCREEN and a notice in the island).
- Screen-share mode (settings.json privacy.share_mode, on by default): when sharing starts,
  do-not-disturb + notices without content + desktop notes hidden; when it ends, everything as it was.
"""
import json, os, re, subprocess, threading, time

RUN = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
OUT = os.path.join(RUN, "hypr-privacy.json")
SETTINGS = os.path.expanduser("~/.config/hypr/settings.json")
IGNORE_PROCS = {"pipewire", "wireplumber", "pipewire-pulse", "xdg-desktop-por", "xdg-desktop-portal-hyprland"}

lock = threading.Lock()
cur = {"mic": [], "cam": [], "screen": []}
published = None
since = {}


def clean(name):
    return re.sub(r"\s+", " ", str(name or "unknown")).strip()[:40]


def run(cmd, timeout=5):
    try:
        return subprocess.run(cmd, capture_output=True, text=True, timeout=timeout).stdout
    except Exception:
        return ""


# ---------- microphone (pactl) ----------
def mic_users():
    try:
        outs = json.loads(run(["pactl", "-f", "json", "list", "source-outputs"]) or "[]")
        srcs = json.loads(run(["pactl", "-f", "json", "list", "sources"]) or "[]")
    except json.JSONDecodeError:
        return cur["mic"]
    monitor = {s["index"] for s in srcs if s.get("monitor_of_sink") not in (None, "n/a") or s.get("name", "").endswith(".monitor")}
    names = set()
    for o in outs:
        p = o.get("properties", {})
        if o.get("source") in monitor or p.get("stream.capture.sink") == "true":
            continue
        if "Internal" in p.get("media.class", ""):
            continue
        names.add(clean(p.get("application.name") or p.get("application.process.binary") or p.get("node.name")))
    return sorted(names)


# ---------- camera and screen (pw-dump) ----------
def video_users():
    try:
        d = json.loads(run(["pw-dump", "-N"], 8) or "[]")
    except json.JSONDecodeError:
        return cur["cam"], cur["screen"]
    objs = {o["id"]: o for o in d}
    props = lambda o: ((o or {}).get("info") or {}).get("props") or {}

    def app(node):
        p = props(node)
        n = p.get("application.name") or p.get("application.process.binary")
        if not n:
            cp = props(objs.get(p.get("client.id")))
            n = cp.get("application.name") or cp.get("application.process.binary")
        return clean(n or p.get("node.name"))

    cam, screen = set(), set()
    for l in d:
        if l.get("type") != "PipeWire:Interface:Link":
            continue
        i = l.get("info") or {}
        src, dst = objs.get(i.get("output-node-id")), objs.get(i.get("input-node-id"))
        sp, dp = props(src), props(dst)
        if dp.get("media.class") != "Stream/Input/Video":
            continue
        scls, sname = sp.get("media.class", ""), sp.get("node.name", "")
        if scls.startswith("Video/Source") and (sname.startswith(("v4l2_", "libcamera_")) or sp.get("device.api") in ("v4l2", "libcamera")):
            cam.add(app(dst))
        elif scls.startswith("Video/Source") or scls == "Stream/Output/Video":
            screen.add(app(dst))
    # camera opened directly
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            comm = open(f"/proc/{pid}/comm").read().strip()
            if comm in IGNORE_PROCS:
                continue
            fds = f"/proc/{pid}/fd"
            for fd in os.listdir(fds):
                if os.readlink(f"{fds}/{fd}").startswith("/dev/video"):
                    cam.add(clean(comm))
                    break
        except OSError:
            continue
    return sorted(cam), sorted(screen)


# ---------- screen-share mode ----------
def ipc(*args):
    return run(["quickshell", "ipc", "-c", *args]).strip()


share = {"on": False, "dnd": None}


def share_mode(on):
    if on == share["on"]:
        return
    if on:
        try:
            if json.load(open(SETTINGS)).get("privacy", {}).get("share_mode", True) is False:
                return
        except Exception:
            pass
    share["on"] = on
    if on:
        share["dnd"] = ipc("halo", "call", "notif", "isDnd") == "true"
        ipc("halo", "call", "notif", "setDndOn", "true")
        ipc("halo", "call", "notif", "setPrivate", "true")
        ipc("halo", "call", "desktop", "hideNotes", "true")
    else:
        if share["dnd"] is False:
            ipc("halo", "call", "notif", "setDndOn", "false")
        ipc("halo", "call", "notif", "setPrivate", "false")
        if not os.path.exists(os.path.join(RUN, "hypr-panic")):   # after a panic they stay hidden
            ipc("halo", "call", "desktop", "hideNotes", "false")


def publish():
    global published
    with lock:
        new = {k: list(v) for k, v in cur.items()}
        if new == published:
            return
        now = int(time.time())
        for k in new:
            if new[k] and not (published or {}).get(k):
                since[k] = now
            elif not new[k]:
                since.pop(k, None)
        published = new
        data = dict(new, since=dict(since), share_mode=share["on"])
        tmp = OUT + ".tmp"
        with open(tmp, "w") as f:
            json.dump(data, f)
        os.replace(tmp, OUT)
    share_mode(bool(new["screen"]))


def mic_loop():
    pending = threading.Event()

    def worker():
        while True:
            pending.wait()
            time.sleep(0.25)   # group bursts of events
            pending.clear()
            cur["mic"] = mic_users()
            publish()
    threading.Thread(target=worker, daemon=True).start()
    while True:
        p = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE, text=True)
        pending.set()
        for line in p.stdout:
            if "source-output" in line or "on source" in line or "on server" in line:
                pending.set()
        p.wait()
        time.sleep(3)   # pipewire-pulse reiniciado


def video_loop():
    while True:
        cur["cam"], cur["screen"] = video_users()
        # the mic too, in case an event was missed
        cur["mic"] = mic_users()
        publish()
        time.sleep(4)


if __name__ == "__main__":
    threading.Thread(target=video_loop, daemon=True).start()
    mic_loop()
