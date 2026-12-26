// Logic.js (2026-12-16): HALO's pure functions — no Quickshell, no state, no I/O — so tests/qml can run them
// under qmltestrunner (tests/run.sh, the CI's check job). A function moves here when it is plain logic that broke
// or could break quietly; the QML keeps a one-line wrapper (Sys.mmss → Logic.mmss).
.pragma library

// seconds → "mm:ss", or "h:mm:ss" from an hour (the timer, the island, the music panel)
function mmss(t) {
    t = Math.max(0, Math.round(t))
    return (t >= 3600 ? Math.floor(t / 3600) + ":" : "") + String(Math.floor(t % 3600 / 60)).padStart(2, "0")
        + ":" + String(t % 60).padStart(2, "0")
}

// the hub timer's next length up (dir 1) or down (dir -1), in seconds: 1 min steps under 10 min, 5 under an hour,
// 15 above, between 1 min and 3 h; an odd length lands on the step's grid
function stepSecs(s, dir) {
    const m = Math.round(s / 60)
    const st = dir > 0 ? (m < 10 ? 1 : m < 60 ? 5 : 15) : (m <= 10 ? 1 : m <= 60 ? 5 : 15)
    // the next mark on that step's grid, never past it (13 min + → 15, not 20: Math.round did that)
    const next = dir > 0 ? Math.floor((m + st) / st) * st : Math.ceil((m - st) / st) * st
    return Math.max(1, Math.min(180, next)) * 60
}

// the hub's tabs in settings.json hub.order: the ids it names (known, once each), then the rest in their order
function tabOrder(raw, all) {
    const want = Array.isArray(raw) ? raw.filter((id, i, a) => a.indexOf(id) === i && all.some(t => t.id === id)) : []
    return want.map(id => all.find(t => t.id === id)).concat(all.filter(t => want.indexOf(t.id) < 0))
}

// Settings' IPC "open SECTION": a 1-based number or a title prefix (any case) → an index into titles, clamped
function sectionIndex(arg, titles) {
    const s = String(arg).trim(), n = parseInt(s)
    const i = !isNaN(n) && String(n) === s ? n - 1 : titles.findIndex(t => t.toLowerCase().startsWith(s.toLowerCase()))
    return Math.max(0, Math.min(titles.length - 1, i))
}

// Something laid out for one size, on another (2026-12-24: the desktop's widgets and notes on a 21:9 screen):
// it keeps its distance to the nearest edge — what was in the right / lower half stays as far from that edge.
// v: its start, size: its length, from: the size it was laid out for, to: this screen's.
// a full-screen view's mockup px (2026-12-24): the 1440×900 frame fitted to whichever side is tighter (a 21:9
// screen: the height; a 4:3 one: the width); on a portrait screen the frame turns to 900×1440
function portrait(w, h) { return w < h * 1.15 }
function mockU(w, h) {
    if (!(w > 0 && h > 0)) return 1
    return portrait(w, h) ? Math.min(w / 900, h / 1440) : Math.min(h / 900, w / 1440)
}
// a piece's mockup px (2026-12-24): its window's u (each full-screen view's, fitted to that screen's shape), or the
// fallback when it has none — screens[0] was the wrong screen with two of them, and the wrong shape on a rotated one
function winU(w, fallback) { return w && w.u > 0 ? w.u : fallback }
function edgeMap(v, size, from, to) {
    if (from <= 0 || Math.abs(from - to) < 1) return v
    return v + size / 2 > from / 2 ? to - (from - v) : v
}

// What draws outside its window (2026-12-26, tools/test-screens.sh through `halo fit`): a walk of the item tree
// from root, in window coordinates. Reported: things that paint (text, images, filled or bordered rectangles,
// shaders, canvases) reaching more than tol px past an edge; a Text that doesn't elide counts its painted text,
// not its box. Under a clip only the clipping item is looked at (what it holds can't spill past it). Hidden,
// transparent and objectName "bleed" items (drawn past the edge on purpose) are skipped with what they hold.
// → [{ what, x, y, w, h, l, t, r, b }]: the box and how far past each edge, at most max of them.
function paints(it) {
    const kind = String(it)
    if (/ShaderEffect|Canvas|Shape/.test(kind)) return true
    if (typeof it.text === "string") return it.text.length > 0
    if (it.source !== undefined && typeof it.status === "number" && "sourceSize" in it) return String(it.source) !== ""
    if (it.color !== undefined && it.border !== undefined && it.radius !== undefined)
        // a border counts when set: Qt's untouched pen reads 1 px black (and draws nothing)
        return (it.color && it.color.a > 0.02) || (it.border && it.border.width > 0 && it.border.color.a > 0.02
                && !(it.border.width === 1 && String(it.border.color) === "#000000"))
    return false
}
function describe(it) {
    const kind = String(it).replace(/\(.*$/, "").replace(/^QQuick/, "").replace(/_QML(TYPE)?_\d+$/, "")
    const name = it.objectName || (typeof it.text === "string" ? '"' + it.text.slice(0, 32) + '"' : "")
    return name ? kind + " " + name : kind
}
function overflow(root, W, H, tol, max) {
    tol = tol === undefined ? 2 : tol; max = max || 40
    const out = []
    function box(it) {
        // its own rect (a Text's painted text when that is wider), mapped by two corners: a scaled item maps smaller
        let x = 0, y = 0, w = it.width, h = it.height
        if (typeof it.text === "string" && it.elide === 3 && it.contentWidth !== undefined) {   // Text.ElideNone
            const cw = it.contentWidth, ch = it.contentHeight, ha = it.horizontalAlignment, va = it.verticalAlignment
            if (cw > w) { x = ha === 2 ? w - cw : ha === 4 ? (w - cw) / 2 : 0; w = cw }   // AlignRight / AlignHCenter
            if (ch > h) { y = va === 64 ? h - ch : va === 128 ? (h - ch) / 2 : 0; h = ch }  // AlignBottom / AlignVCenter
        }
        const a = it.mapToItem(null, x, y), b = it.mapToItem(null, x + w, y + h)
        return { x: Math.min(a.x, b.x), y: Math.min(a.y, b.y), w: Math.abs(b.x - a.x), h: Math.abs(b.y - a.y) }
    }
    function check(it, b) {
        const l = -b.x, t = -b.y, r = b.x + b.w - W, bt = b.y + b.h - H
        if (Math.max(l, t, r, bt) > tol && out.length < max)
            out.push({ what: describe(it), x: Math.round(b.x), y: Math.round(b.y), w: Math.round(b.w), h: Math.round(b.h),
                       l: Math.max(0, Math.round(l)), t: Math.max(0, Math.round(t)), r: Math.max(0, Math.round(r)), b: Math.max(0, Math.round(bt)) })
    }
    function walk(it) {
        const kids = it.children || []
        for (let i = 0; i < kids.length; i++) {
            const c = kids[i]
            if (!c || !c.visible || c.opacity <= 0.01 || c.objectName === "bleed") continue
            if (c.width > 0 && c.height > 0 && (c.clip || paints(c))) check(c, box(c))
            if (!c.clip) walk(c)
        }
    }
    if (root) walk(root)
    return out
}
