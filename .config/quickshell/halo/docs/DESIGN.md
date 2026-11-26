# HALO — design system

Reference: `reference/video-frames-*.jpg` (the video) and `mockups/img/*.jpg` (the approved
mockups, drawn at 1440×900 — scale proportionally to the real monitor).

## Mood

Night sky over a horizon of light. Deep black and paper white, **one** periwinkle accent, glowing
orbs with a white core, eclipse rings, thin rings rising like bubbles, film grain, blueprint lines
that overshoot their boxes, tiny technical labels next to very big black grotesque words.

## Colour

### Dark (default)

| token        | value                     | use |
|--------------|---------------------------|-----|
| `ink`        | `#040406` (lock: `#000`)  | background |
| `night`      | `#0b0a16`                 | text on light fills, deep panel tone |
| `deep`       | `#141230` → `#262250`     | wallpaper lens gradient |
| `haze`       | `#2e2a63`                 | low end of gradients |
| `peri`       | `#6b6ef5`                 | accent |
| `peri2`      | `#8f8cff`                 | glows, sparklines |
| `lilac`      | `#c9c4ff`                 | focus rings, active marks |
| `glow`       | `#f4f2ff`                 | primary text, borders, inverted fills |
| `soft`       | `#d6d3f0` / `#c9c6e6`     | secondary text |
| `muted`      | `#a9a6c8`                 | labels, meta (keep ≥ 4.5:1 on ink) |
| `alarm`      | `#ff5f57` / soft `#ffb4ae`| ONLY: mic/cam in use, REC, PANIC, critical notifications |
| `warm`       | `#ffcf9e`                 | lofi mode only |

Panel: border `rgba(240,238,255,.36–.45)`, fill `rgba(8,7,16,.78–.86)` + blur (Hyprland layer
rule), radius **0**. Hairlines: `rgba(240,238,255,.14–.22)`.

### Light (paper)

| token   | value      |
|---------|------------|
| `paper` | `#e9e9ee`  |
| `ink`   | `#141418`  |
| `muted` | `#3c3c46`  |
| `blue`  | `#5b5ef0`  |
| `lilac` | `#a9a6ff`  |

Light uses the same layout; grain multiplies instead of screens; orbs stay blue/white
(mockup 06 is the light reference).

## Type

- **Inter Tight** — display 800, letter-spacing −0.05…−0.075 em, line-height 0.78–0.9
  (clocks, LAUNCH, PRIVACY, GOOD NIGHT, RESTORE). UI 600–700.
- **JetBrains Mono** 10–12 px — labels and meta. Labels uppercase, tracking .06–.14 em:
  `[01] TIME`, `A.NET B.VOL C.BAT D.MIC`, `SUPER + O · PRIVACY MENU`.
- **Instrument Serif** (often italic) — dates, track titles, lyrics, notification bodies,
  "empty" states ("a free day.").
- Brackets and enumerations are part of the voice: `[go]`, `[01]`, `A.` `B.` `C.` `D.`, `[ 0:48 ]`.

## Motifs (build these once in `common/`)

- **Orb** — radial gradient white → `#d9d5ff` → `#7b7ef7` with an outer glow. Active workspace,
  selected items, play button, sliders' thumbs, cover art stand-in, weather.
- **Eclipse** — black disc + 1.5–2 px `glow` ring + two soft glows (lilac / peri), breathing 4 s.
  Launcher preview, welcome clock, lock, PANIC (red variant).
- **Ring bubbles / crescent** — 1.3–1.5 px strokes, rising (7 s) or drifting (4–7 s).
- **Horizon** — the wallpaper: lens gradient, bright core on a curved horizon line, dome below,
  rippling ellipses (6 s), a falling particle beam from the top. Top 40 % darkened so the bar reads.
- **Grain** — fractal noise, 12–22 % (screen on dark, multiply on light), jittered in 4 steps / 0.5 s.
  In QML: a pre-baked noise texture tiled and moved by a Timer, not a per-frame shader.
- **Overshoot lines** — panels get 1 px lines that run 12–16 px past their top-left corner
  (blueprint feel, video frame "voice / audio").
- **Staff** — 5 lines, 24 px apart: the EQ draws its bands as notes on it.
- **Box with a square** — `□ love?`: 1 px box, a 14 px square before the text (lock, lyrics).

## Layout

- Reference canvas 1440×900. Content margin **64 px**, corner labels / huge words **40 px**,
  music composition **80 px**.
- Bar: 44 px high, padding 22, gradient `rgba(4,4,6,.9) → .4` + blur, 1 px bottom hairline.
  Left `[go]` + workspace orbs (active orb 18 px, occupied ring 14 px, empty ring 10 px) +
  `NN / app`. Centre: the island. Right: `A.NET B.VOL C.BAT D.MIC` + mode chips + `N.x`.
- Island: black pill, 30 px, 1 px border, glow; width animates per mode (clock, music, lofi,
  volume, charge, rec, timer).
- Notifications: top-right, 22 px from the edge, 360 px wide, stacked 10 px apart.

## Motion

| what                         | curve / time |
|------------------------------|--------------|
| entrances                    | `cubic-bezier(.2,.8,.2,1)`, .4–.8 s, from +8–14 px and blur 6–10 px, stagger 30–50 ms |
| selection that glides        | `cubic-bezier(.3,1.3,.4,1)`, .28–.35 s (launcher rows, hub tab underline, overview) |
| island width                 | `cubic-bezier(.3,1.4,.4,1)`, .55 s |
| ambient                      | breathe 4–6 s, ripple 6 s, rise 7 s, particle beam 2.6–5 s |
| countdowns / drains          | linear |
| unlock                       | eclipse scales ×14 over .9 s, then a white → peri gradient with "welcome back." fades |
| going dark (ghost / panic)   | a halo ring sweeps out from the centre (.7 s) while the screen dips to 25 % brightness |

## Screens (see `mockups/img/`)

1. **Boot → welcome** — a point of light blooms, an eclipse covers it (clock inside), then the
   "LOVE &CRY / CONFUSE" composition: greeting in the top corners, apps A–D around the eclipse,
   stats stacks, agenda as fine print, `RESTORE` (last session) as the big bottom word.
2. **Desktop** (empty workspace) — clock, synced lyrics, notifications with reply, sticky notes,
   commit grid, shelf on the left edge, lofi = warm light + slow light dust.
3. **Launcher** — `LAUNCH` headline, eclipse preview of the selection (or the calc result),
   huge query, prefix chips `= > ? / ~ @ : ! #`, gliding selection. Konami → 1-bit screen.
4. **Hub** — tabs (Today · Control · System …) with a gliding underline under the clock pill.
5. **Privacy** — right now (mic / cam / screen), DNS shield, ghost mode steps, clipboard guard,
   PANIC (the only red thing on screen).
6. **Music** (light) — vertical "audio", orb cover that beats, waveform, progress with orb thumb,
   EQ notes on a staff, lyrics in the `□` box.
7. **Capture** — frozen screen, selection with corner brackets + size, WHAT / THEN bar, popup with
   OCR / pin / save.
8. **Overview + setups** — workspace cards with live thumbnails, drag to move; setup cards.
9. **Lock** — HUD corners, clock, eclipse, `□ love?` box, next / playing / held notifications.

10. **Alt+Tab** — the selected window's name huge in Instrument Serif over a strip of live
    thumbnails (A.–F.), a glowing frame + orb glide between cards; release ALT jumps.
11. **Keys** (SUPER+H) — `KEYS` headline, a big filter field, categories A.–H. in three columns,
    key caps as 1 px boxes; typing filters across description, category and keys.
12. **Theme centre** (SUPER+SHIFT+T) — `THEME` headline; dark / light and "HALO periwinkle /
    from the wallpaper" as sliding segmented controls; a live mini-desktop preview + six swatch
    orbs; wallpaper grid with search, favourites, palette strips and a gliding frame; APPLY lights
    up every themed app.
13. **Repo viewer** (SUPER+K) — `main` huge with ↑↓, a plain-sentence "what to do now", branches
    left, the commit graph with orb nodes (HEAD chain thick and white), changes / commit or the
    merge simulation right; anything hard to undo asks in a white bar at the bottom.
14. **Rescue** — no bar (the shell is down): `[!] SHELL … DOWN.` in the corners, a broken eclipse
    (dashed ring, the red glow is allowed here) with the crash count, the last journal line in a
    `□` box, three big actions: Retry, Safe mode, Log.
15. **Settings** (SUPER+I) — nav with numbered sections and a gliding highlight, section name huge,
    groups in two columns with overshoot lines; toggles with an orb knob, sliders with orb thumbs,
    chip segments; the idle chain is drawn as a timeline. Every change applies at once (toast says
    what was written); "Reset everything" confirms in the white bottom bar.

Not mocked yet (design them in this language before building): power menu, OSD, screensaver,
Wi-Fi / Bluetooth / audio / battery tabs, the pinned-screenshot window.
