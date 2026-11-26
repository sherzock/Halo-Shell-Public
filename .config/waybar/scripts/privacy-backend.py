#!/usr/bin/env python3
"""Backend del menú de privacidad (~/.config/quickshell/privacy-menu, Super+O).

  state                   → JSON: uso de mic/cámara/pantalla, escudo DNS (bloqueos de hoy, top, recientes), ghost, pánico,
                            ajustes (clipguard, share_mode) y si falta la instalación de root
  dns on|off              → escudo DNS (hypr-privacy-helper, sudo sin contraseña)
  dns allow|unallow DOM   → lista blanca
  dns update              → baja la lista de bloqueo (hagezi pro) y la instala (timer semanal)
  set KEY true|false      → settings.json privacy.KEY (clipguard, share_mode)
  mic                     → silenciar/activar el micrófono por defecto
  cam off|on              → desconectar/conectar la webcam (bus USB)
Los bloqueos salen de /run/dnscrypt-proxy/blocked.log (tsv); la cuenta del día se guarda en
~/.local/state/hypr-privacy/dns-stats.json (el registro de /run se pierde al reiniciar).
"""
import collections, json, os, subprocess, sys, time, urllib.request

HOME = os.path.expanduser("~")
RUN = os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}")
STATE_DIR = f"{HOME}/.local/state/hypr-privacy"
CACHE = f"{HOME}/.cache/hypr-privacy"
SETTINGS = f"{HOME}/.config/hypr/settings.json"
HELPER = "/usr/local/bin/hypr-privacy-helper"
BLOCKLOG = "/run/dnscrypt-proxy/blocked.log"
STATS = f"{STATE_DIR}/dns-stats.json"
LIST_URL = "https://raw.githubusercontent.com/hagezi/dns-blocklists/main/wildcard/pro-onlydomains.txt"
os.makedirs(STATE_DIR, exist_ok=True)
os.makedirs(CACHE, exist_ok=True)


def sh(*cmd, timeout=10):
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.returncode, r.stdout.strip(), r.stderr.strip()
    except Exception as e:
        return 1, "", str(e)


def helper(*args, timeout=30):
    return sh("sudo", "-n", HELPER, *args, timeout=timeout)


def load(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except Exception:
        return default


def save(path, data):
    with open(path + ".tmp", "w") as f:
        json.dump(data, f)
    os.replace(path + ".tmp", path)


def notify(title, body=""):
    subprocess.Popen(["notify-send", "-a", "Privacy", "-h", "boolean:suppress-sound:true",
                      "-h", "string:x-canonical-private-synchronous:privacy", title, body])


def refresh_bar():
    subprocess.Popen(["quickshell", "ipc", "-c", "rice", "call", "bar", "refresh"],
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ---------- escudo DNS ----------
def dns_on():
    try:
        return os.path.exists("/etc/NetworkManager/conf.d/90-hypr-dns-shield.conf") and \
            "nameserver 127.0.0.1" in open("/etc/resolv.conf").read()
    except OSError:
        return False


def dns_stats():
    """Cuenta los bloqueos nuevos del registro desde la última vez (por inodo y posición)."""
    st = load(STATS, {})
    today = time.strftime("%Y-%m-%d")
    if st.get("date") != today:
        st.update(date=today, today=0, top={})
    st.setdefault("total", 0); st.setdefault("recent", [])
    try:
        s = os.stat(BLOCKLOG)
        off = st.get("offset", 0) if st.get("ino") == s.st_ino and s.st_size >= st.get("offset", 0) else 0
        with open(BLOCKLOG, errors="replace") as f:
            f.seek(off)
            data = f.read()
            st["offset"] = f.tell(); st["ino"] = s.st_ino
        top = collections.Counter(st.get("top", {}))
        for line in data.splitlines():
            parts = line.split("\t")
            if len(parts) < 3:
                continue
            day = parts[0].strip("[]")[:10]
            dom = parts[2].strip().strip('"').rstrip(".")
            st["total"] += 1
            if day == today:
                st["today"] += 1
                top[dom] += 1
            st["recent"] = ([dom] + [d for d in st["recent"] if d != dom])[:10]
        st["top"] = dict(top.most_common(40))
        save(STATS, st)
    except OSError:
        pass
    return st


def blocklist_info():
    try:
        s = os.stat("/etc/dnscrypt-proxy/blocked-names.txt")
        n = int(load(f"{CACHE}/blocklist.meta", {}).get("count", 0))
        return {"size": n, "updated": int(s.st_mtime) if s.st_size > 0 else 0}
    except OSError:
        return {"size": 0, "updated": 0}


def dns_update():
    tmp = f"{CACHE}/blocklist.txt"
    req = urllib.request.Request(LIST_URL, headers={"User-Agent": "hypr-privacy"})
    with urllib.request.urlopen(req, timeout=60) as r, open(tmp + ".part", "wb") as f:
        f.write(r.read())
    os.replace(tmp + ".part", tmp)
    code, out, err = helper("dns", "list", tmp, timeout=120)
    if code != 0:
        raise SystemExit(f"helper: {err or out}")
    save(f"{CACHE}/blocklist.meta", {"count": int(out or 0), "t": int(time.time())})
    print(out)


def settings():
    return load(SETTINGS, {}).get("privacy", {})


def set_setting(key, val):
    s = load(SETTINGS, {})
    s.setdefault("privacy", {})[key] = val
    with open(SETTINGS + ".tmp", "w") as f:
        json.dump(s, f, indent=2); f.write("\n")
    os.replace(SETTINGS + ".tmp", SETTINGS)


def mic_state():
    code, out, _ = sh("pactl", "get-source-mute", "@DEFAULT_SOURCE@")
    return out.endswith("yes")


def state():
    cfg = settings()
    usage = load(f"{RUN}/hypr-privacy.json", {"mic": [], "cam": [], "screen": [], "since": {}})
    ghost = load(f"{STATE_DIR}/ghost.json", {"on": False})
    panic = load(f"{RUN}/hypr-panic", None)
    st = dns_stats()
    cams_off = os.path.exists("/var/lib/hypr-privacy/cams") and os.path.getsize("/var/lib/hypr-privacy/cams") > 0
    print(json.dumps({
        "setup": os.path.exists(HELPER),
        "usage": usage, "mic_muted": mic_state(), "cam_off": cams_off,
        "dns": {"on": dns_on(), "service": sh("systemctl", "is-active", "dnscrypt-proxy")[1],
                "today": st.get("today", 0), "total": st.get("total", 0),
                "top": sorted(st.get("top", {}).items(), key=lambda kv: -kv[1])[:5],
                "recent": st.get("recent", [])[:6], "list": blocklist_info()},
        "ghost": ghost, "panic": panic,
        "clipguard": cfg.get("clipguard", True) is not False,
        "share_mode": cfg.get("share_mode", True) is not False,
        "now": int(time.time()),
    }))


def main(a):
    cmd = a[0] if a else "state"
    if cmd == "state":
        state()
    elif cmd == "dns" and len(a) > 1:
        if a[1] in ("on", "off"):
            code, out, err = helper("dns", a[1])
            if code: notify("DNS shield", f"Couldn't switch it {a[1]}: {err or 'run privacy-root-setup.sh'}"); sys.exit(1)
            notify("DNS shield " + a[1].upper(), "Encrypted DNS + tracker blocking" if a[1] == "on" else "Using the network's DNS")
            refresh_bar()
        elif a[1] in ("allow", "unallow") and len(a) > 2:
            code, _, err = helper("dns", a[1], a[2])
            if code: sys.exit(1)
            notify("DNS shield", f"{a[2]} {'allowed' if a[1] == 'allow' else 'blocked again'}")
        elif a[1] == "update":
            dns_update()
    elif cmd == "set" and len(a) > 2:
        set_setting(a[1], a[2] == "true")
    elif cmd == "mic":
        sh("pactl", "set-source-mute", "@DEFAULT_SOURCE@", "toggle")
    elif cmd == "cam" and len(a) > 1 and a[1] in ("on", "off"):
        code, _, err = helper("cam", a[1])
        if code: notify("Camera", err or "run privacy-root-setup.sh"); sys.exit(1)
        notify("Camera " + ("disconnected" if a[1] == "off" else "back on"),
               "Unplugged from the USB bus until you turn it back on" if a[1] == "off" else "")
    else:
        print(__doc__, file=sys.stderr); sys.exit(1)


if __name__ == "__main__":
    main(sys.argv[1:])
