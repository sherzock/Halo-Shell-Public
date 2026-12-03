#!/usr/bin/env python3
"""power-log.py — the battery over the last day, for the hub's Control tab (2026-12-03).

  power-log.py sample   one record (halo-power-log.timer, every 2 min): charge %, watts, plugged in or not, and
                        the CPU time each app used since the last record
  power-log.py json     the last 24 h for the hub: {"pts": [{t, pct, w, ac}], "apps": [{name, share}],
                        "avgW": watts on battery, "hours": hours on battery}

Data: ~/.local/state/halo/power.jsonl (one line per sample, 48 h kept, ~200 KB at most) and power-cpu.json (the
CPU counters of the last sample). Without a battery it does nothing.
"Apps": each process counts for its top ancestor below the session (Hyprland / systemd --user), so a browser's
content processes count as the browser and a build in a terminal counts as the terminal — the window you would
close to save power. CPU time is the stand-in for energy: the kernel has no per-app watts.
"""
import glob, json, os, sys, time

STATE = os.path.join(os.path.expanduser("~"), ".local/state/halo")
LOG = os.path.join(STATE, "power.jsonl")
CPU = os.path.join(STATE, "power-cpu.json")
KEEP = 48 * 3600
TICK = os.sysconf("SC_CLK_TCK")
SESSION = {"Hyprland", "systemd", "uwsm", "start-hyprland", "sddm-helper", "sddm", "login", "dbus-broker",
           "dbus-daemon", "(sd-pam)"}


def battery():
    for b in sorted(glob.glob("/sys/class/power_supply/BAT*")):
        if open(os.path.join(b, "type")).read().strip() != "Battery":
            continue
        rd = lambda f: open(os.path.join(b, f)).read().strip() if os.path.exists(os.path.join(b, f)) else None
        try:
            pct = int(rd("capacity"))
        except (TypeError, ValueError):
            continue
        st = rd("status") or "Unknown"
        w = None
        if rd("power_now") is not None:
            w = int(rd("power_now")) / 1e6
        elif rd("current_now") is not None and rd("voltage_now") is not None:
            w = int(rd("current_now")) * int(rd("voltage_now")) / 1e12
        return pct, st, abs(w) if w is not None else None
    return None


def on_ac():
    for p in glob.glob("/sys/class/power_supply/*"):
        try:
            if open(os.path.join(p, "type")).read().strip() == "Mains" and open(os.path.join(p, "online")).read().strip() == "1":
                return True
        except OSError:
            pass
    return False


def procs():
    """pid → (ppid, comm, cpu ticks, start ticks) for this user's processes"""
    uid, out = os.getuid(), {}
    for d in os.listdir("/proc"):
        if not d.isdigit():
            continue
        try:
            if os.stat("/proc/" + d).st_uid != uid:
                continue
            s = open(f"/proc/{d}/stat").read()
        except OSError:
            continue
        i = s.rfind(")")
        comm = s[s.find("(") + 1:i]
        f = s[i + 2:].split()
        out[int(d)] = (int(f[1]), comm, int(f[11]) + int(f[12]), int(f[19]))
    return out


def app_of(pid, ps, memo):
    """the top ancestor below the session: the app as it was launched"""
    chain, p = [], pid
    while p in ps and p not in memo:
        chain.append(p)
        pp, comm = ps[p][0], ps[p][1]
        if pp not in ps or ps[pp][1] in SESSION or pp <= 1:
            break
        p = pp
    top = memo.get(p) if p in memo else (ps[chain[-1]][1] if chain else "?")
    for c in chain:
        memo[c] = top
    return top


def sample():
    b = battery()
    if not b:
        return
    pct, st, w = b
    now = time.time()
    ps = procs()
    try:
        prev = json.load(open(CPU))
    except (OSError, ValueError):
        prev = {}
    boot = time.time() - float(open("/proc/uptime").read().split()[0])
    last_t = prev.get("t", 0)
    apps, memo = {}, {}
    old = prev.get("pids", {})
    for pid, (pp, comm, ticks, start) in ps.items():
        before = old.get(str(pid))
        if before is not None and before[1] == start:
            d = ticks - before[0]
        elif last_t and boot + start / TICK > last_t:   # started since the last sample: all of it is new
            d = ticks
        else:
            d = 0
        if d > 0:
            a = app_of(pid, ps, memo)
            apps[a] = apps.get(a, 0) + d / TICK
    os.makedirs(STATE, exist_ok=True)
    tmp = CPU + ".tmp"
    with open(tmp, "w") as f:
        json.dump({"t": now, "pids": {str(p): [v[2], v[3]] for p, v in ps.items()}}, f)
    os.replace(tmp, CPU)
    top = dict(sorted(apps.items(), key=lambda x: -x[1])[:8])
    rec = {"t": round(now), "pct": pct, "st": st, "w": round(w, 2) if w is not None else None, "ac": on_ac(),
           "apps": {k: round(v, 1) for k, v in top.items()} if last_t and now - last_t < 900 else {}}
    lines = []
    try:
        lines = [l for l in open(LOG) if l.strip()]
    except OSError:
        pass
    keep = []
    for l in lines:
        try:
            if json.loads(l)["t"] >= now - KEEP:
                keep.append(l if l.endswith("\n") else l + "\n")
        except (ValueError, KeyError):
            pass
    keep.append(json.dumps(rec, separators=(",", ":")) + "\n")
    with open(LOG + ".tmp", "w") as f:
        f.writelines(keep)
    os.replace(LOG + ".tmp", LOG)


def summary():
    now = time.time()
    recs = []
    try:
        for l in open(LOG):
            try:
                r = json.loads(l)
                if r["t"] >= now - 24 * 3600:
                    recs.append(r)
            except (ValueError, KeyError):
                pass
    except OSError:
        pass
    apps, ws, batt_s = {}, [], 0.0
    for a, b in zip(recs, recs[1:]):
        if not b.get("ac") and b["t"] - a["t"] < 900:
            batt_s += b["t"] - a["t"]
            if b.get("w") is not None and b["w"] > 0:
                ws.append(b["w"])
            for k, v in b.get("apps", {}).items():
                apps[k] = apps.get(k, 0) + v
    on_batt = bool(apps)
    if not apps:   # no time on battery yet today: what used the CPU at all
        for r in recs:
            for k, v in r.get("apps", {}).items():
                apps[k] = apps.get(k, 0) + v
    tot = sum(apps.values()) or 1
    top = [{"name": k, "share": round(100 * v / tot)} for k, v in sorted(apps.items(), key=lambda x: -x[1])[:4]]
    print(json.dumps({"now": round(now), "pts": [{"t": r["t"], "pct": r["pct"], "w": r.get("w"), "ac": r.get("ac", False)} for r in recs],
                      "apps": top, "appsOnBattery": on_batt,
                      "avgW": round(sum(ws) / len(ws), 1) if ws else None, "hours": round(batt_s / 3600, 1)}))


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else ""
    if cmd == "sample":
        sample()
    elif cmd == "json":
        summary()
    else:
        print(__doc__)
        sys.exit(2)
