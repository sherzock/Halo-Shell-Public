#!/usr/bin/env python3
# game-governor.py (2026-12-20, the user: "fans and the whole game mode should adapt to the demand, without going
# over temperature and usage limits"). Started by game-mode.sh while game mode is on; stopped when it goes off.
# Every 3 s it reads the load (CPU from /proc/stat, the NVIDIA GPU through nvidia-smi only while it is already
# awake — asking would wake it) and the temperatures (coretemp package, the GPU), and decides:
#   power profile  how much power the firmware lets the CPU and GPU draw (power-saver / balanced / performance),
#                  by the game's demand and the style: auto follows it (light game → saver, heavy → performance),
#                  cool keeps one step lower, full stays at performance. On battery, never performance.
#   fans           the HP firmware gives two states only: its own curve (quiet, ramps late) or full speed.
#                  adaptive: full speed when the game is heavy or the heat gets near a limit, back to the curve
#                  after 45 s with room to spare; quiet: only right at the limit; max: always.
#   limits         CPU / GPU temperature (power.game_cpu_temp / game_gpu_temp) and a CPU speed ceiling
#                  (power.game_cpu_ceiling, % of its top frequency). Over a limit for 12 s → one step down
#                  (fans to full speed first, then the profile, then the CPU's top speed 90 → 80 → 70 → 60 %);
#                  6 °C under it for 30 s → one step back. Never above the ceiling.
# Priority: the games' processes go ahead of the rest (nice -5, disk priority 0), like Feral's GameMode —
# their pids come from activity/Activity.qml ($XDG_RUNTIME_DIR/game-pids), checked every 30 s.
# The decisions are in Governor (no I/O: tests/test_game_governor.py); the rest reads sensors and applies them
# through powerprofilesctl and /usr/local/bin/halo-fan (sudo -n; hypr/scripts/fan-root-setup.sh). Without
# halo-fan it still adapts the profile. Its state for the shell: $XDG_RUNTIME_DIR/game-governor.json.
# battery-alert.sh stays the safety net under it (its own fan and 97 °C thresholds).
#   game-governor.py [--dry-run] [--once]
import json, os, signal, subprocess, sys, time

PROFILES = ["power-saver", "balanced", "performance"]
CAPS = [100, 90, 80, 70, 60]
TICK = 3.0


def clamp(v, lo, hi):
    return max(lo, min(hi, v))


class Governor:
    """Pure decisions: step(sample, now) → wanted {profile, fans, cap}. sample: cpu_load, gpu_load (0-100 or
    None), cpu_temp, gpu_temp (°C or None), on_battery."""

    def __init__(self, style="auto", fans="adaptive", cpu_limit=90, gpu_limit=83, ceiling=100):
        self.configure(style, fans, cpu_limit, gpu_limit, ceiling)
        self.load = None          # smoothed demand, 0-100
        self.level = 1            # 0 light, 1 medium, 2 heavy
        self.level_at = -1e9
        self.pen = 0              # thermal steps taken
        self.over_since = None
        self.cool_since = None
        self.pen_at = -1e9
        self.fans = "auto"
        self.fans_at = -1e9
        self.roomy_since = None
        self.last_temp = None
        self.reason = "starting"

    def configure(self, style, fans, cpu_limit, gpu_limit, ceiling):
        self.style = style if style in ("auto", "cool", "full") else "auto"
        self.fan_mode = fans if fans in ("adaptive", "quiet", "max") else "adaptive"
        self.cpu_limit = clamp(int(cpu_limit), 70, 100)
        self.gpu_limit = clamp(int(gpu_limit), 65, 90)
        self.ceiling = max(c for c in CAPS if c <= clamp(int(ceiling), 60, 100))

    def headroom(self, s):
        h = [self.cpu_limit - s["cpu_temp"]] if s.get("cpu_temp") is not None else []
        if s.get("gpu_temp") is not None:
            h.append(self.gpu_limit - s["gpu_temp"])
        return min(h) if h else 99

    def demand(self, s, now):
        raw = max(s.get("cpu_load") or 0, s.get("gpu_load") or 0)
        # smoothing: up only on what held 12 s (the lowest of the last 4 readings: a loading screen doesn't
        # count), then ~15 s; down ~45 s (a menu or a pause doesn't take the power away at once)
        self.raws = (getattr(self, "raws", []) + [raw])[-4:]
        held = min(self.raws)
        if self.load is None:
            self.load = raw
        elif held > self.load:
            self.load += (held - self.load) * (TICK / 15)
        elif raw < self.load:
            self.load += (raw - self.load) * (TICK / 45)
        up = (30, 65)[min(self.level, 1)] + 7      # 37 → medium, 72 → heavy
        down = (None, 30, 65)[self.level]
        new = self.level
        if self.level < 2 and self.load > up:
            new = self.level + 1
        elif self.level > 0 and self.load < down - 7:
            new = self.level - 1
        if new != self.level and now - self.level_at >= 20:
            self.level, self.level_at = new, now

    def step(self, s, now):
        self.demand(s, now)
        room = self.headroom(s)
        # climbing fast (≥ 6 °C in 6 s, two readings in a row) and already within 15 °C of a limit: fans early
        t = s.get("cpu_temp")
        hist = (self.last_temp or [])[-2:] + [t]
        self.last_temp = hist
        rising = None not in hist and len(hist) == 3 and hist[2] > hist[1] > hist[0] and hist[2] - hist[0] >= 6

        # thermal steps: over a limit 12 s → one more; 6 °C under for 30 s → one fewer (each at least 15 s apart)
        if room <= 0:
            self.cool_since = None
            self.over_since = self.over_since if self.over_since is not None else now
            if now - self.over_since >= 12 and now - self.pen_at >= 15 and self.pen < self.max_pen(s):
                self.pen, self.pen_at, self.over_since = self.pen + 1, now, now
        else:
            self.over_since = None
            if room >= 6:
                self.cool_since = self.cool_since if self.cool_since is not None else now
                if self.pen and now - self.cool_since >= 30 and now - self.pen_at >= 15:
                    self.pen, self.pen_at, self.cool_since = self.pen - 1, now, now
            else:
                self.cool_since = None

        # profile by demand and style, then the thermal steps take it down, then the CPU's top speed
        top = 1 if s.get("on_battery") else 2
        want = {"auto": self.level, "cool": max(0, self.level - 1), "full": 2}[self.style]
        want = min(want, top)
        prof = max(0, want - self.pen)
        extra = max(0, self.pen - want)
        cap = min(self.ceiling, CAPS[min(extra, len(CAPS) - 1)])

        # fans: two states; full speed sticks at least 45 s, the curve comes back after 45 s with room
        if self.fan_mode == "max":
            fans = "max"
        else:
            near, roomy = (10, 16) if self.fan_mode == "adaptive" else (4, 10)
            hot = room < near or self.pen > 0 or rising and room < 15
            if self.fan_mode == "adaptive" and self.level == 2:
                hot = True
            if hot:
                fans, self.roomy_since = "max", None
            elif self.fans == "max":
                self.roomy_since = self.roomy_since if self.roomy_since is not None else now
                long_enough = now - self.fans_at >= 45 and now - self.roomy_since >= 45
                fans = "auto" if room >= roomy and long_enough else "max"
            else:
                fans = "auto"
        if fans != self.fans:
            self.fans, self.fans_at = fans, now

        why = ["light", "medium", "heavy"][self.level] + " load"
        if self.pen:
            why += f" · cooling down ({self.pen})"
        elif room < 10:
            why += f" · {room:.0f} °C under a limit"
        self.reason = why
        return {"profile": PROFILES[prof], "fans": fans, "cap": cap}

    def max_pen(self, s):
        top = 1 if s.get("on_battery") else 2
        want = min({"auto": self.level, "cool": max(0, self.level - 1), "full": 2}[self.style], top)
        return want + len(CAPS) - 1


# ---------------------------------------------------------------- sensors and actions
RUN = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
SETTINGS = os.path.expanduser("~/.config/hypr/settings.json")
STATE = os.path.join(RUN, "game-mode")
OUT = os.path.join(RUN, "game-governor.json")
FAN = os.environ.get("HALO_FAN", "/usr/local/bin/halo-fan")   # (tests point it elsewhere)


def read(path, default=""):
    try:
        with open(path) as f:
            return f.read().strip()
    except OSError:
        return default


def find_hwmon(names):
    base = "/sys/class/hwmon"
    for h in sorted(os.listdir(base)):
        if read(f"{base}/{h}/name") in names:
            return f"{base}/{h}"
    return None


def find_gpu():
    base = "/sys/bus/pci/devices"
    for d in sorted(os.listdir(base)):
        if read(f"{base}/{d}/vendor") == "0x10de" and read(f"{base}/{d}/class").startswith("0x03"):
            return f"{base}/{d}"
    return None


class Sensors:
    def __init__(self):
        self.core = find_hwmon({"coretemp", "k10temp", "zenpower"})
        self.gpu_dev = find_gpu()
        self.prev = None
        self.bat = next((f"/sys/class/power_supply/{p}" for p in sorted(os.listdir("/sys/class/power_supply"))
                         if p.startswith("BAT")), None) if os.path.isdir("/sys/class/power_supply") else None

    def cpu_temp(self):
        if not self.core:
            return None
        best = None
        for f in os.listdir(self.core):
            if f.endswith("_label") and read(f"{self.core}/{f}").startswith(("Package", "Tctl", "Tdie")):
                v = read(f"{self.core}/{f[:-6]}_input")
                if v.isdigit():
                    best = max(best or 0, int(v) / 1000)
        return best

    def cpu_load(self):
        # half the average and half the busiest quarter of the cores: games lean on a few threads
        rows = [l.split() for l in read("/proc/stat").splitlines() if l.startswith("cpu") and l[3:4].isdigit()]
        cur = [(sum(map(int, r[1:9])), int(r[4]) + int(r[5])) for r in rows]
        prev, self.prev = self.prev, cur
        if not prev or len(prev) != len(cur):
            return None
        use = []
        for (t1, i1), (t0, i0) in zip(cur, prev):
            dt = t1 - t0
            use.append(100 * (1 - (i1 - i0) / dt) if dt > 0 else 0)
        use.sort(reverse=True)
        q = max(1, len(use) // 4)
        return 0.5 * sum(use) / len(use) + 0.5 * sum(use[:q]) / q

    def gpu_read(self):
        if not self.gpu_dev or read(f"{self.gpu_dev}/power/runtime_status") != "active":
            return None, None
        # idle (a game on the Intel GPU): asked every 30 s only, so it can still fall asleep
        self.idle_skip = getattr(self, "idle_skip", 0)
        if self.idle_skip > 0:
            self.idle_skip -= 1
            return self.last_gpu
        try:
            out = subprocess.run(["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu",
                                  "--format=csv,noheader,nounits"], capture_output=True, text=True, timeout=5).stdout
            u, t = [float(x) for x in out.split("\n")[0].split(",")]
            self.idle_skip = 9 if u < 3 else 0
            self.last_gpu = (u, t)
            return u, t
        except (OSError, ValueError, subprocess.TimeoutExpired):
            return None, None

    def on_battery(self):
        return bool(self.bat) and read(f"{self.bat}/status") == "Discharging"

    def sample(self):
        gl, gt = self.gpu_read()
        return {"cpu_load": self.cpu_load(), "gpu_load": gl, "cpu_temp": self.cpu_temp(), "gpu_temp": gt,
                "on_battery": self.on_battery()}


class Actions:
    def __init__(self, dry):
        self.dry = dry
        self.now = {"profile": None, "fans": None, "cap": 100}
        self.fan_ok = os.access(FAN, os.X_OK)
        self.steps = self.fan_ok and "cpu-60" in read(FAN)   # the stepped CPU caps (older halo-fan: 75 % only)
        self.can_prio = self.fan_ok and "game-prio" in read(FAN)
        self.prioed = set()

    def fan(self, *arg):
        if self.dry or not self.fan_ok:
            return True
        cmd = [FAN, *arg] if os.environ.get("HALO_FAN") else ["sudo", "-n", FAN, *arg]
        return subprocess.run(cmd, capture_output=True).returncode == 0

    def apply(self, want):
        done = []
        if want["profile"] != self.now["profile"]:
            if self.dry or subprocess.run(["powerprofilesctl", "set", want["profile"]], capture_output=True).returncode == 0:
                self.now["profile"] = want["profile"]
                done.append(want["profile"])
        if want["fans"] != self.now["fans"] and self.fan(want["fans"]):
            self.now["fans"] = want["fans"]
            done.append("fans " + want["fans"])
        if want["cap"] != self.now["cap"]:
            c = want["cap"]
            arg = "cpu-full" if c >= 100 else (f"cpu-{c}" if self.steps else "cpu-cap")
            if self.fan(arg):
                self.now["cap"] = c
                done.append(f"CPU top speed {c if self.steps or c >= 100 else 75} %")
        return done

    def prio(self):
        """The games' processes (Activity writes their window's pid to $XDG_RUNTIME_DIR/game-pids) and every
        process under them (Proton: wine, the game, its helpers) ahead of the rest: nice -5, disk priority 0.
        Checked every 30 s: threads and helpers started since get it too."""
        if not self.can_prio:
            return []
        roots = {int(x) for x in read(os.path.join(RUN, "game-pids")).split() if x.isdigit()}
        kids, mine = {}, os.getuid()
        for d in os.listdir("/proc"):
            if not d.isdigit():
                continue
            try:
                if os.stat(f"/proc/{d}").st_uid != mine:
                    continue
                ppid = int(read(f"/proc/{d}/stat").rsplit(")", 1)[1].split()[1])
            except (OSError, IndexError, ValueError):
                continue
            kids.setdefault(ppid, []).append(int(d))
        want, todo = set(), list(roots)
        while todo:
            p = todo.pop()
            if p not in want and os.path.isdir(f"/proc/{p}"):
                want.add(p)
                todo += kids.get(p, [])
        done = []
        for p in sorted(want):
            try:
                nices = [int(read(f"/proc/{p}/task/{t}/stat").rsplit(")", 1)[1].split()[16])
                         for t in os.listdir(f"/proc/{p}/task")]
            except (OSError, IndexError, ValueError):
                continue
            if any(n != -5 for n in nices) and self.fan("game-prio", str(p)):
                if p not in self.prioed:
                    done.append(p)
                self.prioed.add(p)
        self.prioed &= want | {p for p in self.prioed if os.path.isdir(f"/proc/{p}")}
        return [f"priority to {len(done)} game process{'es' if len(done) > 1 else ''}"] if done else []

    def release(self):
        # the profile goes back with game-mode.sh off; the fans, the CPU speed and the priorities are ours
        for p in self.prioed:
            if os.path.isdir(f"/proc/{p}"):
                self.fan("game-prio-off", str(p))
        if self.now["cap"] < 100:
            self.fan("cpu-full")
        if self.now["fans"] == "max":
            self.fan("auto")


def settings():
    try:
        with open(SETTINGS) as f:
            p = json.load(f).get("power") or {}
    except (OSError, ValueError):
        p = {}
    style = (read(STATE).split("\t") + ["", "", ""])[2] or p.get("game_style", "auto")
    return (style, p.get("game_fans", "adaptive"), p.get("game_cpu_temp", 90), p.get("game_gpu_temp", 83),
            p.get("game_cpu_ceiling", 100))


def log(msg):
    print(time.strftime("%H:%M:%S"), msg, flush=True)


def main():
    global OUT
    dry, once = "--dry-run" in sys.argv, "--once" in sys.argv
    if dry:
        OUT += ".dry"                                   # never over a real run's state
    sensors, acts = Sensors(), Actions(dry)
    gov = Governor(*settings())
    stamp, ticks = None, 0
    stop = []
    signal.signal(signal.SIGTERM, lambda *_: stop.append(1))
    signal.signal(signal.SIGINT, lambda *_: stop.append(1))
    sensors.sample()            # the first CPU reading is only a baseline
    time.sleep(1)
    log(f"start · style {gov.style} · fans {gov.fan_mode} · limits CPU {gov.cpu_limit} °C GPU {gov.gpu_limit} °C"
        f" · ceiling {gov.ceiling} %" + (" · dry run" if dry else "") + ("" if acts.fan_ok else " · no halo-fan"))
    try:
        while not stop:
            try:
                m = os.stat(SETTINGS).st_mtime
            except OSError:
                m = None
            if m != stamp:
                stamp = m
                gov.configure(*settings())
            if not dry and not os.path.exists(STATE):
                break                                   # game mode went off without stopping us
            s = sensors.sample()
            want = gov.step(s, time.monotonic())
            done = acts.apply(want)
            ticks += 1
            if ticks % 10 == 1:
                done += acts.prio()
            info = {"load": round(gov.load or 0), "level": ["light", "medium", "heavy"][gov.level],
                    "cpu": s["cpu_temp"], "gpu": s["gpu_temp"], "profile": acts.now["profile"],
                    "fans": acts.now["fans"], "cap": acts.now["cap"], "steps": gov.pen, "why": gov.reason,
                    "limits": [gov.cpu_limit, gov.gpu_limit]}
            with open(OUT + ".tmp", "w") as f:
                json.dump(info, f)
            os.replace(OUT + ".tmp", OUT)
            if done:
                log(f"{', '.join(done)} · {gov.reason} · CPU {s['cpu_temp']} °C GPU {s['gpu_temp']} °C load {info['load']}")
            if once:
                print(json.dumps(info))
                break
            for _ in range(int(TICK * 10)):
                if stop:
                    break
                time.sleep(0.1)
    finally:
        if not dry:
            acts.release()
        try:
            os.remove(OUT)
        except OSError:
            pass
        log("stop")


if __name__ == "__main__":
    main()
