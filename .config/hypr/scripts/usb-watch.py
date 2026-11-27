#!/usr/bin/env python3
"""Avisos de USB (servicio usb-watch.service) y la parte de usuario del guardián USB (hypr-usb-guard).

  (sin argumentos)  servicio: al enchufar algo en un puerto USB externo, un aviso discreto
                    "New USB: SanDisk Cruzer · storage" (los internos no avisan). Un teclado nuevo avisa más
                    fuerte (un "USB" que se hace pasar por teclado es el ataque BadUSB). Con la pantalla
                    bloqueada no avisa: lo bloquea hypr-usb-guard y se cuenta al desbloquear.
                    Por seguridad: si el guardián se quedó en modo bloqueo sin hyprlock, lo quita.
  locked            lock.sh, antes de hyprlock: activa el guardián
  unlocked          lock.sh, al desbloquear: lo desactiva y avisa de lo bloqueado, con botón "Allow"
  state             JSON para el panel USB GUARD de Privacy (HALO, 2026-11-26); solo lee sysfs
  remember          confía en los USB externos enchufados ahora (botón de ese panel)

Automount (2026-11-27, replaces udiskie — a ~45 MB Python app for this alone): a USB drive's filesystems are
mounted through udisks (udisksctl, no root: polkit lets the active session mount removable drives) when they
appear and, at start, those already plugged in. A notice says where, with "Open". Encrypted volumes aren't
opened (no password prompt here): the notice says to open them from the file manager. Not while locked (the
guard blocks new devices then). settings.json → usb.automount = false turns it off.
"""
import json, os, re, subprocess, sys, threading, time

HELPER = "/usr/local/bin/hypr-usb-guard"
SYS = "/sys/bus/usb/devices"
CLASSES = {"01": "audio", "02": "network", "03": "input", "06": "camera", "07": "printer", "08": "storage",
           "09": "hub", "0a": "network", "0b": "smart card", "0e": "camera", "10": "audio/video",
           "e0": "wireless", "ef": "", "ff": ""}


def attr(dev, name):
    try:
        return open(f"{SYS}/{dev}/{name}").read().strip()
    except OSError:
        return ""


def kinds(dev):
    """Qué es, por sus interfaces; teclado = HID con protocolo de arranque 1."""
    out, keyboard = [], False
    try:
        for e in sorted(os.listdir(f"{SYS}/{dev}")):
            if not e.startswith(dev + ":"):
                continue
            c = attr(f"{dev}/{e}", "bInterfaceClass")
            if c == "03" and attr(f"{dev}/{e}", "bInterfaceProtocol") == "01":
                keyboard = True
            k = CLASSES.get(c, "")
            if k and k not in out:
                out.append(k)
    except OSError:
        pass
    if keyboard:
        out = ["keyboard"] + [k for k in out if k != "input"]
    return out, keyboard


def notify(title, body, urgency="low", actions=None):
    cmd = ["notify-send", "-a", "USB", "-u", urgency, "-h", "boolean:suppress-sound:true", title, body]
    if not actions:
        subprocess.Popen(cmd)
        return None
    for a, label in actions:
        cmd[1:1] = ["-A", f"{a}={label}"]
    return subprocess.run(cmd, capture_output=True, text=True).stdout.strip()


def guard(*args):
    try:
        r = subprocess.run(["sudo", "-n", HELPER, *args], capture_output=True, text=True, timeout=10)
        return r.stdout.strip() if r.returncode == 0 else None
    except Exception:
        return None


def locked():
    return os.path.exists("/run/hypr-usb-guard/locked")


# 2026-11-26: any lock counts, not only hyprlock. With only `pidof hyprlock`, HALO's lock (and the old Quickshell
# lock) looked like "no lock", so the safety check lifted the guard within 15 s of every lock.
LOCKS = [["pidof", "hyprlock"],
         ["pgrep", "-f", "^quickshell -n -p .*/quickshell/halo/lock/shell.qml"],
         ["pgrep", "-f", "^quickshell -n -c lock$"]]


def lock_up():
    return any(subprocess.run(c, capture_output=True).returncode == 0 for c in LOCKS)


def name(dev):
    n = " ".join(x for x in (attr(dev, "manufacturer"), attr(dev, "product")) if x)
    return re.sub(r"\s+", " ", n).strip() or f"device {attr(dev, 'idVendor')}:{attr(dev, 'idProduct')}"


# HALO's device-in / device-out sounds (2026-11-26, tools/make-sounds.py; sound.sh respects Settings' sound
# switches). External devices plugged in are remembered, since a removed one can't be read from sysfs any more.
SOUND = os.path.expanduser("~/.config/hypr/scripts/sound.sh")
present = set()


def sound(name):
    subprocess.Popen([SOUND, name], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def on_add(dev):
    time.sleep(0.6)   # las interfaces aparecen justo después del dispositivo
    if attr(dev, "port/connect_type") not in ("hotplug", "") or (attr(dev, "port/connect_type") == "" and attr(dev, "removable") != "removable"):
        return   # interno (o reenumerado tras suspender): sin aviso
    if locked():
        return
    present.add(dev)
    sound("device-in")
    ks, keyboard = kinds(dev)
    try:   # los conocidos (ya permitidos o enchufados al instalar el guardián) solo avisan discreto
        known = f"{attr(dev, 'idVendor')}:{attr(dev, 'idProduct')}:{attr(dev, 'serial')}" in open("/etc/hypr-usb-guard/known").read().split()
    except OSError:
        known = False
    if keyboard and not known:
        notify("New keyboard connected", f"{name(dev)}\nIf you didn't just plug in a keyboard, unplug it now.", "normal")
    else:
        notify("New USB", name(dev) + (" · " + ", ".join(ks) if ks else ""))


def unlocked():
    out = guard("unlock")
    if not out:
        return
    try:
        blocked = json.loads(out)
    except json.JSONDecodeError:
        return
    for b in blocked:
        dev = b.get("id", "")
        label = " ".join(x for x in (b.get("vendor"), b.get("product")) if x) or f"device {b.get('usb', '')}"
        cls = b.get("classes", "")
        what = "keyboard/input" if "03" in cls.split() else ", ".join(CLASSES.get(c, "") for c in cls.split() if CLASSES.get(c)) or "unknown"
        when = time.strftime("%H:%M", time.localtime(b.get("t", time.time())))

        def ask(dev=dev, label=label, what=what, when=when):
            a = notify("USB blocked while locked", f"{label} ({what}) was plugged in at {when}. It has no driver until you allow it.",
                       "critical", [("allow", "Allow"), ("ignore", "Keep blocked")])
            if a == "allow" and os.path.exists(f"{SYS}/{dev}"):
                guard("allow", dev)
                notify("USB allowed", f"{label} works now and will be trusted next time")
        threading.Thread(target=ask).start()


def automount_on():
    try:
        with open(os.path.expanduser("~/.config/hypr/settings.json")) as f:
            return (json.load(f).get("usb") or {}).get("automount") is not False
    except (OSError, ValueError):
        return True


def mount(devname, label=""):
    """Mount one filesystem through udisks; notify where (or that an encrypted one needs the file manager)."""
    if not automount_on() or locked():
        return
    r = subprocess.run(["udisksctl", "mount", "-b", devname, "--no-user-interaction"],
                       capture_output=True, text=True, timeout=30)
    m = re.search(r" at (/\S.*?)\.?$", r.stdout.strip())
    if r.returncode == 0 and m:
        where = m.group(1)
        def ask():
            if notify("USB drive ready", f"{label or os.path.basename(where)} · {where}", "low", [("open", "Open")]) == "open":
                subprocess.Popen(["xdg-open", where])
        threading.Thread(target=ask, daemon=True).start()


def block_added(ev):
    if ev.get("ID_BUS") != "usb" and ev.get("ID_DRIVE_THUMB") != "1":
        return
    if ev.get("UDISKS_IGNORE") == "1" or ev.get("ID_FS_USAGE") not in ("filesystem", "crypto"):
        return
    label = ev.get("ID_FS_LABEL") or ev.get("ID_MODEL", "").replace("_", " ")
    if ev.get("ID_FS_USAGE") == "crypto":
        if automount_on() and not locked():
            notify("Encrypted USB drive", f"{label or ev.get('DEVNAME', '')} · open it from the file manager to unlock it")
        return
    time.sleep(0.5)   # let udisks see it first
    mount(ev.get("DEVNAME", ""), label)


def mount_present():
    """At start: USB filesystems plugged in before login (what udiskie did when it started)."""
    try:
        out = subprocess.run(["lsblk", "-J", "-o", "PATH,FSTYPE,MOUNTPOINT,TRAN,HOTPLUG,LABEL,TYPE"],
                             capture_output=True, text=True, timeout=10).stdout
        devs = json.loads(out).get("blockdevices") or []
    except (OSError, ValueError, subprocess.SubprocessError):
        return
    def walk(ds, usb=False):
        for d in ds:
            u = usb or d.get("tran") == "usb"
            if u and d.get("fstype") and d.get("fstype") not in ("crypto_LUKS", "swap") and not d.get("mountpoint"):
                mount(d["path"], d.get("label") or "")
            walk(d.get("children") or [], u)
    walk(devs)


def watch():
    seen = {}
    p = subprocess.Popen(["udevadm", "monitor", "--udev", "--subsystem-match=usb/usb_device",
                          "--subsystem-match=block", "--property"], stdout=subprocess.PIPE, text=True)
    threading.Thread(target=mount_present, daemon=True).start()
    ev = {}

    def safety():   # el guardián en modo bloqueo sin ningún bloqueo (lock.sh se mató, el bloqueo se colgó…)
        while True:
            time.sleep(15)
            if locked() and not lock_up():
                unlocked()
    threading.Thread(target=safety, daemon=True).start()

    present.update(d for d in os.listdir(SYS) if re.fullmatch(r"\d+-\d+(\.\d+)*", d) and external(d))
    for line in p.stdout:
        line = line.strip()
        if not line:
            if ev.get("ACTION") == "remove" and ev.get("DEVTYPE") == "usb_device":
                dev = os.path.basename(ev.get("DEVPATH", ""))
                if dev in present and not locked():
                    present.discard(dev)
                    sound("device-out")
            if ev.get("ACTION") == "add" and ev.get("SUBSYSTEM") == "block" and ev.get("DEVNAME"):
                threading.Thread(target=block_added, args=(ev,), daemon=True).start()
            if ev.get("ACTION") == "add" and ev.get("DEVTYPE") == "usb_device":
                dev = os.path.basename(ev.get("DEVPATH", ""))
                if re.fullmatch(r"\d+-\d+(\.\d+)*", dev) and time.time() - seen.get(dev, 0) > 5:
                    seen[dev] = time.time()
                    threading.Thread(target=on_add, args=(dev,), daemon=True).start()
            ev = {}
        elif "=" in line:
            k, _, v = line.partition("=")
            ev[k] = v


def external(dev):
    ct = attr(dev, "port/connect_type")
    return ct == "hotplug" or (ct == "" and attr(dev, "removable") == "removable")


def state():
    """HALO's Privacy panel (2026-11-26): the guard's health and the external devices plugged in now.
    Reads only sysfs and the known list (world-readable); the root helper is never called here."""
    try:
        known = set(open("/etc/hypr-usb-guard/known").read().split())
    except OSError:
        known = set()
    devs = []
    for dev in sorted(os.listdir(SYS)):
        if not re.fullmatch(r"\d+-\d+(\.\d+)*", dev) or not external(dev):
            continue
        ks, _ = kinds(dev)
        ident = f"{attr(dev, 'idVendor')}:{attr(dev, 'idProduct')}:{attr(dev, 'serial')}"
        devs.append({"id": dev, "name": name(dev), "kinds": ks, "known": ident in known,
                     "authorized": attr(dev, "authorized") != "0"})
    print(json.dumps({
        "installed": os.access(HELPER, os.X_OK) and os.path.exists("/etc/udev/rules.d/90-hypr-usb-guard.rules"),
        "watching": subprocess.run(["systemctl", "--user", "is-active", "--quiet", "usb-watch"]).returncode == 0,
        "locked": locked(), "known": len(known), "devices": devs}))


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "watch"
    if cmd == "state":
        state()
    elif cmd == "remember":   # trust the external devices plugged in now (Privacy's button)
        print(guard("remember-current") or "")
    elif cmd == "locked":
        guard("lock")
    elif cmd == "unlocked":
        unlocked()
    else:
        watch()
