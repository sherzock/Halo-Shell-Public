#!/usr/bin/env python3
"""Vigila quién usa el micrófono, la cámara y la pantalla (servicio privacy-watch.service).

- Micrófono: al momento, con los eventos de `pactl subscribe` (source-output); cuenta un stream que graba
  de una fuente que no sea el monitor de una salida (cava escucha un monitor y no cuenta).
- Cámara y pantalla: cada 4 s un `pw-dump` (~25 ms): stream de vídeo enlazado a una cámara (v4l2/libcamera)
  o a una captura de pantalla (xdg-desktop-portal-hyprland); y los fd de /proc por si una app abre
  /dev/video* sin PipeWire. (`pw-dump -m` en vivo suelta ~400 KB/s de JSON: demasiado para la batería.)
- Escribe $XDG_RUNTIME_DIR/hypr-privacy.json {mic: [apps], cam: [apps], screen: [apps], since: {...}}
  (la barra lo vigila: MIC/CAM/SCREEN y aviso en la isla).
- Modo compartir pantalla (settings.json privacy.share_mode, por defecto sí): al empezar a compartir,
  no molestar + avisos sin contenido + notas del escritorio ocultas; al acabar, todo como estaba.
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


# ---------- micrófono (pactl) ----------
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


# ---------- cámara y pantalla (pw-dump) ----------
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
    # cámara abierta a pelo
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


# ---------- modo compartir pantalla ----------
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
        if not os.path.exists(os.path.join(RUN, "hypr-panic")):   # tras el pánico siguen ocultas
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
            time.sleep(0.25)   # agrupar ráfagas de eventos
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
        # el micro también, por si se perdió algún evento
        cur["mic"] = mic_users()
        publish()
        time.sleep(4)


if __name__ == "__main__":
    threading.Thread(target=video_loop, daemon=True).start()
    mic_loop()
