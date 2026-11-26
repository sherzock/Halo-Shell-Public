#!/usr/bin/env python3
"""Higiene del portapapeles (servicio clip-guard.service).

Cuando se copia una contraseña:
  - la marca un gestor de contraseñas (tipo x-kde-passwordManagerHint = secret: KeePassXC, etc.; esas
    cliphist ya no las guarda), o
  - lo parece: una sola "palabra" de 10-128 caracteres, sin espacios, que no es una URL ni una ruta, con al
    menos 3 de 4 clases (minúsculas, mayúsculas, dígitos, símbolos) y entropía alta (tokens de API incluidos),
se quita del historial (cliphist) al momento y se borra del portapapeles a los N segundos si sigue ahí,
con el aviso "CLIPBOARD WIPED".
Ajustes (settings.json): privacy.clipguard (true/false), privacy.clipguard_secs (por defecto 30).
"""
import hashlib, json, math, os, re, subprocess, threading, time

SETTINGS = os.path.expanduser("~/.config/hypr/settings.json")
pending = {"token": 0}


def cfg():
    try:
        p = json.load(open(SETTINGS)).get("privacy", {})
    except Exception:
        p = {}
    return p.get("clipguard", True) is not False, int(p.get("clipguard_secs", 30) or 30)


def sh(cmd, inp=None, timeout=3):
    try:
        r = subprocess.run(cmd, input=inp, capture_output=True, timeout=timeout)
        return r.stdout
    except Exception:
        return b""


def entropy(s):
    n = len(s)
    return -sum(c / n * math.log2(c / n) for c in (s.count(ch) for ch in set(s)))


def looks_secret(t):
    if not (10 <= len(t) <= 128) or re.search(r"\s", t):
        return False
    if re.match(r"^(https?|ftp|file)://|^www\.|^[~/.]|^\$|^#", t, re.I) or "/" in t.strip("/")[:-1] and t.count("/") > 1:
        return False
    if re.fullmatch(r"[0-9a-f]{7,64}", t, re.I) or re.fullmatch(r"[0-9.:-]+", t):   # hashes, commits, IPs, fechas
        return False
    if re.fullmatch(r"[\w.+-]+@[\w-]+\.[\w.]+", t):   # correos
        return False
    # Código e identificadores (CamelCase, snake_case, llamadas f(x), {…}) no son contraseñas
    if re.fullmatch(r"([A-Z]?[a-z]{2,}|[A-Z]{2,})([_-]?([A-Z]?[a-z]{2,}|[A-Z]{2,}|\d+))*", t):
        return False
    if re.match(r"v?\d+\.\d+", t):   # versiones
        return False
    if re.search(r"[A-Za-z_]\w*\(.*\)|\{.*\}|\[.*\]|^[\w.-]{3,}=", t) and re.search(r"[a-z]{4,}", t):
        return False
    classes = sum(bool(re.search(p, t)) for p in (r"[a-z]", r"[A-Z]", r"[0-9]", r"[^A-Za-z0-9]"))
    # Lo aleatorio cambia mucho de clase de carácter (Tr0ub4dor&3x); las palabras, poco
    cls = lambda c: 0 if c.islower() else 1 if c.isupper() else 2 if c.isdigit() else 3
    changes = sum(cls(a) != cls(b) for a, b in zip(t, t[1:])) / (len(t) - 1)
    return classes >= 3 and entropy(t) >= 3.3 and changes >= 0.3


def notify(body):
    subprocess.Popen(["notify-send", "-a", "Clipboard", "-u", "low", "-h", "boolean:suppress-sound:true",
                      "-h", "string:x-canonical-private-synchronous:clip-guard", "CLIPBOARD WIPED", body])


def drop_from_history(text):
    """Quita la entrada de cliphist (las marcadas por el gestor ya no se guardan)."""
    lst = sh(["cliphist", "list"]).decode(errors="replace").splitlines()
    for line in lst:
        idx, _, prev = line.partition("\t")
        if prev == text or (len(text) > 100 and prev.startswith(text[:90])):
            sh(["cliphist", "delete"], (line + "\n").encode())


def check():
    on, secs = cfg()
    if not on:
        return
    types = sh(["wl-paste", "--list-types"]).decode(errors="replace").split()
    if not any(t.startswith("text/") or t in ("TEXT", "STRING", "UTF8_STRING") for t in types):
        return
    flagged = "x-kde-passwordManagerHint" in types and sh(["wl-paste", "-t", "x-kde-passwordManagerHint"]).strip() == b"secret"
    text = sh(["wl-paste", "-n", "-t", "text"]).decode(errors="replace")
    if not text:
        return
    if not (flagged or looks_secret(text)):
        pending["token"] += 1   # algo nuevo y normal: anula el borrado pendiente
        return
    digest = hashlib.sha256(text.encode()).hexdigest()
    if not flagged:
        time.sleep(0.4)   # que cliphist la guarde antes de quitarla
        drop_from_history(text)
    pending["token"] += 1
    tok = pending["token"]

    def later():
        time.sleep(secs)
        if pending["token"] != tok:
            return
        now = sh(["wl-paste", "-n", "-t", "text"]).decode(errors="replace")
        if hashlib.sha256(now.encode()).hexdigest() == digest:
            subprocess.run(["wl-copy", "--clear"])
            notify(f"A password was in the clipboard for {secs} s; it's gone now (and not in the history)")
    threading.Thread(target=later, daemon=True).start()


def main():
    # wl-paste --watch ejecuta el comando en cada cambio: aquí solo sirve de "timbre"
    while True:
        p = subprocess.Popen(["wl-paste", "--watch", "echo", "x"], stdout=subprocess.PIPE, text=True)
        for _ in p.stdout:
            try:
                check()
            except Exception as e:
                print("clip-guard:", e, flush=True)
        p.wait()
        time.sleep(3)


if __name__ == "__main__":
    main()
