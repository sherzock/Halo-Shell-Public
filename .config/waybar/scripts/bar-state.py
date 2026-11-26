#!/usr/bin/env python3
"""bar-state.py — the bar's mode state as one long-running process (replaces `bar-backend.sh power`,
which spawned ~12 processes every 3 s). Prints one JSON line at start and then ONLY when something
changes:
  {"gpu", "procs", "game", "focus", "awake", "ghost", "panic", "lofi", "vpn"}   (same keys as before)

Changes are seen at once through inotify (runtime flag files written by game/focus/lofi/awake/panic and
ghost.json); the NVIDIA runtime state, the VPN interface and the awake unit are checked in-process every
3 s (sysfs reads, no subprocesses). Any line on stdin forces a re-read and an emit (`bar refresh` IPC).
"""
import ctypes, json, os, select, struct, sys, time

RUN = os.environ.get("XDG_RUNTIME_DIR", "/tmp")
GHOST_DIR = os.path.expanduser("~/.local/state/hypr-privacy")
GPU = "/sys/bus/pci/devices/0000:02:00.0/power/runtime_status"
AWAKE_UNIT = f"{RUN}/systemd/units/invocation:hypr-awake.service"   # exists only while the unit is loaded
WATCHED = {"game-mode", "focus-mode", "lofi-mode", "hypr-panic", "awake-until", "ghost.json"}
POLL = 3.0

IN_MODIFY, IN_CLOSE_WRITE, IN_MOVED_FROM, IN_MOVED_TO, IN_CREATE, IN_DELETE = 0x2, 0x8, 0x40, 0x80, 0x100, 0x200
MASK = IN_MODIFY | IN_CLOSE_WRITE | IN_MOVED_FROM | IN_MOVED_TO | IN_CREATE | IN_DELETE
libc = ctypes.CDLL("libc.so.6", use_errno=True)


def read(p, default=""):
    try:
        with open(p) as f:
            return f.read().strip()
    except OSError:
        return default


def jfile(p):
    try:
        with open(p) as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


def gpu_procs():
    names = set()
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        fd = f"/proc/{pid}/fd"
        try:
            for n in os.listdir(fd):
                try:
                    t = os.readlink(f"{fd}/{n}")
                except OSError:
                    continue
                if t.startswith("/dev/nvidia") and t[11:12].isdigit():
                    names.add(read(f"/proc/{pid}/comm"))
                    break
        except OSError:
            pass
    return sorted(n for n in names if n)


def awake():
    if not os.path.lexists(AWAKE_UNIT):
        return {"active": False}
    try:
        until = int(read(f"{RUN}/awake-until", "0") or 0)
    except ValueError:
        until = 0
    return {"active": True, "until": until}


def state():
    gpu = read(GPU) == "active"
    ghost = jfile(f"{GHOST_DIR}/ghost.json") or {}
    return {
        "gpu": gpu,
        "procs": gpu_procs() if gpu else [],
        "game": os.path.exists(f"{RUN}/game-mode"),
        "focus": jfile(f"{RUN}/focus-mode"),
        "awake": awake(),
        "ghost": ghost.get("on") is True,
        "panic": os.path.exists(f"{RUN}/hypr-panic"),
        "lofi": jfile(f"{RUN}/lofi-mode"),
        "vpn": os.path.exists("/sys/class/net/proton0"),
    }


def main():
    fd = libc.inotify_init1(0)
    for d in (RUN, GHOST_DIR):
        if os.path.isdir(d):
            libc.inotify_add_watch(fd, d.encode(), MASK)
    last, force, check = None, True, True
    deadline = time.monotonic()
    while True:
        if check or time.monotonic() >= deadline:
            cur = state()
            deadline = time.monotonic() + POLL
            if force or cur != last:
                print(json.dumps(cur, separators=(",", ":")), flush=True)
                last, force = cur, False
        check = False
        ready, _, _ = select.select([fd, sys.stdin], [], [], max(0.0, deadline - time.monotonic()))
        if sys.stdin in ready:
            if not sys.stdin.readline():
                return   # the shell went away
            force = check = True
        if fd in ready:
            buf, i = os.read(fd, 65536), 0
            while i < len(buf):
                ln = struct.unpack_from("iIII", buf, i)[3]
                name = buf[i + 16:i + 16 + ln].split(b"\0", 1)[0].decode(errors="ignore")
                check = check or name in WATCHED
                i += 16 + ln


if __name__ == "__main__":
    try:
        main()
    except (KeyboardInterrupt, BrokenPipeError):
        pass
