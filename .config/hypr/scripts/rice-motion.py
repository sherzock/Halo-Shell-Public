#!/usr/bin/env python3
"""rice motion — automatic check of the panels' animations (2026-11-16).

Records every frame the compositor draws while it opens and closes every panel of the rice shell and walks
through the hub's tabs, then measures how much each frame differs from the previous one. A smooth
animation changes a little every frame; what it flags:

  jump   one frame changes far more than the frames around it (a stretched buffer, a size snap, a
         panel that jumps to its end position) — the stretch glitch of 2026-11-16 was one of these
  stall  a frozen frame in the middle of an animation (a dropped frame: the animation hitched)
  pop    something appears or disappears in one or two frames with no animation at all
  late   a big change after the panel had already settled (content popping in)

  rice motion                  run every scenario (about 40 s; don't touch the mouse or keyboard)
  rice motion power hub        only these scenarios
  rice motion --list           the scenarios
  rice motion --keep           also keep the video

Results go to ~/.local/state/rice/motion/<time>/: report.txt and, for each finding, a strip with the
frames before, at and after it. Exit code 1 if anything was flagged (so it can run in a check).
Limit: it sees changes over the whole screen, so something tiny (a 10 px icon popping) is below its
threshold, and a frame drawn wrong in the middle of a crossfade (still moving overall) isn't caught —
look at the strips. It runs on an empty workspace (97) with the desktop widget hidden and goes back after; the
overview and the window switcher show live thumbnails, so a playing video still shows up in those two.
"""
import json
import os
import signal
import subprocess
import sys
import time

import numpy as np

STATE = os.path.join(os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")), "rice", "motion")
W = 640                 # analysis width of the whole screen (frames are scaled down, then cropped)
MOVING = 0.25           # mean |Δ| per pixel (0-255) inside the panel's area above which a frame "moves"
JUMP_MIN = 1.5          # a jump must be at least this big…
JUMP_RATIO = 3.0        # …and this many times the median change of the frames around it
STALL_MS = 34           # no new frame for this long mid-animation = a visible hitch (2 frames at 60 Hz)
LATE_GAP = 0.15         # s of stillness that ends the animation; a change after it is "late"
POP_MS = 25             # a whole change shorter than this = a pop (no animation)
SETTLE = 1.0            # seconds after each step (the longest panel animation is 560 ms)
NS = {"music": ["music-menu"], "power": ["power-menu"], "keys": ["keys-menu"], "setups": ["setups-menu"],
      "overview": ["overview"], "themes": ["theme-center"], "hub": ["hub"], "switcher": ["window-switcher"]}


def ipc(*args):
    subprocess.run(["timeout", "2", "quickshell", "ipc", "-c", "rice", "call", *args],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def windows_b64():
    out = subprocess.run(["sh", "-c", "hyprctl clients -j | jq -c 'map(select(.mapped and .workspace.id != -1))"
                          " | sort_by(.focusHistoryID) | map({addr: .address, class: .class})' | base64 -w0"],
                         capture_output=True, text=True).stdout.strip()
    return out or "-"


def toggle(part, side="center"):
    return lambda: ipc(part, "toggle", side)


# name → list of (label, action). Each action is followed by SETTLE seconds.
def scenarios():
    s = {}
    for part, side in [("music", "left"), ("power", "left"), ("keys", "center"), ("setups", "left"),
                       ("overview", "center"), ("themes", "center")]:
        s[part] = [(part + " open", toggle(part, side)), (part + " close", toggle(part, side))]
    s["hub"] = [("hub open", lambda: ipc("hub", "goto", "today"))]
    for tab in ["wifi", "bt", "sound", "battery", "privacy", "system", "settings", "today"]:
        s["hub"].append(("hub → " + tab, (lambda t: lambda: ipc("hub", "goto", t))(tab)))
    s["hub"].append(("hub close", lambda: ipc("panel", "close")))
    s["switcher"] = [("switcher open", lambda: ipc("switcher", "key", "next", windows_b64())),
                     ("switcher step", lambda: ipc("switcher", "key", "next", "-")),
                     ("switcher close", lambda: ipc("switcher", "closeQuiet"))]
    return s


def record(path):
    # content mode: one frame per compositor frame (up to 240), with its real timestamp. A constant 60
    # fps recording aliases the compositor's uneven 7-12 ms frames into fake stalls.
    return subprocess.Popen(["gpu-screen-recorder", "-w", "screen", "-f", "240", "-fm", "content",
                             "-k", "h264", "-q", "high", "-o", path],
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def frames(path):
    """(pts list, screen size, generator of small grayscale frames)."""
    pr = subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                         "frame=pts_time", "-of", "csv=p=0", path], capture_output=True, text=True).stdout
    pts = [float(x.strip().strip(",")) for x in pr.splitlines() if x.strip().strip(",")]
    st = json.loads(subprocess.run(["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
                                    "stream=width,height", "-of", "json", path],
                                   capture_output=True, text=True).stdout)["streams"][0]
    h = int(round(st["height"] * W / st["width"] / 2) * 2)

    def gen():
        p = subprocess.Popen(["ffmpeg", "-v", "error", "-i", path, "-fps_mode", "passthrough", "-vf",
                              f"scale={W}:{h},format=gray", "-f", "rawvideo", "-"], stdout=subprocess.PIPE)
        n = W * h
        while True:
            b = p.stdout.read(n)
            if len(b) < n:
                break
            yield np.frombuffer(b, np.uint8).reshape(h, W).astype(np.int16)
        p.wait()
    return pts, (st["width"], st["height"]), h, gen()


def layer_rects(namespaces):
    """Logical rects of these layers now (hyprctl), or []."""
    try:
        js = json.loads(subprocess.run(["hyprctl", "layers", "-j"], capture_output=True, text=True).stdout)
    except Exception:
        return []
    out = []

    def walk(o):
        if isinstance(o, dict):
            if o.get("namespace") in namespaces and "w" in o:
                out.append((o["x"], o["y"], o["w"], o["h"]))
            for v in o.values():
                walk(v)
        elif isinstance(o, list):
            for v in o:
                walk(v)
    walk(js)
    return out


def strip(path, i, out):
    """Frames i-1, i, i+1 side by side."""
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-vf",
                    f"select='between(n\\,{max(0, i - 1)}\\,{i + 1})',scale=640:-2,tile=3x1",
                    "-frames:v", "1", "-fps_mode", "passthrough", out])


def align(t, D, events, thr):
    """Recorder time = our time + shift. The recorder's first frame comes some time after it is started,
    so try shifts and keep the one where the most steps go from quiet to moving right at their start."""
    best, ties = -1, [0.0]
    for s in np.arange(-3.0, 0.6, 0.01):
        score = 0
        for te, _, n in events:
            a = te + s
            before = D[n][(t > a - 0.12) & (t < a)]
            after = D[n][(t >= a) & (t < a + 0.12)]
            score += (len(after) and after.max() > thr) + (len(before) and before.max() <= thr)
        if score > best:
            best, ties = score, [float(s)]
        elif score == best:
            ties.append(float(s))
    return ties[len(ties) // 2]          # the middle of the best plateau, not its early edge


def analyse(t, D, events):
    """t[i]: time of frame i; D[scenario][i]: its change inside that scenario's panel area;
    events: [(time, label, scenario)] in our clock.

    The compositor draws at up to 240 Hz but a panel's new content comes every other frame or so, with
    encoder noise in between; so the change is summed into 1/60 s buckets (what a 60 Hz eye sees) and
    the checks run on those."""
    findings, rows = [], []
    allv = np.concatenate(list(D.values()))
    noise = float(np.percentile(allv[allv > 0], 60)) if (allv > 0).any() else 0.0
    thr = max(0.04, 3 * noise)
    shift = align(t, D, events, max(thr, MOVING))
    B = 1 / 60
    bthr = 4 * thr                        # a bucket "moves" above this (a few frames of noise stay under)

    def buckets(k):
        te, _, n = events[k]
        a = te + shift - 0.02
        b = events[k + 1][0] + shift - 0.02 if k + 1 < len(events) else t[-1]
        edges = np.arange(a, b + B, B)
        v, _ = np.histogram(t, bins=edges, weights=D[n])
        return edges, v

    # live content: a panel that shows live numbers (System's processes, Sound's meters) changes on its
    # own once settled, and a refresh that lands in an animation looked like a jump (2026-11-16). Per
    # scenario, the change of buckets well after each step settled; the 2nd biggest, so a one-off late
    # pop doesn't hide itself. Jumps and late pops count only above it.
    tails = {}
    for k, (_, _, n) in enumerate(events):
        edges, v = buckets(k)
        mv = np.nonzero(v > bthr)[0]
        if len(mv):
            split = np.nonzero(np.diff(mv) * B > LATE_GAP)[0]
            end = mv[split[0]] if len(split) else mv[-1]
            tails.setdefault(n, []).extend(v[end + int(0.3 / B):].tolist())
    live = {n: (sorted(x)[-2] if len(x) > 1 else 0.0) for n, x in tails.items()}

    for k, (te, label, n) in enumerate(events):
        d = D[n]
        L = live.get(n, 0.0)
        edges, v = buckets(k)
        mv = np.nonzero(v > bthr)[0]
        if len(mv) == 0:
            rows.append((label, 0, 0, 0.0, "no motion"))
            continue
        notes = []
        # the animation is the first burst; a change after a quiet gap is something else ("late"):
        # content that pops in after the panel settled (the System tab's cards did, 2026-11-16)
        split = np.nonzero(np.diff(mv) * B > LATE_GAP)[0]
        if len(split):
            late = mv[split[0] + 1:]
            mv = mv[:split[0] + 1]
            if v[late].max() - L > 2 * JUMP_MIN:
                j = int(late[np.argmax(v[late])])
                notes.append(f"late {(j - mv[0]) * B * 1000:.0f}ms")
                findings.append((label, "late", frame_at(t, edges[j])))
        lo, hi = mv[0], mv[-1]
        run = v[lo:hi + 1]
        dur = (hi - lo + 1) * B * 1000
        if hi - lo + 1 <= 2 and run.max() > 2 * JUMP_MIN:
            notes.append("pop")
            findings.append((label, "pop", frame_at(t, edges[lo])))
        else:
            # stall: buckets with no change between two buckets that move fast
            j = lo
            while j <= hi:
                if v[j] <= bthr / 4:
                    e = j
                    while e <= hi and v[e] <= bthr / 4:
                        e += 1
                    gap = (e - j) * B * 1000
                    if gap > STALL_MS - 1 and j > lo and e <= hi and min(v[j - 1], v[e]) > 3 * bthr:
                        notes.append(f"stall {gap:.0f}ms@{(j - lo) * B * 1000:.0f}ms")
                        findings.append((label, "stall", frame_at(t, edges[j])))
                    j = e
                else:
                    j += 1
            # jump: a bucket far above its neighbours (both sides, so the fast start of an ease-out isn't one)
            for j in range(lo + 1, hi):
                nb = np.concatenate([v[max(lo, j - 3):j], v[j + 1:min(hi + 1, j + 4)]])
                x = v[j] - L              # minus what a live refresh alone could add
                if x > 2 * JUMP_MIN and x > JUMP_RATIO * np.median(nb) and x > 2 * max(v[j - 1], v[j + 1]):
                    notes.append(f"jump@{(j - lo) * B * 1000:.0f}ms")
                    findings.append((label, "jump", frame_at(t, edges[j])))
        gaps = np.diff(t[(t >= edges[lo]) & (t < edges[hi + 1]) & (d > thr)]) * 1000
        rows.append((label, int(dur), int(gaps.max()) if len(gaps) else 0, float(run.max()), " ".join(notes) or "ok"))
    return rows, findings, shift, thr, live


def active_ws():
    out = subprocess.run(["hyprctl", "activeworkspace", "-j"], capture_output=True, text=True).stdout
    return json.loads(out or "{}").get("id")


def ws_windows(ws):
    out = subprocess.run(["hyprctl", "clients", "-j"], capture_output=True, text=True).stdout
    return [c for c in json.loads(out or "[]") if c.get("workspace", {}).get("id") == ws]


def frame_at(t, x):
    return int(min(len(t) - 1, np.searchsorted(t, x)))


def main():
    args = [a for a in sys.argv[1:]]
    keep = "--keep" in args
    args = [a for a in args if a != "--keep"]
    sc = scenarios()
    if "--list" in args:
        print("\n".join(sc))
        return 0
    if "-h" in args or "--help" in args:
        print(__doc__.strip())
        return 0
    chosen = args or list(sc)
    bad = [c for c in chosen if c not in sc]
    if bad:
        print("unknown scenario: " + ", ".join(bad) + " (rice motion --list)", file=sys.stderr)
        return 2
    if subprocess.run(["systemctl", "--user", "is-active", "-q", "rice.service"]).returncode:
        print("rice.service is not running", file=sys.stderr)
        return 2

    out = os.path.join(STATE, time.strftime("%Y%m%d-%H%M%S"))
    os.makedirs(out, exist_ok=True)
    video = os.path.join(out, "motion.mp4")
    subprocess.run([os.path.expanduser("~/.config/waybar/scripts/close-menus.sh")], stderr=subprocess.DEVNULL)
    # a still background (like rice-sheet.sh): an empty workspace and no desktop widget — a video or
    # cava behind a panel shows through its blur and reads as motion
    ws0 = json.loads(subprocess.run(["hyprctl", "activeworkspace", "-j"], capture_output=True,
                                    text=True).stdout or "{}").get("id", 1)
    subprocess.run(["hyprctl", "dispatch", "hl.dsp.focus({workspace=97})"], stdout=subprocess.DEVNULL)
    ipc("desktop", "setHidden", "true")
    # the pointer out of the way: a hover under it would change on its own when a panel opens
    cur = subprocess.run(["hyprctl", "cursorpos"], capture_output=True, text=True).stdout.strip()
    mon = json.loads(subprocess.run(["hyprctl", "monitors", "-j"], capture_output=True, text=True).stdout)[0]
    mw, mh = int(mon["width"] / mon["scale"]), int(mon["height"] / mon["scale"])
    subprocess.run(["hyprctl", "dispatch", f"hl.dsp.cursor.move({{x={mw - 2}, y={mh - 2}}})"],
                   stdout=subprocess.DEVNULL)
    time.sleep(0.8)
    print(f"recording {len(chosen)} scenarios — hands off the mouse and keyboard…", flush=True)
    rec = record(video)
    t0 = time.monotonic()                # recorder time 0 is later than this; align() finds the offset
    for _ in range(100):                 # wait until it is really writing frames (≈1-1.5 s)
        if os.path.exists(video) and os.path.getsize(video) > 0:
            break
        time.sleep(0.05)
    time.sleep(0.6)
    disturbed = []
    events, areas = [], {}       # areas: scenario → union of its panel's layer rects (logical px)
    try:
        for name in chosen:
            for label, act in sc[name]:
                # someone switched workspace (or a window opened on 97): what is behind the blur now moves
                if active_ws() != 97 or ws_windows(97):
                    disturbed.append(label)
                events.append((time.monotonic() - t0, label, name))
                act()
                time.sleep(0.5)
                for r in layer_rects(NS[name]):
                    old = areas.get(name)
                    areas[name] = r if not old else (min(old[0], r[0]), min(old[1], r[1]),
                                                     max(old[0] + old[2], r[0] + r[2]) - min(old[0], r[0]),
                                                     max(old[1] + old[3], r[1] + r[3]) - min(old[1], r[1]))
                time.sleep(SETTLE - 0.5)
            time.sleep(0.3)
    finally:
        rec.send_signal(signal.SIGINT)
        rec.wait(timeout=15)
        subprocess.run([os.path.expanduser("~/.config/waybar/scripts/close-menus.sh")], stderr=subprocess.DEVNULL)
        ipc("desktop", "setHidden", "false")
        if "," in cur:
            cx, cy = (int(float(v)) for v in cur.split(","))
            subprocess.run(["hyprctl", "dispatch", f"hl.dsp.cursor.move({{x={cx}, y={cy}}})"],
                           stdout=subprocess.DEVNULL)
        subprocess.run(["hyprctl", "dispatch", f"hl.dsp.focus({{workspace={ws0}}})"], stdout=subprocess.DEVNULL)

    print("analysing…", flush=True)
    pts, (vw, vh), h, gen = frames(video)
    scale = float(subprocess.run(["sh", "-c", "hyprctl monitors -j | jq '.[0].scale'"],
                                 capture_output=True, text=True).stdout.strip() or 1)
    k = W / vw * scale                       # logical px → analysis px

    def crop_of(name):
        x, y, w, hh = areas.get(name, (0, 0, vw / scale, vh / scale))
        return (max(0, int(y * k)), min(h, int((y + hh) * k)), max(0, int(x * k)), min(W, int((x + w) * k)))
    # the change of every frame inside every scenario's area (a handful of crops): which scenario a frame
    # belongs to is only known after align(), since the recorder starts some unknown time late
    names = list(dict.fromkeys(e[2] for e in events))
    crops = {n: crop_of(n) for n in names}
    prev, ds = None, {n: [] for n in names}
    for i, f in enumerate(gen):
        ti = pts[i] if i < len(pts) else pts[-1]
        for n, (y0, y1, x0, x1) in crops.items():
            ds[n].append(0.0 if prev is None else float(np.abs(f[y0:y1, x0:x1] - prev[y0:y1, x0:x1]).mean()))
        prev = f
    nf = len(ds[names[0]])
    if nf < 60:
        print("the recording is empty (gpu-screen-recorder failed?)", file=sys.stderr)
        return 2
    t = np.array(pts[:nf])
    D = {n: np.array(v) for n, v in ds.items()}
    rows, findings, shift, thr, live = analyse(t, D, events)
    d = np.zeros(nf)                      # for the saved series: each frame measured in its owner's area
    for k, (te, _, n) in enumerate(events):
        m = t >= te + shift - 0.02
        d[m] = D[n][m]

    lines = [f"{'step':<20}{'anim ms':>8}{'worst gap':>10}{'peak Δ':>8}  result", "-" * 66]
    for label, dur, gap, peak, note in rows:
        lines.append(f"{label:<20}{dur:>8}{gap:>8}ms{peak:>8.2f}  {note}")
    lines.append("")
    lines.append(f"(recorder offset {shift * 1000:+.0f} ms, motion threshold {thr:.2f})")
    busy = {n: x for n, x in live.items() if x > JUMP_MIN}
    if busy:
        lines.append("(live content allowed for: " + ", ".join(f"{n} {x:.2f}" for n, x in sorted(busy.items())) + ")")
    if disturbed:
        lines.append(f"WARNING: the workspace changed during the run (from '{disturbed[0]}'), so what was behind "
                     "the panels moved: findings from there on may be false. Run it again hands-off.")
    lines.append(f"{len(findings)} finding(s)" if findings else "all smooth")
    for k, (label, kind, i) in enumerate(findings[:20]):
        png = os.path.join(out, f"{k + 1:02d}-{kind}-{label.replace(' ', '_').replace('→', 'to')}.png")
        strip(video, i, png)
        lines.append(f"  {kind:<6}{label:<22}frame {i}  {png}")
    report = "\n".join(lines)
    open(os.path.join(out, "report.txt"), "w").write(report + "\n")
    np.save(os.path.join(out, "diff.npy"), np.array([t, d]))
    json.dump([[e[0], e[1]] for e in events], open(os.path.join(out, "events.json"), "w"))
    if not keep:
        os.remove(video)
    print(report)
    print(f"\n{out}")
    return 3 if disturbed else 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
