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
