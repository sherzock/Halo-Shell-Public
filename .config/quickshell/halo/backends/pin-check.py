#!/usr/bin/env python3
# pin-check.py (2026-12-20, the user: "if it works again later I'll want to update, but I may not remember"):
# packages held back on purpose (pacman's IgnorePkg) and why, so the hold doesn't outlive its reason.
#   ~/.config/hypr/pins.json: {"pins": [{"pkg", "why", "since", "good": version held at,
#                                        "broken": {package: version that broke it, ...}}]}
#   (broken may name other packages too: a new version of any of them may be the fix — e.g. the GPU driver)
#   pin-check.py [--offline]   one JSON line for the shell: [{pkg, why, since, pinned, installed, good,
#                              news: ["xorg-xwayland 26.1.1", ...], resolved}]
# It reads the repos' versions from checkupdates' own copy of the databases (refreshed here, no root; --offline
# uses the copy as it is, else pacman's). A version that isn't the broken one and wasn't told yet → one
# notification, with a button that copies the commands to try it (unpin + update) and to go back.
# Resolved: no longer in IgnorePkg and installed at another version than the broken one (tried and kept) —
# then it says nothing more. Told versions: ~/.local/state/halo/pins-state.json.
import json, os, re, subprocess, sys, time

HOME = os.path.expanduser("~")
PINS = os.path.join(HOME, ".config/hypr/pins.json")
STATE = os.path.join(HOME, ".local/state/halo/pins-state.json")
DB = os.environ.get("CHECKUPDATES_DB") or os.path.join(os.environ.get("TMPDIR", "/tmp"), f"checkup-db-{os.getuid()}")


def load(path, default):
    try:
        with open(path) as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def ignored():
    out = set()
    try:
        with open(os.environ.get("PIN_PACMAN_CONF", "/etc/pacman.conf")) as f:   # (tests)
            for line in f:
                m = re.match(r"\s*IgnorePkg\s*=\s*(.*)", line)
                if m:
                    out.update(m.group(1).split())
    except OSError:
        pass
    return out


def run(cmd):
    try:
        env = dict(os.environ, LC_ALL="C")   # pacman speaks the user's language ("Versión"): fields in English
        return subprocess.run(cmd, capture_output=True, text=True, timeout=120, env=env).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def installed(pkg):
    out = run(["pacman", "-Q", pkg]).split()
    return out[1] if len(out) == 2 else ""


def repo(pkg, use_db):
    cmd = ["pacman", "-Si", pkg] + (["--dbpath", DB] if use_db else [])
    m = re.search(r"^Version\s*:\s*(\S+)", run(cmd), re.M)
    return m.group(1) if m else ""


def cached(pkg, version):
    p = f"/var/cache/pacman/pkg/{pkg}-{version}-x86_64.pkg.tar.zst"
    return p if os.path.exists(p) else ""


def commands(pkg, good):
    back = cached(pkg, good)
    lines = [f"# try the new version: {pkg} out of IgnorePkg, then update",
             f"sudo sed -i -E '/^IgnorePkg/s/(\\s|=){pkg}(\\s|$)/\\1\\2/' /etc/pacman.conf && sudo pacman -Syu"]
    if back:
        lines += [f"# if it breaks again: back to {good}, held again (then log out and in)",
                  f"sudo pacman -U {back} && sudo sed -i -E '/^IgnorePkg/{{/{pkg}/!s/$/ {pkg}/}};s/^#IgnorePkg *=.*/IgnorePkg = {pkg}/' /etc/pacman.conf"]
    return "\n".join(lines) + "\n"


def notify(pkg, why, news, good):
    body = (", ".join(news) + " — maybe the reason it's held is fixed"
            + (f" ({why})" if why else "") + ". The button copies the commands to try it and to go back.")
    script = ('a=$(notify-send -a Updates -h boolean:suppress-sound:true -A copy="Copy the commands" --wait "$1" "$2");'
              ' [ "$a" = copy ] && printf %s "$3" | wl-copy')
    subprocess.Popen(["sh", "-c", script, "sh", f"New version for a held package · {pkg}", body, commands(pkg, good)],
                     start_new_session=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def main():
    pins = load(PINS, {}).get("pins") or []
    if not pins:
        print("[]")
        return
    offline = "--offline" in sys.argv
    if not offline:
        run(["checkupdates", "--nocolor"])          # refreshes its copy of the databases (exit 2 = nothing new)
    use_db = os.path.isdir(os.path.join(DB, "sync"))
    held, state, out = ignored(), load(STATE, {}), []
    for p in pins:
        pkg = p.get("pkg", "")
        if not pkg:
            continue
        broken = p.get("broken") or {}
        inst, pinned = installed(pkg), pkg in held
        resolved = not pinned and inst and inst != broken.get(pkg)
        news = []
        for name, bad in broken.items():
            v = repo(name, use_db)
            if v and v != bad and (name != pkg or v != inst):
                news.append(f"{name} {v}")
        told = state.get(pkg, [])
        fresh = [n for n in news if n not in told]
        if fresh and pinned and not resolved:
            notify(pkg, p.get("why", ""), fresh, p.get("good") or inst)
            state[pkg] = sorted(set(told) | set(fresh))
        out.append({"pkg": pkg, "why": p.get("why", ""), "since": p.get("since", ""), "pinned": pinned,
                    "installed": inst, "good": p.get("good", ""), "news": news, "resolved": bool(resolved)})
    os.makedirs(os.path.dirname(STATE), exist_ok=True)
    with open(STATE + ".tmp", "w") as f:
        json.dump(state, f)
    os.replace(STATE + ".tmp", STATE)
    print(json.dumps(out))


if __name__ == "__main__":
    main()
