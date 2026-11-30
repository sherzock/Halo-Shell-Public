#!/usr/bin/env python3
"""Clipboard hygiene (clip-guard.service).

When a password is copied:
  - a password manager marks it (type x-kde-passwordManagerHint = secret: KeePassXC, etc.; cliphist
    doesn't keep those anyway), or
  - it looks like one: a single "word" of 10-128 characters, no spaces, not a URL or a path, with at
    least 3 of 4 classes (lower case, upper case, digits, symbols) and high entropy (API tokens included),
it's removed from the history (cliphist) at once and wiped from the clipboard after N seconds if still there,
with the notice "CLIPBOARD WIPED".
Settings (settings.json): privacy.clipguard (true/false), privacy.clipguard_secs (30 by default).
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
    # Code and identifiers (CamelCase, snake_case, f(x) calls, {…}) aren't passwords
    if re.fullmatch(r"([A-Z]?[a-z]{2,}|[A-Z]{2,})([_-]?([A-Z]?[a-z]{2,}|[A-Z]{2,}|\d+))*", t):
        return False
    if re.match(r"v?\d+\.\d+", t):   # versiones
        return False
    if re.search(r"[A-Za-z_]\w*\(.*\)|\{.*\}|\[.*\]|^[\w.-]{3,}=", t) and re.search(r"[a-z]{4,}", t):
        return False
    classes = sum(bool(re.search(p, t)) for p in (r"[a-z]", r"[A-Z]", r"[0-9]", r"[^A-Za-z0-9]"))
    # Random text changes character class a lot (Tr0ub4dor&3x); words, little
    cls = lambda c: 0 if c.islower() else 1 if c.isupper() else 2 if c.isdigit() else 3
    changes = sum(cls(a) != cls(b) for a, b in zip(t, t[1:])) / (len(t) - 1)
    return classes >= 3 and entropy(t) >= 3.3 and changes >= 0.3


def notify(body):
    subprocess.Popen(["notify-send", "-a", "Clipboard", "-u", "low", "-h", "boolean:suppress-sound:true",
                      "-h", "string:x-canonical-private-synchronous:clip-guard", "CLIPBOARD WIPED", body])


def drop_from_history(text):
    """Removes the entry from cliphist (the ones a password manager marks aren't saved anyway)."""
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
        pending["token"] += 1   # something new and normal: cancels the pending wipe
        return
    digest = hashlib.sha256(text.encode()).hexdigest()
    if not flagged:
        time.sleep(0.4)   # let cliphist save it before removing it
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
    # wl-paste --watch runs the command on each change: here it only serves as a "doorbell"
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
