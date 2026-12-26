pragma Singleton
// HALO Theme (2026-11-24): every token of docs/DESIGN.md in one place. Parts use these names only —
// no hard-coded colours or sizes in parts.
//
// Scale: the mockups are drawn at 1440×900. s(px) scales a mockup value to the real primary monitor
// (eDP-1 2560×1600 @1.25 → 2048 logical → ×1.42). HALO_SCALE=1.2 overrides it (debugging, other screens).
//
// Light / dark: `light` flips the palette (mockup 06 is the light reference). The tokens keep their
// *role* names, so a part written against `glow`/`ink` works in both. Persisted by the theme centre.
//
// Colours (2026-11-24, theme centre, mockup 12): ~/.local/state/halo/colours = "halo" (periwinkle) or "wall"
// (the accent family comes from the wallpaper: palette.json {accent, glow}, written by the theme centre
// before it flips `colours`). Only the accent family follows the wallpaper (peri, peri2, lilac, haze); ink,
// text and muted stay HALO's so contrast never depends on a photo.
//
// Motion: the CSS cubic-beziers of DESIGN.md as QML BezierSpline lists (use with Easing.BezierSpline).
// Decorative motion never uses Qt animations (they tick at the 240 Hz refresh); it uses an Ambient
// clock at ≤ 30 fps instead (common/Ambient.qml).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: t

    // ---------- mode ----------
    // ~/.local/state/halo/theme holds "light" or "dark" (written by `halo theme …` IPC, later the theme
    // centre); watched, so every part flips live. HALO_LIGHT=1/0 overrides it (screenshots).
    readonly property string stateDir: Quickshell.env("HOME") + "/.local/state/halo"
    readonly property string envLight: Quickshell.env("HALO_LIGHT") ?? ""
    readonly property bool fileLight: envLight !== "" ? envLight === "1" : modeFile.text().trim() === "light"
    // theme crossfade (2026-12-16, the motion review: the whole desktop flipped in a frame). The mode, the colour
    // source and the wallpaper palette (the three files theme-apply.sh writes one after the other) are read into
    // file* values; once they have been quiet for 80 ms, a change waits until themefade/ThemeFade.qml has frozen
    // each screen (flipRequested → flipReady), then all three apply together under the frozen picture, which
    // fades away. First version: only light ↔ dark waited — a theme of the same mode, and the accents of any
    // theme, still changed in a frame ("no veo la transicion entre temas"). No fade part, or it can't
    // capture: it applies at once / after .35 s at the latest.
    property bool light: fileLight
    property var wallPal: fileWallPal
    property bool wallColours: fileWallColours
    property int faders: 0           // screens with a fade window
    property int _ready: 0
    property string _applied: ""
    readonly property string fileSig: JSON.stringify([fileLight, fileWallColours, fileWallPal])
    signal flipRequested()
    signal flipped()                 // the new look is in (ThemeFade starts its fade a beat after)
    onFileSigChanged: _settleT.restart()
    property Timer _settleT: Timer {
        interval: 80
        onTriggered: {
            if (t.fileSig === t._applied) return
            if (t.faders <= 0) { t._applyFlip(); return }
            t._ready = 0
            t.flipRequested()
            t._flipT.restart()
        }
    }
    function flipReady() { if (++_ready >= faders) _applyFlip() }
    function _applyFlip() {
        _flipT.stop()
        _applied = fileSig
        wallPal = fileWallPal; wallColours = fileWallColours; light = fileLight
        flipped()
    }
    property Timer _flipT: Timer { interval: 350; onTriggered: t._applyFlip() }
    // from here on the three are set only by _applyFlip (the bindings above are just the start values)
    Component.onCompleted: { light = fileLight; wallPal = fileWallPal; wallColours = fileWallColours; _applied = fileSig }
    function setMode(mode) {
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf %s "$2" > "$1/theme"', "sh", stateDir, mode])
    }
    property FileView modeFile: FileView {
        path: t.stateDir + "/theme"
        watchChanges: true
        onFileChanged: reload()
        printErrors: false
        blockLoading: true
        // a missing file is not watched: create it ("dark") and load again, so the first switch is seen
        onLoadFailed: Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && [ -f "$1/theme" ] || printf dark > "$1/theme"', "sh", t.stateDir])
    }
    property Timer _retry: Timer { interval: 1000; running: true; onTriggered: { t.modeFile.reload(); t.coloursFile.reload(); t.paletteFile.reload() } }

    // ---------- colours: HALO or from the wallpaper ----------
    property FileView coloursFile: FileView {
        path: t.stateDir + "/colours"; watchChanges: true; onFileChanged: reload(); printErrors: false; blockLoading: true
        onLoadFailed: Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && [ -f "$1/colours" ] || printf halo > "$1/colours"', "sh", t.stateDir])
    }
    property FileView paletteFile: FileView {
        path: t.stateDir + "/palette.json"; watchChanges: true; onFileChanged: reload(); printErrors: false; blockLoading: true
        onLoadFailed: Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && [ -f "$1/palette.json" ] || printf "{}" > "$1/palette.json"', "sh", t.stateDir])
    }
    readonly property var fileWallPal: { try { return JSON.parse(paletteFile.text() || "{}") } catch (e) { return {} } }
    readonly property bool fileWallColours: coloursFile.text().trim() === "wall" && !!fileWallPal.accent && !!fileWallPal.glow
    // the accent family for a mode + source; the theme centre previews with the same function
    function accentFamily(isLight, wall, pal) {
        if (wall && pal && pal.accent && pal.glow) {
            const a = Qt.color(pal.accent)
            return { peri: a, peri2: isLight ? a : Qt.lighter(a, 1.25), lilac: Qt.color(pal.glow),
                     haze: isLight ? Qt.tint(a, Qt.rgba(1, 1, 1, 0.55)) : Qt.darker(a, 2.4) }
        }
        return isLight ? { peri: "#5b5ef0", peri2: "#5b5ef0", lilac: "#a9a6ff", haze: "#a9a6ff" }
                       : { peri: "#6b6ef5", peri2: "#8f8cff", lilac: "#c9c4ff", haze: "#2e2a63" }
    }
    readonly property var accents: accentFamily(light, wallColours, wallPal)
    // the fixed part of a palette (ground, panel, text, muted) — for previews of the other mode
    function basePalette(isLight) {
        return isLight ? { ground: "#e9e9ee", panel: "#f6f6f9", text: "#141418", muted: "#3c3c46" }
                       : { ground: darkInk, panel: "#0b0a16", text: darkGlow, muted: "#a9a6c8" }
    }
    // the theme centre's apply: palette first, then the switch (both watched)
    function setColours(src, pal) {
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf %s "$3" > "$1/palette.json.tmp" && mv "$1/palette.json.tmp" "$1/palette.json" && printf %s "$2" > "$1/colours"',
                                 "sh", stateDir, src, JSON.stringify(pal || {})])
    }

    // ---------- scale ----------
    // 2026-12-13 (the user: HALO looked too big next to the other apps): the screen's logical width / 1440 (the
    // mockups' width) scaled HALO on top of the compositor's own scale — ×1.42 on a 2560 px panel at 1.25, so
    // the bar, notifications and menus were 42 % bigger than every app. settings.json ui.size: a fixed factor
    // (1 = like the other apps, default 1.2) or "auto" (the old proportional scale). HALO_SCALE still wins.
    // Screens drawn in mockup px of the whole screen (desktop widgets, lock, power…) keep their own scale.
    property FileView _cfgFile: FileView {
        path: Quickshell.env("HOME") + "/.config/hypr/settings.json"
        watchChanges: true; onFileChanged: reload(); printErrors: false; blockLoading: true
    }
    readonly property var _size: { try { return (JSON.parse(_cfgFile.text() || "{}").ui || {}).size } catch (e) { return undefined } }
    readonly property real scale: {
        const env = Number(Quickshell.env("HALO_SCALE"))
        if (env > 0) return env
        const n = Number(_size)
        if (_size !== "auto" && n > 0) return Math.max(0.8, Math.min(2, n))
        if (_size === "auto") {
            const sc = Quickshell.screens.length ? Quickshell.screens[0] : null
            return sc ? Math.max(1, Math.min(2, sc.width / 1440)) : 1
        }
        return 1.2
    }
    function s(px) { return Math.round(px * scale) }
    // text (2026-12-24): like s(), times ui.text_scale (Settings → Display → Text size; Windows' "Text size"): the
    // words grow, the boxes around them keep their size unless they follow the text
    readonly property real textScale: { try { const v = Number((JSON.parse(_cfgFile.text() || "{}").ui || {}).text_scale); return v >= 0.9 && v <= 1.5 ? v : 1 } catch (e) { return 1 } }
    function t(px) { return Math.round(px * scale * textScale) }
    // hairlines stay 1 logical px (crisp), strokes that are "drawn" (rings) scale but never below 1
    function stroke(px) { return Math.max(1, px * scale) }

    // ---------- colour: dark (default) ----------
    readonly property color darkInk: "#040406"
    readonly property color darkGlow: "#f4f2ff"
    readonly property color darkSoft: "#d6d3f0"     // the dark mode's soft / muted, for screens that are always
    readonly property color darkSoft2: "#c9c6e6"
    readonly property color darkMuted: "#a9a6c8"    // dark (welcome, screensaver) — 2026-11-25

    // role tokens (switch with `light`)
    readonly property color ink:    light ? "#e9e9ee" : darkInk           // background
    readonly property color inkLock: light ? "#e9e9ee" : "#000000"
    readonly property color night:  light ? "#ffffff" : "#0b0a16"         // deep panel tone / text on inverted fills
    readonly property color deep0:  "#141230"                             // wallpaper lens (dark only)
    readonly property color deep1:  "#262250"
    readonly property color haze:   accents.haze         // low end of gradients
    readonly property color peri:   accents.peri         // the accent
    readonly property color peri2:  accents.peri2         // glows, sparklines
    readonly property color lilac:  accents.lilac         // focus rings, active marks
    readonly property color glow:   light ? "#141418" : darkGlow          // primary text, borders, inverted fills
    readonly property color soft:   light ? "#2a2a33" : darkSoft         // secondary text
    readonly property color soft2:  light ? "#33333d" : darkSoft2
    readonly property color muted:  light ? "#3c3c46" : darkMuted         // labels, meta (≥ 4.5:1)
    readonly property color alarm:  "#ff5f57"                             // ONLY mic/cam, REC, PANIC, critical
    readonly property color alarmSoft: "#ffb4ae"
    readonly property color warm:   "#ffcf9e"                             // lofi only
    readonly property color white:  "#ffffff"
    // fixed tones (2026-12-03, gathered from the parts that had them inline): the same in both modes
    readonly property color black:     "#000000"     // the island, the eclipse disc, screens that stay dark
    readonly property color onOrb:     "#0b0a16"     // text on the orb gradient / an accent bubble
    readonly property color darkBright: "#e8e6fa"    // bright text on the dark side (one step under darkGlow)
    readonly property color darkDim:   "#6f6c8f"     // a dim line on the dark side (under darkMuted)
    readonly property color bubble:    "#efeaff"     // the ring bubbles' stroke
    readonly property color eclipseNear: "#ebe8ff"   // the eclipse's lit rim
    readonly property color orbHalo:   "#e4e1ff"     // the welcome orb's outer glow
    readonly property color alarmMid:  "#ff8a80"     // critical borders, PANIC rings
    readonly property color alarmPale: "#ffd9d6"     // PANIC's word
    readonly property color alarmDeep: "#14060a"     // PANIC's disc

    // orb gradient (stays blue/white in light mode)
    readonly property color orbMid:  "#d9d5ff"
    readonly property color orbEdge: "#7b7ef7"

    // panels: radius 0, 1 px border, translucent fill + Hyprland blur (layer rule)
    readonly property color panelFill:   light ? Qt.rgba(0.96, 0.96, 0.97, 0.86) : Qt.rgba(8/255, 7/255, 16/255, 0.82)
    readonly property color panelBorder: Qt.alpha(glow, light ? 0.5 : 0.40)
    readonly property color hairline:    Qt.alpha(glow, light ? 0.24 : 0.18)
    readonly property color overshoot:   Qt.alpha(glow, light ? 0.36 : 0.28)
    readonly property color keyBorder:   Qt.alpha(glow, 0.30)
    readonly property color keyFill:     light ? Qt.rgba(1, 1, 1, 0.5) : Qt.rgba(4/255, 4/255, 6/255, 0.5)
    readonly property color btnBorder:   Qt.alpha(glow, 0.35)
    readonly property color chipBorder:  Qt.alpha(glow, 0.28)
    readonly property color hover:       Qt.alpha(glow, 0.06)

    // ---------- type ----------
    readonly property string display: "Inter Tight"      // 800, tight tracking: clocks, LAUNCH, PRIVACY…
    readonly property string mono:    "JetBrains Mono"   // labels, meta
    readonly property string serif:   "Instrument Serif" // dates, titles, lyrics, bodies, empty states

    // sizes in mockup px (pass through s())
    readonly property real fsLabel: 10.5   // [01] TIME
    readonly property real fsMeta:  11
    readonly property real fsUi:    14
    readonly property real fsSerif: 20
    readonly property real fsTitle: 32
    readonly property real fsHuge:  84     // LAUNCH
    readonly property real fsClock: 190    // desktop clock
    // letter-spacing is in em in the design; Qt wants px → tracking(em, size)
    function tracking(em, sizePx) { return em * sizePx }

    // ---------- layout (mockup px) ----------
    readonly property int margin: 64        // content margin
    readonly property int marginWide: 80    // music composition
    readonly property int corner: 40        // corner labels / huge words
    readonly property int barHeight: 44
    readonly property int barPad: 22
    readonly property int islandHeight: 30
    readonly property int notifWidth: 360
    readonly property int notifGap: 10
    readonly property int notifEdge: 22
    readonly property int overshootLen: 12
    readonly property int keyHeight: 32
    readonly property int btnHeight: 30
    readonly property int gap: 8

    // ---------- motion ----------
    readonly property var easeEnter:  [0.2, 0.8, 0.2, 1, 1, 1]     // entrances .4–.8 s
    readonly property var easeGlide:  [0.3, 1.3, 0.4, 1, 1, 1]     // gliding selection .28–.35 s
    readonly property var easeIsland: [0.3, 1.4, 0.4, 1, 1, 1]     // island width .55 s
    readonly property var easeUnlock: [0.6, 0, 0.2, 1, 1, 1]       // eclipse ×14 .9 s
    readonly property int durEnter: 500
    readonly property int durGlide: 300       // a selection row to row (2026-12-16: every list now uses this one)
    readonly property int durGlideTab: 350    // a tab underline / segment: a longer way, a little longer
    readonly property int durHover: 140       // hover / chosen colour
    // exits (2026-12-16, the convention the parts already followed): accelerating away, shorter than the way in —
    // Easing.InCubic for movement, Easing.InQuad for fades, ≈ 0.6 × the entrance
    readonly property int durIsland: 550
    readonly property int durUnlock: 900
    readonly property int stagger: 40
    readonly property int enterShift: 10   // entrances come from +8–14 px

    // ambient periods (s)
    readonly property real breathe: 4
    readonly property real ripple: 6
    readonly property real rise: 7
    readonly property int ambientFps: 30
}
