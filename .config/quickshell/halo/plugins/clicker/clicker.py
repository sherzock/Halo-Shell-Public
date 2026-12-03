#!/usr/bin/env python3
"""cookie-clicker backend (2026-12-02).

Driven by shell.qml through stdin/stdout, one JSON object per line.
  in : {"cmd":"set", ...settings} | start | stop | toggle | {"cmd":"hover","v":bool}
       {"cmd":"capture","delay":3} | {"cmd":"goto","i":N} | {"cmd":"delpoint","i":N} | clearpoints | resetstats
  out: {"type":"config", ...} | {"type":"status", ...} | {"type":"captured",...} | {"type":"error","msg":...}

Clicks go through a virtual mouse on /dev/uinput (works on Wayland, no deps). Hyprland is reached through its
socket directly (no hyprctl process per click): active window title for the focus filter, cursorpos /
movecursor for fixed-point and sequence modes.

Safety (why each exists):
  - focus filter: only click while the focused window title contains the filter text (default "Cookie Clicker").
  - hover: the GUI reports when the pointer is over the panel; clicking it would press our own buttons.
  - fixed/sequence modes yank the pointer, so the user could never reach the panel: if the pointer is not where
    we last put it, the user moved the mouse -> stop.
  - EOF on stdin (GUI gone) -> destroy the device and exit.
"""
import fcntl, json, math, os, random, select, signal, socket, struct, sys, time

STATE_DIR = os.path.join(os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")), "cookie-clicker")
SETTINGS = os.path.join(STATE_DIR, "settings.json")

DEFAULTS = {
    "cps": 30, "jitter": 0, "button": "left", "double": False,
    "mode": "cursor", "points": [],
    "stopAfter": "never", "stopClicks": 1000, "stopSeconds": 60,
    "startDelay": 0, "filterOn": True, "filter": "Cookie Clicker",
    # GUI-only state, kept here so there is one settings file
    "x": 40, "y": 120, "compact": False,
    "allTime": 0,
}

UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_RELBIT = 0x40045564, 0x40045565, 0x40045566
UI_DEV_SETUP, UI_DEV_CREATE, UI_DEV_DESTROY = 0x405C5503, 0x5501, 0x5502
EV_SYN, EV_KEY, EV_REL, SYN_REPORT = 0, 1, 2, 0
BUTTONS = {"left": 0x110, "right": 0x111, "middle": 0x112}


def out(obj):
    sys.stdout.write(json.dumps(obj) + "\n")
    sys.stdout.flush()


class VirtualMouse:
    def __init__(self):
        self.fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
        fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_KEY)
        for code in BUTTONS.values():
            fcntl.ioctl(self.fd, UI_SET_KEYBIT, code)
        fcntl.ioctl(self.fd, UI_SET_EVBIT, EV_REL)          # REL axes: libinput then sees a pointer
        fcntl.ioctl(self.fd, UI_SET_RELBIT, 0)
        fcntl.ioctl(self.fd, UI_SET_RELBIT, 1)
        fcntl.ioctl(self.fd, UI_DEV_SETUP, struct.pack("HHHH80sI", 0x03, 0x1234, 0x5678, 1, b"cookie-clicker", 0))
        fcntl.ioctl(self.fd, UI_DEV_CREATE)

    def _emit(self, t, c, v):
        os.write(self.fd, struct.pack("llHHi", 0, 0, t, c, v))

    def click(self, button):
        code = BUTTONS.get(button, BUTTONS["left"])
        self._emit(EV_KEY, code, 1); self._emit(EV_SYN, SYN_REPORT, 0)
        self._emit(EV_KEY, code, 0); self._emit(EV_SYN, SYN_REPORT, 0)

    def close(self):
        try:
            for code in BUTTONS.values():
                self._emit(EV_KEY, code, 0)
            self._emit(EV_SYN, SYN_REPORT, 0)
            fcntl.ioctl(self.fd, UI_DEV_DESTROY)
        finally:
            os.close(self.fd)


def hypr(cmd):
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    path = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/run/user/%d" % os.getuid()), "hypr", sig, ".socket.sock")
    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(0.5)
    try:
        s.connect(path)
        s.sendall(cmd.encode())
        data = b""
        while True:
            chunk = s.recv(65536)
            if not chunk:
                break
            data += chunk
        return data.decode(errors="replace")
    finally:
        s.close()


def hypr_json(cmd):
    try:
        return json.loads(hypr("j/" + cmd) or "{}")
    except Exception:
        return {}


class Clicker:
    def __init__(self):
        self.cfg = dict(DEFAULTS)
        try:
            with open(SETTINGS) as f:
                self.cfg.update(json.load(f))
        except (OSError, ValueError):
            pass
        self.dirty_at = None
        self.mouse = VirtualMouse()
        self.hover = False
        self.running = False
        self.state = "idle"          # idle | delay | clicking | paused
        self.reason = ""             # why paused / why it stopped
        self.title = ""
        self.focus_ok = False
        self.next_focus = 0.0
        self.next_status = 0.0
        self.capture_at = None
        self.reset_session()

    # ---------- settings ----------
    def save_soon(self):
        self.dirty_at = time.monotonic() + 1.0

    def save(self):
        self.dirty_at = None
        os.makedirs(STATE_DIR, exist_ok=True)
        tmp = SETTINGS + ".tmp"
        with open(tmp, "w") as f:
            json.dump(self.cfg, f, indent=1)
        os.replace(tmp, SETTINGS)

    def send_config(self):
        out({"type": "config", **self.cfg})

    # ---------- session ----------
    def reset_session(self):
        self.clicks = 0
        self.started = None
        self.active_time = 0.0
        self.rate_window = []        # click timestamps of the last second
        self.idx = 0
        self.last_set = None

    def start(self):
        if self.running:
            return
        if self.cfg["mode"] in ("fixed", "sequence") and not self.cfg["points"]:
            out({"type": "error", "msg": "Add a point first (Capture)"})
            return
        self.reset_session()
        self.running = True
        self.started = time.monotonic()
        self.delay_until = self.started + max(0, float(self.cfg["startDelay"]))
        self.next_click = self.delay_until
        self.next_focus = 0.0
        self.check_focus(self.started)
        if self.cfg["startDelay"] > 0:
            self.set_state("delay", "")
        elif self.hover or not self.focus_ok:
            self.set_state("paused", "Pointer on panel" if self.hover else "Game not focused")
        else:
            self.set_state("clicking", "")

    def stop(self, reason=""):
        if not self.running:
            return
        self.running = False
        self.reason = reason
        self.cfg["allTime"] += self.clicks
        self.save()
        self.set_state("idle")

    def set_state(self, state, reason=None):
        if reason is not None:
            self.reason = reason
        changed = state != self.state
        self.state = state
        if changed:
            self.status()

    def status(self):
        now = time.monotonic()
        self.next_status = now + 0.25
        self.rate_window = [t for t in self.rate_window if now - t <= 1.0]
        out({"type": "status", "running": self.running, "state": self.state, "reason": self.reason,
             "clicks": self.clicks, "elapsed": round(now - self.started, 1) if self.started and self.running else 0,
             "rate": len(self.rate_window), "allTime": self.cfg["allTime"] + (self.clicks if self.running else 0),
             "title": self.title, "focusOk": self.focus_ok,
             "capture": round(self.capture_at - now, 1) if self.capture_at else -1})

    # ---------- commands ----------
    def handle(self, msg):
        cmd = msg.get("cmd")
        if cmd == "set":
            for k, v in msg.items():
                if k in DEFAULTS and k not in ("allTime",):
                    self.cfg[k] = v
            self.cfg["cps"] = max(0.1, min(200.0, float(self.cfg["cps"])))
            self.cfg["jitter"] = max(0, min(60, int(self.cfg["jitter"])))
            self.save_soon()
            if self.running and self.cfg["mode"] in ("fixed", "sequence") and not self.cfg["points"]:
                self.stop("No points left")
        elif cmd == "start": self.start()
        elif cmd == "stop": self.stop("Stopped")
        elif cmd == "toggle": self.stop("Stopped") if self.running else self.start()
        elif cmd == "hover": self.hover = bool(msg.get("v"))
        elif cmd == "capture":
            self.capture_at = time.monotonic() + max(0, float(msg.get("delay", 3)))
            self.status()
        elif cmd == "goto":
            i = int(msg.get("i", -1))
            if 0 <= i < len(self.cfg["points"]):
                p = self.cfg["points"][i]
                hypr("dispatch movecursor %d %d" % (p["x"], p["y"]))
        elif cmd == "delpoint":
            i = int(msg.get("i", -1))
            if 0 <= i < len(self.cfg["points"]):
                self.cfg["points"].pop(i)
                self.save_soon(); self.send_config()
        elif cmd == "clearpoints":
            self.cfg["points"] = []
            self.save_soon(); self.send_config()
        elif cmd == "resetstats":
            self.cfg["allTime"] = 0
            self.clicks = 0
            self.save_soon()
        elif cmd == "hello":
            self.send_config()
        self.status()

    def check_focus(self, now):
        self.next_focus = now + 0.2
        self.title = hypr_json("activewindow").get("title", "") or ""
        f = self.cfg["filter"].strip().lower()
        self.focus_ok = (not self.cfg["filterOn"]) or (not f) or f in self.title.lower()

    # ---------- the loop ----------
    def wake_in(self):
        now = time.monotonic()
        times = []
        if self.dirty_at: times.append(self.dirty_at)
        if self.capture_at: times.append(self.capture_at)
        if self.running:
            times += [self.next_click, self.next_focus, self.next_status]
        elif self.capture_at:
            times.append(self.next_status)
        return None if not times else max(0.0, min(times) - now)

    def tick(self):
        now = time.monotonic()
        if self.dirty_at and now >= self.dirty_at:
            self.save()
        if self.capture_at and now >= self.capture_at:
            self.capture_at = None
            pos = hypr_json("cursorpos")
            if "x" in pos:
                p = {"x": int(pos["x"]), "y": int(pos["y"])}
                self.cfg["points"].append(p)
                self.save_soon(); self.send_config()
                out({"type": "captured", **p})
            else:
                out({"type": "error", "msg": "Could not read the cursor position"})
            self.status()
        if not self.running:
            if self.capture_at and now >= self.next_status:
                self.status()
            return
        if now >= self.next_status:
            self.status()
        if now < self.delay_until:
            return
        if now >= self.next_focus:
            self.check_focus(now)

        if self.hover or not self.focus_ok:
            self.last_set = None                   # the user may move freely while paused
            self.next_click = now + 0.05
            self.set_state("paused", "Pointer on panel" if self.hover else "Game not focused")
            return
        self.set_state("clicking", "")
        if now < self.next_click:
            return

        cfg = self.cfg
        if cfg["mode"] in ("fixed", "sequence"):
            if self.last_set is not None:
                pos = hypr_json("cursorpos")
                if "x" in pos and math.hypot(pos["x"] - self.last_set[0], pos["y"] - self.last_set[1]) > 4:
                    self.stop("You moved the mouse")
                    return
            pts = cfg["points"]
            p = pts[0] if cfg["mode"] == "fixed" else pts[self.idx % len(pts)]
            self.idx += 1
            hypr("dispatch movecursor %d %d" % (p["x"], p["y"]))
            self.last_set = (p["x"], p["y"])

        self.mouse.click(cfg["button"])
        n = 1
        if cfg["double"]:
            time.sleep(0.03)
            self.mouse.click(cfg["button"])
            n = 2
        self.clicks += n
        self.rate_window += [now] * n

        base = 1.0 / cfg["cps"]
        j = cfg["jitter"] / 100.0
        interval = base * (1 + random.uniform(-j, j)) if j else base
        self.next_click += interval
        if self.next_click < now:                  # fell behind (pause, slow socket): no catch-up burst
            self.next_click = now + interval

        if cfg["stopAfter"] == "clicks" and self.clicks >= int(cfg["stopClicks"]):
            self.stop("Reached %d clicks" % int(cfg["stopClicks"]))
        elif cfg["stopAfter"] == "time" and now - self.started - cfg["startDelay"] >= float(cfg["stopSeconds"]):
            self.stop("Time limit reached")


def main():
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    signal.signal(signal.SIGHUP, lambda *_: sys.exit(0))
    try:
        c = Clicker()
    except OSError as e:
        out({"type": "error", "msg": "Cannot open /dev/uinput: %s" % e.strerror})
        return 1
    buf = b""
    try:
        c.send_config(); c.status()
        while True:
            r, _, _ = select.select([0], [], [], c.wake_in())
            if r:
                data = os.read(0, 65536)
                if not data:
                    break                          # GUI went away
                buf += data
                while b"\n" in buf:
                    line, buf = buf.split(b"\n", 1)
                    if line.strip():
                        try:
                            c.handle(json.loads(line))
                        except (ValueError, TypeError, KeyError) as e:
                            out({"type": "error", "msg": "bad command: %s" % e})
            c.tick()
    finally:
        if c.running:
            c.cfg["allTime"] += c.clicks
        c.save()
        c.mouse.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
