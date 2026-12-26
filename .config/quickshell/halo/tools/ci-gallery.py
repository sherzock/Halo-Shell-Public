#!/usr/bin/env python3
"""ci-gallery.py SHOTS OUT [--version V] [--commit SHA] [--metrics FILE] — the public gallery page (2026-12-03).

tools/ci-boot.sh opens every panel on a headless display and keeps a screenshot of each (SHOTS/dark, and
SHOTS/light when the CI runs it again with HALO_LIGHT=1). This turns them into a static site in OUT (index.html,
the fonts, JPEG images and thumbnails) that the CI publishes to GitHub Pages on every push to main: "how every
panel looks", always the current code, never a hand-made screenshot that drifted.
--metrics (2026-12-16): tools/ci-compare.py's memory history; published as OUT/metrics.json (the next run compares
with it) and this run's idle memory goes in the page's header.
Needs ImageMagick (magick). Look: HALO's own tokens (common/Theme.qml) and fonts (common/fonts).
"""
import html, os, shutil, subprocess, sys, datetime

# name → (group, title, what it is, crop "WxH+X+Y" on 1920×1080 for the thumbnail or None)
ITEMS = [
    ("desktop", "Desktop", "Desktop", "clock, now playing, commits (plugins), notes — on an empty workspace", None),
    ("launcher", "Launcher", "Launcher", "apps, files, calc, run, web — one field, prefixes", None),
    ("launcher-clip", "Launcher", "Clipboard", "history with search, images and pins", None),
    ("hub-today", "Hub", "Today", "agenda, weather, timer, quick toggles", "1280x720+320+0"),
    ("hub-control", "Hub", "Control", "modes, battery and power profile", "1280x720+320+0"),
    ("hub-system", "Hub", "System", "CPU, memory, disks, processes", "1280x720+320+0"),
    ("hub-wifi", "Hub", "Wi-Fi", "networks, keyboard first", "1280x720+320+0"),
    ("hub-bt", "Hub", "Bluetooth", "devices and pairing", "1280x720+320+0"),
    ("hub-sound", "Hub", "Sound", "outputs, inputs and apps", "1280x720+320+0"),
    ("notify", "Notifications", "A notification", "popups with actions and inline reply", "960x300+960+0"),
    ("notif-centre", "Notifications", "Centre", "grouped by app, search, do not disturb", "960x540+960+0"),
    ("island-volume", "Island", "Volume", "the island turns into the level", "560x90+680+0@center"),
    ("island-charge", "Island", "Charging", "", "560x90+680+0@center"),
    ("island-mode", "Island", "A mode", "focus, game, awake…", "560x90+680+0@center"),
    ("island-rec", "Island", "Recording", "", "560x90+680+0@center"),
    ("island-timer", "Island", "Timer", "", "560x90+680+0@center"),
    ("music", "Screens", "Music", "player, waveform, 10-band EQ, lyrics — the visualizer plugin", None),
    ("privacy", "Screens", "Privacy", "DNS shield, ghost mode, clip guard, panic", None),
    ("power", "Screens", "Power", "lock, suspend, log out, reboot, shut down", None),
    ("overview", "Screens", "Overview", "every workspace, drag windows between them", None),
    ("setups", "Screens", "Setups", "a set of apps across workspaces, one key", None),
    ("keys", "Screens", "Keys", "every shortcut, live from Hyprland", None),
    ("themes", "Screens", "Themes", "wallpaper, accent, light and dark", None),
    ("welcome", "Screens", "Welcome", "the first screen of the day", None),
    ("shelf", "Screens", "Shelf", "drag files to the left edge, they stay", "480x1080+0+0"),
] + [(f"settings-{i}", "Settings", t, d, None) for i, (t, d) in enumerate([
    ("Display", "light, colour, screens"), ("Screens", "a second screen, when there is one"),
    ("Windows", "how tiles look and move"),
    ("Input", "keyboard, pointer, touchpad"), ("Power", "idle, battery, lid"), ("Games", "game mode and each game"),
    ("Notifications", "what reaches you, and when"), ("Bar & desktop", "what is always there"),
    ("Apps", "defaults, capture, clipboard"), ("Region", "dates, calendars, weather"),
    ("System", "this computer and the shell"), ("Keys", "every shortcut, your way")], 1)]

CSS = """
@font-face{font-family:"Inter Tight";src:url(fonts/InterTight.ttf) format("truetype");font-weight:100 900}
@font-face{font-family:"JetBrains Mono";src:url(fonts/JetBrainsMono.ttf) format("truetype");font-weight:100 800}
@font-face{font-family:"Instrument Serif";src:url(fonts/InstrumentSerif-Italic.ttf) format("truetype");font-style:italic}
:root{--ink:#040406;--panel:#0b0a16;--glow:#f4f2ff;--soft:#d6d3f0;--muted:#a9a6c8;--peri:#6b6ef5;--lilac:#c9c4ff;
 --hair:rgba(244,242,255,.18)}
:root[data-mode=light]{--ink:#e9e9ee;--panel:#ffffff;--glow:#141418;--soft:#2a2a33;--muted:#3c3c46;--peri:#5b5ef0;
 --lilac:#a9a6ff;--hair:rgba(20,20,24,.24)}
*{box-sizing:border-box}
body{margin:0;background:var(--ink);color:var(--glow);font:15px/1.5 "Inter Tight",system-ui,sans-serif}
a{color:var(--lilac)}
header{padding:72px 16px 28px;max-width:1240px;margin:0 auto;border-bottom:1px solid var(--hair)}
.kick{font:500 11px "JetBrains Mono",monospace;letter-spacing:.22em;color:var(--muted);text-transform:uppercase}
h1{font-weight:800;font-size:clamp(56px,11vw,128px);line-height:.86;letter-spacing:-.045em;margin:14px 0 10px}
.sub{font:italic 26px "Instrument Serif",serif;color:var(--soft)}
.bar{display:flex;flex-wrap:wrap;gap:10px;align-items:center;justify-content:space-between;margin-top:26px}
.meta{font:11px "JetBrains Mono",monospace;color:var(--muted)}
.seg{display:inline-flex;border:1px solid var(--hair)}
.seg button{font:11px "JetBrains Mono",monospace;padding:7px 14px;border:0;background:transparent;color:var(--glow);cursor:pointer}
.seg button[aria-pressed=true]{background:var(--glow);color:var(--ink)}
.seg button:focus-visible{outline:2px solid var(--lilac);outline-offset:2px}
main{max-width:1240px;margin:0 auto;padding:0 16px 80px}
h2{font:500 11px "JetBrains Mono",monospace;letter-spacing:.22em;text-transform:uppercase;color:var(--muted);
 margin:48px 0 14px;padding-top:12px;border-top:1px solid var(--hair)}
.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(280px,1fr));gap:18px}
figure{margin:0;background:var(--panel);border:1px solid var(--hair)}
figure a{display:block;line-height:0}
figure img{width:100%;height:auto;aspect-ratio:16/9;object-fit:cover;object-position:top}
figcaption{padding:10px 12px 12px;display:flex;gap:10px;align-items:baseline;flex-wrap:wrap}
figcaption b{font-weight:800;font-size:17px;letter-spacing:-.02em}
figcaption span{font:11px "JetBrains Mono",monospace;color:var(--muted)}
footer{max-width:1240px;margin:0 auto;padding:24px 16px 60px;border-top:1px solid var(--hair);font:11px "JetBrains Mono",monospace;color:var(--muted)}
[data-show=light] .dark,[data-show=dark] .light{display:none}
"""

JS = """
const root=document.documentElement,btns=[...document.querySelectorAll('.seg button')];
function show(m){root.dataset.show=m;root.dataset.mode=m;btns.forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.m===m)));
 try{localStorage.setItem('halo-gallery-mode',m)}catch(e){}}
btns.forEach(b=>b.onclick=()=>show(b.dataset.m));
let m='dark';try{m=localStorage.getItem('halo-gallery-mode')||m}catch(e){}
if(!btns.some(b=>b.dataset.m===m))m=btns[0]?btns[0].dataset.m:'dark';show(m);
"""


def magick(*args):
    subprocess.run(["magick", *args], check=True)


def main():
    args = sys.argv[1:]
    if len(args) < 2:
        print(__doc__); sys.exit(2)
    shots, out = args[0], args[1]
    opt = {k: v for k, v in zip(args[2::2], args[3::2])}
    here = os.path.dirname(os.path.abspath(__file__))
    fonts = os.path.join(here, "..", "common", "fonts")
    os.makedirs(os.path.join(out, "fonts"), exist_ok=True)
    os.makedirs(os.path.join(out, "img"), exist_ok=True)
    for src, dst in [("InterTight[wght].ttf", "InterTight.ttf"), ("JetBrainsMono[wght].ttf", "JetBrainsMono.ttf"),
                     ("InstrumentSerif-Italic.ttf", "InstrumentSerif-Italic.ttf")]:
        shutil.copy(os.path.join(fonts, src), os.path.join(out, "fonts", dst))
    for lic in ("OFL-InterTight.txt", "OFL-JetBrainsMono.txt", "OFL-InstrumentSerif.txt"):
        shutil.copy(os.path.join(fonts, lic), os.path.join(out, "fonts", lic))
    modes = [m for m in ("dark", "light") if os.path.isdir(os.path.join(shots, m))]
    if not modes:   # a flat folder (one run): dark
        modes, flat = ["dark"], True
    else:
        flat = False
    have = {}   # (mode, name) → True
    for mode in modes:
        d = shots if flat else os.path.join(shots, mode)
        for name, *_ in ITEMS:
            p = os.path.join(d, name + ".png")
            if not os.path.exists(p):
                continue
            crop = next(c for n, _, _, _, c in ITEMS if n == name)
            magick(p, "-strip", "-quality", "86", os.path.join(out, "img", f"{mode}-{name}.jpg"))
            # "…@center": a thin strip (the island) centred on a 16:9 card of the page's ground colour
            center = bool(crop) and crop.endswith("@center")
            crop = crop[:-7] if center else crop
            bg = "#e9e9ee" if mode == "light" else "#040406"
            t = [p, "-strip"] + (["-crop", crop, "+repage"] if crop else []) \
                + (["-background", bg, "-gravity", "center", "-extent", "560x315"] if center else []) \
                + ["-resize", "640x", "-quality", "80", os.path.join(out, "img", f"{mode}-{name}-t.jpg")]
            magick(*t)
            have[(mode, name)] = True
    groups = []
    for name, g, title, what, _ in ITEMS:
        if not any((m, name) in have for m in modes):
            continue
        if not groups or groups[-1][0] != g:
            groups.append((g, []))
        groups[-1][1].append((name, title, what))
    e = html.escape
    body = []
    for g, items in groups:
        body.append(f"<h2>{e(g)}</h2>\n<div class=grid>")
        for name, title, what in items:
            for m in modes:
                if (m, name) not in have:
                    continue
                cls = m if len(modes) > 1 else ""
                body.append(f'<figure class="{cls}"><a href="img/{m}-{name}.jpg"><img loading=lazy src="img/{m}-{name}-t.jpg" '
                            f'alt="HALO {e(title)} ({m})" width=640 height=360></a>'
                            f'<figcaption><b>{e(title)}</b><span>{e(what)}</span></figcaption></figure>')
        body.append("</div>")
    seg = "".join(f'<button data-m="{m}" aria-pressed="false">{m}</button>' for m in modes)
    ver = e(opt.get("--version", ""))
    sha = e(opt.get("--commit", "")[:7])
    when = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d")
    n = len({name for _, name in have})
    mem = ""
    mpath = opt.get("--metrics", "")
    if mpath and os.path.exists(mpath):
        shutil.copy(mpath, os.path.join(out, "metrics.json"))
        try:
            import json
            runs = json.load(open(mpath)).get("runs", [])
            if runs and runs[-1].get("idle"):
                mem = f" · {int(runs[-1]['idle'])} MB idle"
        except (OSError, ValueError, AttributeError):
            pass
    page = f"""<!doctype html>
<html lang=en data-show={modes[0]} data-mode={modes[0]}><head><meta charset=utf-8>
<meta name=viewport content="width=device-width,initial-scale=1">
<title>HALO gallery</title>
<meta name=description content="Every HALO panel, screenshotted by the CI on each change.">
<style>{CSS}</style></head><body>
<header><div class=kick>HALO · Hyprland + Quickshell</div><h1>Every<br>panel.</h1>
<div class=sub>screenshotted by the CI on every change — this is the current code, not a mockup.</div>
<div class=bar><div class=seg role=group aria-label="Light or dark">{seg}</div>
<div class=meta>{n} panels · version {ver} · commit {sha} · {when}{e(mem)}</div></div></header>
<main>
{chr(10).join(body)}
</main>
<footer>Rendered headless (sway, software rendering, 1920×1080), so blur and some glow are flatter than on a real GPU.
Fonts: Inter Tight, JetBrains Mono, Instrument Serif (SIL OFL).</footer>
<script>{JS}</script></body></html>
"""
    with open(os.path.join(out, "index.html"), "w") as f:
        f.write(page)
    print(f"gallery: {n} panels × {len(modes)} mode(s) → {out}/index.html")


if __name__ == "__main__":
    main()
