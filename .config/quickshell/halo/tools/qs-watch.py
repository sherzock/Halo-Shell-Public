#!/usr/bin/env python3
"""qs-watch.py DIR — live reload for the HALO shell (ported from rice/qs-watch.py, 2026-11-24).

Watches every real directory reachable from DIR (symlinks followed, so ../wifi-menu/View.qml linked into
the hub counts, ../music-menu does not) with inotify, no inotify-tools needed. Quickshell's own watcher
does not track files loaded by URL, hence this.

After a burst of .qml/.js changes (400 ms quiet) the changed .qml files get a syntax check (Qt6 qmllint)
and it prints ONE line:
  reload <files>                 → valid: shell.qml restarts the shell
  broken <file:line: message>    → not reloaded, the running shell stays as it was
"""
import ctypes, os, select, struct, subprocess, sys, time

IN_CLOSE_WRITE, IN_MOVED_TO, IN_CREATE = 0x8, 0x80, 0x100
QMLLINT = "/usr/lib/qt6/bin/qmllint"
QUIET = 0.4
libc = ctypes.CDLL("libc.so.6", use_errno=True)


def dirs(root):
    seen, out = set(), []
    for base, subdirs, _ in os.walk(root, followlinks=True):
        real = os.path.realpath(base)
        if real in seen or "__pycache__" in real or "/docs" in real or "/.git" in real:
            subdirs[:] = []
            continue
        seen.add(real)
        out.append(real)
    return out


def syntax_errors(files):
    qml = [f for f in files if f.endswith(".qml") and os.path.exists(f)]
    if not qml or not os.access(QMLLINT, os.X_OK):
        return []
    # qmllint itself crashed once (SIGSEGV, 2026-11-16, not reproducible: a file still being written);
    # a crash says nothing about the files, so try again after a moment
    for _ in range(3):
        r = subprocess.run([QMLLINT, *qml], capture_output=True, text=True)
        if r.returncode >= 0:
            break
        time.sleep(0.5)
    home = os.path.expanduser("~/.config/quickshell/halo/")
    return [l.replace("Warning: ", "").replace(home, "").replace(" [syntax]", "")
            for l in (r.stdout + r.stderr).splitlines() if "[syntax]" in l]


def main():
    root = sys.argv[1] if len(sys.argv) > 1 else os.path.dirname(os.path.abspath(__file__))
    fd = libc.inotify_init1(0)
    if fd < 0:
        sys.exit("inotify_init1 failed")
    wd = {}
    for d in dirs(root):
        w = libc.inotify_add_watch(fd, d.encode(), IN_CLOSE_WRITE | IN_MOVED_TO | IN_CREATE)
        if w >= 0:
            wd[w] = d
    pending = set()
    while True:
        ready, _, _ = select.select([fd], [], [], QUIET if pending else None)
        if not ready:   # quiet period after a burst
            errs = syntax_errors(pending)
            names = " ".join(sorted(os.path.basename(p) for p in pending))
            print(f"broken {errs[0]}" if errs else f"reload {names}", flush=True)
            pending.clear()
            continue
        buf = os.read(fd, 65536)
        i = 0
        while i < len(buf):
            w, _mask, _cookie, n = struct.unpack_from("iIII", buf, i)
            name = buf[i + 16:i + 16 + n].rstrip(b"\0").decode(errors="replace")
            i += 16 + n
            if name.endswith((".qml", ".js", ".qsb")) and not name.startswith("."):
                pending.add(os.path.join(wd.get(w, "?"), name))


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
