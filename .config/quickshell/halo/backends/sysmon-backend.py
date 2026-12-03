#!/usr/bin/env python3
"""System monitor backend for ~/.config/quickshell/sysmon-menu.

Prints one JSON line every INTERVAL seconds while the panel is open (it dies with the panel:
the next write after the pipe closes raises BrokenPipeError).

Reads /proc and /sys only. The NVIDIA dGPU is queried with nvidia-smi ONLY if it is already
awake (runtime_status == active); querying it while in D3cold would wake it up and burn watts.
"""
import json
import os
import subprocess
import sys
import time

INTERVAL = 1.5
# the GPUs, by vendor + display class (2026-11-27: was this laptop's NVIDIA at 0000:02:00.0). 2026-12-03: AMD and
# Intel too. The one shown is the NVIDIA, else an AMD (its own sysfs counters), else the Intel (no load counter
# without root); "hybrid" = more than one, so the panel can say "dGPU asleep" only where that means something.
VENDORS = {"0x10de": "nvidia", "0x1002": "amd", "0x8086": "intel"}
def _gpus():
    out = []
    for d in sorted(os.listdir("/sys/bus/pci/devices")):
        base = f"/sys/bus/pci/devices/{d}"
        try:
            if open(f"{base}/class").read().startswith("0x03"):
                out.append((VENDORS.get(open(f"{base}/vendor").read().strip(), "other"), base))
        except OSError:
            pass
    return out
GPUS = _gpus()
GPU_VENDOR, GPU_PCI = next(((v, b) for want in ("nvidia", "amd", "intel", "other") for v, b in GPUS if v == want), ("", ""))
HYBRID = len(GPUS) > 1
PAGE = os.sysconf("SC_PAGE_SIZE")
TICKS = os.sysconf("SC_CLK_TCK")
NCPU = os.cpu_count() or 1
MY_UID = os.getuid()


def read(path, default=""):
    try:
        with open(path) as f:
            return f.read()
    except OSError:
        return default


def find_hwmon(name):
    base = "/sys/class/hwmon"
    for h in sorted(os.listdir(base)):
        if read(f"{base}/{h}/name").strip() == name:
            return f"{base}/{h}"
    return None


# CPU temperature: Intel coretemp, AMD k10temp / zenpower (2026-11-27: was coretemp only)
CORETEMP = find_hwmon("coretemp") or find_hwmon("k10temp") or find_hwmon("zenpower")


def find_fans():
    """the laptop maker's fan sensor (HP "hp", thinkpad, dell_smm, asus…), else any hwmon with a fan reading but
    the generic acpi_fan (often a constant). Was "hp" only (2026-11-27)."""
    base = "/sys/class/hwmon"
    for name in ("hp", "thinkpad", "dell_smm", "asus", "asus_ec_sensors", "applesmc"):
        h = find_hwmon(name)
        if h and os.path.exists(f"{h}/fan1_input"):
            return h
    for h in sorted(os.listdir(base)):
        if os.path.exists(f"{base}/{h}/fan1_input") and read(f"{base}/{h}/name").strip() != "acpi_fan":
            return f"{base}/{h}"
    return None


FANS = find_fans()
NVME = find_hwmon("nvme")
BAT = next((f"/sys/class/power_supply/{d}" for d in sorted(os.listdir("/sys/class/power_supply"))
            if d.startswith("BAT")), None)


def cpu_times():
    """[(total, idle)] for the aggregate line + every core."""
    out = []
    for line in read("/proc/stat").splitlines():
        if not line.startswith("cpu"):
            break
        v = list(map(int, line.split()[1:9]))
        out.append((sum(v), v[3] + v[4]))
    return out


def net_bytes():
    rx = tx = 0
    for line in read("/proc/net/dev").splitlines()[2:]:
        name, data = line.split(":", 1)
        name = name.strip()
        if name == "lo" or name.startswith(("veth", "docker", "br-", "virbr")):
            continue
        f = data.split()
        rx += int(f[0]); tx += int(f[8])
    return rx, tx


def disk_bytes():
    r = w = 0
    for line in read("/proc/diskstats").splitlines():
        f = line.split()
        dev = f[2]
        # whole disks only (nvme0n1, sda), not partitions
        if (dev.startswith("nvme") and "p" not in dev[4:]) or (dev.startswith("sd") and dev[-1].isalpha()):
            r += int(f[5]) * 512; w += int(f[9]) * 512
    return r, w


def processes():
    """{pid: (name, cpu_ticks, rss_bytes, uid)}"""
    procs = {}
    for pid in os.listdir("/proc"):
        if not pid.isdigit():
            continue
        try:
            with open(f"/proc/{pid}/stat") as f:
                s = f.read()
            st = os.stat(f"/proc/{pid}")
        except OSError:
            continue
        lp, rp = s.find("("), s.rfind(")")
        name = s[lp + 1:rp]
        f = s[rp + 2:].split()
        # f[0] = state (field 3); utime/stime = fields 14/15, rss = field 24 (pages)
        ticks = int(f[11]) + int(f[12])
        rss = int(f[21]) * PAGE
        if rss == 0:   # kernel threads
            continue
        procs[int(pid)] = (name, ticks, rss, st.st_uid)
    return procs


def cmdline_name(pid, fallback):
    """comm is cut at 15 chars; use the executable name from cmdline when it is longer."""
    if len(fallback) < 15:
        return fallback
    raw = read(f"/proc/{pid}/cmdline").split("\0")[0]
    return os.path.basename(raw) or fallback


def amd_gpu():
    # amdgpu's own counters; read only while it is awake (reading them can wake a sleeping dGPU)
    num = lambda p: int(read(p, "0").strip() or 0)
    hw = next((f"{GPU_PCI}/hwmon/{h}" for h in sorted(os.listdir(f"{GPU_PCI}/hwmon"))), "") if os.path.isdir(f"{GPU_PCI}/hwmon") else ""
    return {"awake": True, "util": num(f"{GPU_PCI}/gpu_busy_percent"), "temp": num(f"{hw}/temp1_input") / 1000 if hw else 0,
            "watts": num(f"{hw}/power1_average") / 1e6 if hw else 0,
            "memUsed": num(f"{GPU_PCI}/mem_info_vram_used") / 1048576, "memTotal": num(f"{GPU_PCI}/mem_info_vram_total") / 1048576}


def gpu():
    base = {"vendor": GPU_VENDOR, "hybrid": HYBRID}
    if GPU_VENDOR in ("intel", "other", ""):
        return dict(base, awake=GPU_VENDOR != "", status="no counters" if GPU_VENDOR else "absent")
    status = read(f"{GPU_PCI}/power/runtime_status").strip()
    if status not in ("active", ""):   # "" = no runtime PM there (a desktop card): always awake
        return dict(base, awake=False, status=status)
    if GPU_VENDOR == "amd":
        return dict(base, **amd_gpu())
    try:
        out = subprocess.run(
            ["nvidia-smi", "--query-gpu=utilization.gpu,temperature.gpu,power.draw,memory.used,memory.total",
             "--format=csv,noheader,nounits"], capture_output=True, text=True, timeout=3).stdout
        u, t, p, mu, mt = [x.strip() for x in out.strip().split(",")]
        num = lambda x: float(x) if x.replace(".", "", 1).isdigit() else 0
        return dict(base, awake=True, util=num(u), temp=num(t), watts=num(p), memUsed=num(mu), memTotal=num(mt))
    except Exception:
        return dict(base, awake=True)


def meminfo():
    m = {}
    for line in read("/proc/meminfo").splitlines():
        k, v = line.split(":", 1)
        m[k] = int(v.split()[0]) * 1024
    return m


def main():
    prev_cpu = cpu_times()
    prev_net = net_bytes()
    prev_disk = disk_bytes()
    prev_procs = processes()
    prev_t = time.monotonic()
    names = {}
    wait = 0.3   # first sample fast, so the panel fills right after opening; rates are per dt
    while True:
        time.sleep(wait)
        wait = INTERVAL
        now = time.monotonic()
        dt = now - prev_t
        cpu = cpu_times()
        usage = []
        for (t1, i1), (t2, i2) in zip(prev_cpu, cpu):
            dtot = t2 - t1
            usage.append(round(100 * (dtot - (i2 - i1)) / dtot, 1) if dtot > 0 else 0)
        net = net_bytes(); disk = disk_bytes(); procs = processes()

        total_ticks = dt * TICKS * NCPU
        rows = []
        for pid, (name, ticks, rss, uid) in procs.items():
            old = prev_procs.get(pid)
            d = ticks - old[1] if old and old[0] == name else 0
            rows.append((pid, name, max(0.0, 100 * d / total_ticks), rss, uid))
        top = sorted(rows, key=lambda r: -r[2])[:25] + sorted(rows, key=lambda r: -r[3])[:25]
        seen, plist = set(), []
        for pid, name, c, rss, uid in top:
            if pid in seen:
                continue
            seen.add(pid)
            if pid not in names:
                names[pid] = cmdline_name(pid, name)
            plist.append({"pid": pid, "name": names[pid], "cpu": round(c, 1), "mem": rss, "own": uid == MY_UID})
        names = {p: n for p, n in names.items() if p in procs}

        m = meminfo()
        temp = int(read(f"{CORETEMP}/temp1_input", "0")) // 1000 if CORETEMP else None
        fans = []
        if FANS:
            for i in (1, 2, 3):
                v = read(f"{FANS}/fan{i}_input").strip()
                if v:
                    fans.append(int(v))
        bat = None
        if BAT:
            pw = read(f"{BAT}/power_now").strip()
            if pw:
                watts = int(pw) / 1e6
            else:   # this battery only reports current (µA) and voltage (µV)
                watts = int(read(f"{BAT}/current_now", "0") or 0) * int(read(f"{BAT}/voltage_now", "0") or 0) / 1e12
            bat = {"status": read(f"{BAT}/status").strip(), "capacity": int(read(f"{BAT}/capacity", "0") or 0),
                   "watts": round(watts, 1)}
        out = {
            "cpu": usage[0] if usage else 0,
            "cores": usage[1:],
            "temp": temp,
            "freq": round(sum(int(read(f"/sys/devices/system/cpu/cpu{i}/cpufreq/scaling_cur_freq", "0") or 0)
                              for i in range(NCPU)) / NCPU / 1e6, 2),
            "memUsed": m.get("MemTotal", 0) - m.get("MemAvailable", 0),
            "memTotal": m.get("MemTotal", 0),
            "swapUsed": m.get("SwapTotal", 0) - m.get("SwapFree", 0),
            "swapTotal": m.get("SwapTotal", 0),
            "netRx": max(0, (net[0] - prev_net[0]) / dt),
            "netTx": max(0, (net[1] - prev_net[1]) / dt),
            "diskR": max(0, (disk[0] - prev_disk[0]) / dt),
            "diskW": max(0, (disk[1] - prev_disk[1]) / dt),
            "nvmeTemp": int(read(f"{NVME}/temp1_input", "0")) // 1000 if NVME else None,
            "fans": fans,
            "battery": bat,
            "gpu": gpu(),
            "uptime": float(read("/proc/uptime", "0 0").split()[0]),
            "procs": plist,
        }
        sys.stdout.write(json.dumps(out, separators=(",", ":")) + "\n")
        sys.stdout.flush()
        prev_cpu, prev_net, prev_disk, prev_procs, prev_t = cpu, net, disk, procs, now


if __name__ == "__main__":
    try:
        main()
    except (BrokenPipeError, KeyboardInterrupt):
        pass
