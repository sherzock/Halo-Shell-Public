#!/usr/bin/env python3
"""ci-compare.py SHOTS --base URL [--mem FILE] [--metrics OUT.json] [--changes DIR] [--version V] [--commit SHA]
— what changed since the last published version (2026-12-16). Run by the CI's boot job after ci-boot.sh.

  screens: every panel ci-boot.sh shot (SHOTS/dark, SHOTS/light) against the same picture in the published gallery
           (URL/img/MODE-NAME.jpg, the last push to main). Both are scaled to 960 px and compared with a fuzz that
           ignores JPEG noise and the film grain. Measured on the VM (2026-12-16): the same code differs by up to
           1.5 % (clocks, live numbers, timestamps); another hub tab is 3.7 %, another settings section 2 %. So ≥ 2 %
           is called out, and from 1 % a before | after | changes picture goes to DIR (uploaded with the shots).
           A one-line nudge (a margin, a centred label) stays under the noise: this catches screens, not pixels.
  memory:  tools/mem-probe.sh's lines (FILE) → PSS idle and after every panel, against the gallery's metrics.json;
           ≥ 10 % more is called out. OUT.json = that history plus this run (≤ 60 runs), for the gallery to publish.
Report: GitHub annotations (::warning) and a table in the run's summary ($GITHUB_STEP_SUMMARY). It never fails the
run: a change can be the point of the commit; it's there to be looked at, not to block.
Needs ImageMagick (magick). No URL reachable (first run, Pages off, offline): it says so and compares nothing.
"""
import datetime, json, os, re, subprocess, sys, tempfile, urllib.request

HERE = os.path.dirname(os.path.abspath(__file__))
FLAG = 2.0           # % of pixels: called out
SHOW = 1.0           # % of pixels: a picture of the change is kept
MEM_FLAG = 10.0      # % more PSS
W, H = 960, 540


def opts(argv):
    o = {"shots": None}
    it = iter(argv)
    for a in it:
        if a.startswith("--"):
            o[a[2:]] = next(it, "")
        else:
            o["shots"] = a
    return o


def fetch(url, dest):
    try:
        req = urllib.request.Request(url, headers={"User-Agent": "halo-ci"})
        with urllib.request.urlopen(req, timeout=20) as r, open(dest, "wb") as f:
            f.write(r.read())
        return True
    except Exception:
        return False


def changed(a, b):
    """% of pixels that differ between two pictures (both scaled to W×H), or None"""
    r = subprocess.run(["magick", "compare", "-metric", "AE", "-fuzz", "8%",
                        "(", a, "-resize", f"{W}x{H}!", ")", "(", b, "-resize", f"{W}x{H}!", ")", "null:"],
                       capture_output=True, text=True)
    m = re.match(r"\s*([0-9.e+]+)", r.stderr)
    return None if not m else 100.0 * float(m.group(1)) / (W * H)


def triptych(before, after, out):
    subprocess.run(["magick",
                    "(", before, "-resize", f"{W}x{H}!", ")",
                    "(", after, "-resize", f"{W}x{H}!", ")",
                    "(", before, "-resize", f"{W}x{H}!", after, "-resize", f"{W}x{H}!", "-fuzz", "8%",
                    "-compose", "difference", "-composite", "-threshold", "8%", "-fill", "#8f8cff", "-opaque", "white", ")",
                    "+append", "-quality", "80", out], check=False)


def mem_lines(path):
    """mem-probe.sh's output → {"idle": PSS, "panels": PSS}"""
    out = {}
    try:
        for line in open(path):
            m = re.search(r"PSS\s+(\d+) MB", line)
            if m:
                out["panels" if "panel" in line else "idle"] = int(m.group(1))
    except OSError:
        pass
    return out


def main():
    o = opts(sys.argv[1:])
    if not o["shots"] or "base" not in o:
        print(__doc__); sys.exit(2)
    base = o["base"].rstrip("/")
    sys.path.insert(0, HERE)
    import importlib.util
    spec = importlib.util.spec_from_file_location("ci_gallery", os.path.join(HERE, "ci-gallery.py"))
    gal = importlib.util.module_from_spec(spec); spec.loader.exec_module(gal)
    names = [(n, t if g == t else f"{g} · {t}") for n, g, t, _, _ in gal.ITEMS]
    tmp = tempfile.mkdtemp(prefix="halo-compare.")
    summary, notes = [], []

    # ---- screens ----
    rows, reachable = [], False
    for mode in ("dark", "light"):
        d = os.path.join(o["shots"], mode)
        if not os.path.isdir(d):
            continue
        for name, title in names:
            cur = os.path.join(d, name + ".png")
            if not os.path.exists(cur):
                continue
            old = os.path.join(tmp, f"{mode}-{name}.jpg")
            if not fetch(f"{base}/img/{mode}-{name}.jpg", old):
                rows.append((mode, title, None, "new (not in the gallery yet)"))
                continue
            reachable = True
            pct = changed(old, cur)
            if pct is None:
                rows.append((mode, title, None, "couldn't compare"))
                continue
            note = ""
            if pct >= SHOW and o.get("changes"):
                os.makedirs(o["changes"], exist_ok=True)
                triptych(old, cur, os.path.join(o["changes"], f"{mode}-{name}.jpg"))
                note = f"changes/{mode}-{name}.jpg"
            if pct >= FLAG:
                notes.append(f"{title} ({mode}) changed {pct:.1f} %")
            rows.append((mode, title, pct, note))
    summary.append("## Screens since the last published version\n")
    if not reachable:
        summary.append(f"No published gallery to compare with ({base}): the first run, or Pages is off.\n")
    else:
        flagged = [r for r in rows if r[2] is not None and r[2] >= FLAG]
        summary.append(f"{len(flagged)} of {len(rows)} screens changed ≥ {FLAG:g} % "
                       f"(before · after · changes in the run's *halo-ci-shots* artifact, `changes/`).\n")
        summary.append("| screen | mode | changed | |\n|---|---|---:|---|")
        for mode, title, pct, note in sorted(rows, key=lambda r: -(r[2] or 0)):
            mark = "**" if pct is not None and pct >= FLAG else ""
            summary.append(f"| {mark}{title}{mark} | {mode} | {'—' if pct is None else f'{pct:.1f} %'} | {note} |")
        summary.append("")

    # ---- memory ----
    mem = mem_lines(o["mem"]) if o.get("mem") else {}
    hist_path = os.path.join(tmp, "metrics.json")
    history = []
    if fetch(f"{base}/metrics.json", hist_path):
        try:
            history = json.load(open(hist_path)).get("runs", [])
        except (OSError, ValueError, AttributeError):
            history = []
    summary.append("## Memory (PSS, headless, software rendering)\n")
    if not mem:
        summary.append("mem-probe.sh gave no numbers.\n")
    else:
        last = history[-1] if history else None
        summary.append("| | this run | last published | |\n|---|---:|---:|---|")
        for k, label in (("idle", "idle"), ("panels", "after every panel")):
            now, before = mem.get(k), (last or {}).get(k)
            delta = ""
            if now is not None and before:
                pct = 100.0 * (now - before) / before
                delta = f"{pct:+.0f} %"
                if pct >= MEM_FLAG:
                    notes.append(f"memory {label}: {before} → {now} MB ({pct:+.0f} %)")
                    delta = f"**{delta}**"
            summary.append(f"| {label} | {f'{now} MB' if now is not None else '—'} | {f'{before} MB' if before else '—'} | {delta} |")
        summary.append("")
        if o.get("metrics"):
            run = dict(mem, version=o.get("version", ""), commit=o.get("commit", "")[:7],
                       date=datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d"))
            with open(o["metrics"], "w") as f:
                json.dump({"runs": (history + [run])[-60:]}, f, indent=1)

    for n in notes:
        print(f"::warning title=Changed since the last version::{n}")
    text = "\n".join(summary) + "\n"
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
            f.write(text)
    print(text)


if __name__ == "__main__":
    main()
