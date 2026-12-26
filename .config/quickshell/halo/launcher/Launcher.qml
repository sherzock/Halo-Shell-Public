// Launcher (2026-11-24): HALO launcher + command palette + clipboard history (mockups 03 / 03b). Part of
// the HALO shell; launcher/shell.qml runs it alone. Behaviour ported from the old launcher/Launcher.qml:
//   - apps by fuzzy match + usage (~/.local/state/hypr-launcher/usage.json, shared with the old one)
//   - prefixes  = calc  > run  ? web  / files  ~ repos  @ zen  : glyphs  ! actions  # windows  (+ event)
//     without a prefix: apps, plus actions / windows that match well, plus the calculator for maths
//   - / ~ @ : + come from halo/backends/launcher-backend.py (debounced, stale answers dropped)
//   - Ctrl+Enter = the secondary action (open the folder, only copy the glyph, repo viewer…)
//   - clipboard history (cliphist) in the same window: Shift+Del removes (undo 5 s, Ctrl+Z)
//   - everything runs through Hyprland (hl.dsp.exec_cmd), outside this process' cgroup
//   - Konami code ↑↑↓↓←→←→BA → 30 s of the HALO 1-bit screen (tools/onebit.sh)
// Look: full screen veil over the blurred desktop (Hyprland rule "launcher"), LAUNCH (or CLIP) headline,
// an eclipse that previews the selection (or the calculator result), the query as a huge word, prefix
// chips, rows A.–H. with a gliding selection (.3 s overshoot), a flash when something launches.
// Favourites and hidden apps (2026-11-26, as caelestia): Ctrl+F pins an app (★, always first), Ctrl+H hides one
// (it only comes back when the query matches its name well, marked "hidden", and Ctrl+H there shows it again).
// Kept in ~/.local/state/hypr-launcher/prefs.json {fav: [ids], hidden: [ids]}.
// Keyboard: type · ↑↓ / Tab / Ctrl+J/K move · PgUp/PgDn · ⏎ run · Ctrl+⏎ alt · Alt+A…H pick a row ·
// Esc clears the query, then closes. The mouse works too (rows, chips).
// IPC target "launcher" keeps the old names: toggle apps|clip, open, close, search TEXT.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../common"

Scope {
    id: root
    property bool open: false
    // opens on the monitor with focus (2026-11-26), and stays there while open
    property var scr: Quickshell.screens[0]
    Connections { target: root; function onOpenChanged() { if (root.open) { root.scr = Sys.focusedScreen; root.rowsFresh = true; freshT.restart() } } }
    // the rows' cascade plays when the launcher opens; after that (2026-12-16, the motion review) a list rebuilt by
    // typing — any change in the count rebuilds every row — only cross-fades quickly: before, the whole cascade
    // replayed whenever the count changed and the rows snapped when it didn't
    property bool rowsFresh: false
    Timer { id: freshT; interval: 700; onTriggered: root.rowsFresh = false }
    property string mode: "apps"         // apps | clip
    property string query: ""
    property int current: 0

    // ---------- open / close ----------
    function show(m) {
        konamiPos = 0
        mode = m || "apps"
        query = ""
        current = 0
        if (mode === "clip") { commitClip(); clipItems = []; clipProc.running = true }
        else { winProc.running = true; Quickshell.execDetached(["python3", backend, "index"]) }   // no-op if fresh
        if (!open) Sys.sound("open")
        open = true
    }
    function hide() { if (open) Sys.sound("close"); open = false; commitClip() }
    IpcHandler {
        target: "launcher"
        function toggle(m: string): void { if (root.open && root.mode === (m || "apps")) root.hide(); else root.show(m) }
        function open(m: string): void { root.show(m) }
        function close(): void { root.hide() }
        function search(text: string): void { root.show("apps"); root.query = text }
    }

    // ---------- Konami ----------
    readonly property var konami: [Qt.Key_Up, Qt.Key_Up, Qt.Key_Down, Qt.Key_Down, Qt.Key_Left, Qt.Key_Right,
                                   Qt.Key_Left, Qt.Key_Right, Qt.Key_B, Qt.Key_A]
    property int konamiPos: 0
    function konamiKey(k) {
        if (k === konami[konamiPos]) konamiPos++
        else konamiPos = k === Qt.Key_Up ? (konamiPos === 2 ? 2 : 1) : 0
        if (konamiPos < konami.length) return false
        konamiPos = 0
        hide()
        run(Quickshell.shellDir + "/tools/onebit.sh 30")
        return true
    }

    // ---------- running things (through Hyprland) ----------
    function q(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }
    function run(cmd) { Hyprland.dispatch("hl.dsp.exec_cmd([==[" + cmd + "]==])") }

    // ---------- usage (frecency) ----------
    readonly property string stateDir: Sys.home + "/.local/state/hypr-launcher"
    FileView { id: usageFile; path: root.stateDir + "/usage.json"; blockLoading: true; printErrors: false }
    property var usage: { try { return JSON.parse(usageFile.text()) } catch (e) { return {} } }
    function bump(id) {
        const u = JSON.parse(JSON.stringify(usage))
        const e = u[id] || { count: 0, last: 0 }
        u[id] = { count: e.count + 1, last: Date.now() }
        usage = u
        Quickshell.execDetached(["mkdir", "-p", stateDir])
        usageFile.setText(JSON.stringify(u) + "\n")
    }
    FileView { id: prefsFile; path: root.stateDir + "/prefs.json"; blockLoading: true; printErrors: false }
    property var prefs: { try { const p = JSON.parse(prefsFile.text()); return { fav: p.fav || [], hidden: p.hidden || [] } } catch (e) { return { fav: [], hidden: [] } } }
    function togglePref(list, id) {
        const p = { fav: prefs.fav.slice(), hidden: prefs.hidden.slice() }
        const i = p[list].indexOf(id)
        if (i === -1) p[list].push(id); else p[list].splice(i, 1)
        if (list === "hidden" && i === -1) { const f = p.fav.indexOf(id); if (f !== -1) p.fav.splice(f, 1) }   // hiding unpins
        if (list === "fav" && i === -1) { const h = p.hidden.indexOf(id); if (h !== -1) p.hidden.splice(h, 1) }
        prefs = p
        Quickshell.execDetached(["mkdir", "-p", stateDir])
        prefsFile.setText(JSON.stringify(p) + "\n")
    }
    function frecency(id) {
        const e = usage[id]
        if (!e) return 0
        const days = (Date.now() - e.last) / 86400000
        return Math.log2(1 + e.count) * 25 + (days < 1 ? 40 : days < 7 ? 20 : 0)
    }

    // ---------- fuzzy match (as the old one: fzf-like subsequence with word-start bonus) ----------
    function match(qs, s) {
        if (!s) return -1
        s = String(s).toLowerCase()
        if (s === qs) return 1000
        if (s.startsWith(qs)) return 800 - Math.min(100, s.length - qs.length)
        const i = s.indexOf(qs)
        if (i > 0) return (/[\s\-_.]/.test(s[i - 1]) ? 650 : 450) - Math.min(100, i)
        const memo = {}
        const best = (qi, p) => {
            if (qi === qs.length) return 0
            const key = qi * 1000 + p
            if (key in memo) return memo[key]
            let r = -1e6
            for (let j = s.indexOf(qs[qi], p + 1); j !== -1; j = s.indexOf(qs[qi], j + 1)) {
                const g = j === p + 1 && qi > 0 ? 15 : (j === 0 || /[\s\-_.]/.test(s[j - 1])) ? 12 : -30 - Math.min(15, j - p)
                r = Math.max(r, g + best(qi + 1, j))
            }
            return (memo[key] = r)
        }
        const sc = best(0, -1)
        return sc < 12 * qs.length - 45 * Math.floor(qs.length / 3) ? -1 : 200 + sc
    }

    // ---------- calculator (numbers, operators and Math functions only) ----------
    function calc(expr) {
        let e = expr.trim().replace(/,/g, ".").replace(/\^/g, "**").replace(/×/g, "*").replace(/÷/g, "/")
        if (!e) return null
        const fns = { sqrt: "Math.sqrt", sin: "Math.sin", cos: "Math.cos", tan: "Math.tan", log: "Math.log10",
                      ln: "Math.log", abs: "Math.abs", round: "Math.round", floor: "Math.floor", ceil: "Math.ceil",
                      pi: "Math.PI", e: "Math.E" }
        const words = e.match(/[a-z]+/gi) || []
        for (const w of words) if (!(w.toLowerCase() in fns)) return null
        e = e.replace(/[a-z]+/gi, (w) => fns[w.toLowerCase()])
        if (!/^[0-9+\-*/().%\sMathPIEsqrtincoablgdufe]+$/.test(e)) return null
        try {
            const v = Function("\"use strict\"; return (" + e + ")")()
            if (typeof v !== "number" || !isFinite(v)) return null
            return String(Math.round(v * 1e10) / 1e10)
        } catch (err) { return null }
    }
    function looksLikeMath(s) { return /\d/.test(s) && /[+\-*/^%()]|sqrt|sin|cos|tan|log|ln/.test(s) && !/^[a-z]+$/i.test(s) }

    // ---------- system actions (lowercase, as in mockup 03b) ----------
    readonly property string ws: Sys.backends + "/"
    readonly property string hs: Sys.hyprScripts + "/"
    // HALO's own tools (2026-11-30: screenshot / repo viewer ran the old rice's hypr/scripts launchers)
    readonly property string ht: Sys.tools + "/"
    // fn: done inside HALO (no process); cmd: through Hyprland
    readonly property var actions: [
        { title: "wifi toggle", kw: "wireless network on off", cmd: ws + "wifi-toggle.sh" },
        { title: "bluetooth toggle", kw: "bt on off", cmd: ws + "bt-toggle.sh" },
        { title: "dark theme", kw: "mode night", fn: "dark" },
        { title: "light theme", kw: "mode paper day", fn: "light" },
        { title: "random wallpaper", kw: "shuffle background next", cmd: hs + "wallpaper.sh random" },
        { title: "lock", kw: "lock screen", cmd: hs + "lock.sh" },
        { title: "screenshot", kw: "capture print area", cmd: "sh -lc " + q(ht + "screenshot.sh") },
        { title: "record screen", kw: "video capture", cmd: ws + "record.sh" },
        { title: "record a region", kw: "video capture area", cmd: ws + "record.sh region" },
        { title: "game mode", kw: "gaming performance", cmd: ws + "game-mode.sh toggle" },
        { title: "focus mode", kw: "concentrate dim", cmd: ws + "focus-mode.sh toggle" },
        { title: "lofi mode", kw: "music rain chill", cmd: ws + "lofi-mode.sh toggle" },
        { title: "awake mode", kw: "caffeine keep screen on", cmd: ws + "awake-mode.sh toggle" },
        { title: "ghost mode", kw: "privacy vpn mac hostname", cmd: hs + "ghost-mode.sh toggle" },
        { title: "panic", kw: "privacy emergency hide", cmd: hs + "panic.sh" },
        { title: "night light", kw: "warm blue light", cmd: ws + "nightlight.sh toggle" },
        { title: "do not disturb", kw: "dnd notifications silence", fn: "dnd" },
        { title: "notifications", kw: "notification center history inbox", fn: "notifs" },
        { title: "mute audio", kw: "sound volume silence", cmd: "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle" },
        { title: "mute microphone", kw: "mic", cmd: "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle" },
        { title: "play / pause", kw: "music media", cmd: "playerctl play-pause" },
        { title: "next track", kw: "music skip", cmd: "playerctl next" },
        { title: "color picker", kw: "hex eyedropper", cmd: "hyprpicker -a" },
        { title: "clipboard history", kw: "paste copy", fn: "clip" },
        { title: "control center", kw: "quick settings toggles", cmd: ws + "control-menu.sh" },
        { title: "settings", kw: "preferences config", cmd: ws + "settings-menu.sh" },
        { title: "keyboard shortcuts", kw: "keys binds cheatsheet help", cmd: ws + "qs-menu.sh keys-menu" },
        { title: "overview", kw: "workspaces expose", cmd: ws + "qs-menu.sh overview" },
        { title: "system monitor", kw: "task manager cpu ram processes", cmd: ws + "qs-menu.sh sysmon-menu center" },
        { title: "setups", kw: "layouts workspaces code study gaming", cmd: ws + "setups-menu.sh" },
        { title: "privacy", kw: "camera mic dns shield", cmd: ws + "privacy-menu.sh" },
        { title: "restore last session", kw: "reopen apps previous", cmd: "python3 " + hs + "session.py restore" },
        { title: "restart the shell", kw: "halo reload quickshell", fn: "reload" },
        { title: "power menu", kw: "shutdown reboot restart log out", cmd: ws + "power-menu.sh" },
        { title: "suspend", kw: "sleep", cmd: "systemctl suspend" }
    ].concat(plugActions)
    // plugins with an app (2026-12-03): one action each while installed and on (the repo viewer, the clicker…)
    readonly property var plugActions: Plugins.on("app").map(p => ({ title: p.name.toLowerCase(), kw: "plugin " + p.description,
                                                                    cmd: "python3 " + ht + "plugins.py run " + p.id }))
    // ctrl+⏎ on a repo opens it in the repo plugin, when it is there
    readonly property bool repoApp: Plugins.on("app").some(p => p.id === "repo")
    function doFn(fn) {
        if (fn === "dark" || fn === "light") { Theme.setMode(fn); run(ht + "apply-theme.sh " + fn) }   // HALO + the apps (HALO's apply-theme; the old one is gone, 2026-11-30)
        else if (fn === "dnd") Shared.notifRequest("toggleDnd")
        else if (fn === "notifs") Shared.notifRequest("toggleCenter")
        else if (fn === "clip") { show("clip"); return false }
        else if (fn === "reload") Quickshell.execDetached(["quickshell", "ipc", "-c", "halo", "call", "halo", "reload"])
        return true
    }

    // ---------- open windows ----------
    property var windows: []
    Proc { part: "launcher";
        id: winProc
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.windows = JSON.parse(text).filter(c => c.mapped && c.workspace && (c.workspace.id > 0 || c.workspace.name === "special:magic"))
                        .map(c => ({ addr: c.address, cls: c.class || "", title: c.title || c.class || "",
                                     ws: c.workspace.name.startsWith("special") ? "scratchpad" : "workspace " + c.workspace.id,
                                     focus: c.focusHistoryID }))
                } catch (e) { root.windows = [] }
            }
        }
    }

    // ---------- clipboard (cliphist) ----------
    property var clipItems: []
    property var clipGone: []
    Proc { part: "launcher"; quietExit: true;
        id: clipProc
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                root.clipItems = text.split("\n").filter(l => l.includes("\t")).map(l => {
                    const t = l.indexOf("\t"), body = l.slice(t + 1)
                    return { id: l.slice(0, t), text: body, img: /^\[\[ binary data/.test(body) }
                }).filter(c => !root.clipGone.includes(c.id))
            }
        }
    }
    property var clipRemoved: null
    function removeClip() {
        const r = results[current]
        if (!r || r.type !== "clip") return
        commitClip()
        const i = clipItems.findIndex(c => c.id === r.id)
        clipRemoved = { item: clipItems[i], index: i }
        clipItems = clipItems.filter(c => c.id !== r.id)
        toast.show("removed from clipboard history.", "undo · ctrl+z", 5000)
    }
    function commitClip() {
        if (!clipRemoved) return
        clipGone = clipGone.concat([clipRemoved.item.id]).slice(-20)
        Quickshell.execDetached(["sh", "-c", "cliphist list | grep -m1 '^" + clipRemoved.item.id + "\t' | cliphist delete"])
        clipRemoved = null
    }
    function undoClip() {
        if (!clipRemoved) return
        const l = clipItems.slice(); l.splice(clipRemoved.index, 0, clipRemoved.item)
        clipItems = l; clipRemoved = null
        toast.dismiss()
    }

    // ---------- async sources (launcher-backend.py) ----------
    readonly property string backend: Sys.backends + "/launcher-backend.py"
    readonly property var asyncKinds: ({ files: "files", projects: "projects", zen: "zen", glyphs: "glyphs", event: "event" })
    readonly property bool isAsync: kind in asyncKinds
    readonly property string asyncArg: isAsync ? query.slice(1).trim() : ""
    property var asyncRes: ({ kind: "", q: "", items: [] })
    property string asyncWant: ""
    onAsyncArgChanged: if (isAsync) asyncTimer.restart()
    onKindChanged: if (isAsync) asyncTimer.restart()
    Timer { id: asyncTimer; interval: root.asyncArg === "" ? 0 : 90; onTriggered: root.asyncRun(root.kind, root.asyncArg) }
    function asyncRun(k, a) {
        if (asyncProc.running) { asyncWant = k + "\t" + a; return }
        asyncProc.k = k
        asyncProc.command = ["python3", backend, asyncKinds[k], a]
        asyncProc.running = true
    }
    Proc { part: "launcher";
        id: asyncProc
        property string k: ""
        stdout: StdioCollector {
            onStreamFinished: {
                try { const r = JSON.parse(text); root.asyncRes = { kind: asyncProc.k, q: r.q, items: r.items } } catch (e) { asyncProc.bad(e, text) }
            }
        }
        onExited: {
            if (!root.asyncWant) return
            const w = root.asyncWant.split("\t"); root.asyncWant = ""
            if (w[0] === root.kind && w.slice(1).join("\t") === root.asyncArg) root.asyncRun(w[0], w.slice(1).join("\t"))
        }
    }
    function zenWindowFor(title) {
        const w = windows.find(x => x.cls.toLowerCase().startsWith("zen") && x.title.startsWith(title))
        return w ? w.addr : ""
    }

    // ---------- results ----------
    readonly property var prefixes: [["=", "calc"], [">", "run"], ["?", "web"], ["/", "files"], ["~", "repos"],
                                     ["@", "zen"], [":", "glyphs"], ["!", "actions"], ["#", "windows"]]
    readonly property string kind: mode === "clip" ? "clip"
        : query.startsWith(">") ? "run" : query.startsWith("?") ? "web" : query.startsWith("=") ? "calc"
        : query.startsWith("!") ? "actions" : query.startsWith("#") ? "windows"
        : query.startsWith("/") ? "files" : query.startsWith("~") ? "projects" : query.startsWith("@") ? "zen"
        : query.startsWith(":") ? "glyphs" : query.startsWith("+") ? "event" : "apps"
    readonly property string activePrefix: kind === "apps" || kind === "clip" ? "" : query.charAt(0)
    readonly property string modeLabel: mode === "clip" ? "· CLIPBOARD" : ({ calc: "· CALC ONLY", run: "· RUN", web: "· WEB",
        files: "· FILES ONLY", projects: "· REPOS ONLY", zen: "· ZEN ONLY", glyphs: "· GLYPHS ONLY", actions: "· ACTIONS ONLY",
        windows: "· WINDOWS ONLY", event: "· NEW EVENT" })[kind] || "· EVERYTHING"
    readonly property var apps: DesktopEntries.applications.values.filter(a => !a.noDisplay)

    // kind tag + box glyph for a result
    function tagOf(r) {
        return ({ app: "APP", action: "ACTION", window: "WINDOW", file: r.dir ? "FOLDER" : "FILE", project: "REPO",
                  zen: r.tab ? "TAB" : "LINK", glyph: "GLYPH", calc: "CALC", run: "RUN", web: "WEB", clip: r.img ? "IMAGE" : "CLIP",
                  event: "EVENT" })[r.type] || String(r.type || "").toUpperCase()
    }
    function boxOf(r) {
        return ({ app: ((r.entry ? r.entry.name : r.title) || "?").charAt(0).toUpperCase(), action: "!", window: "#", file: "/", project: "~", zen: "@",
                  glyph: r.text || ":", calc: "=", run: ">", web: "?", clip: r.img ? "▣" : "”", event: "+" })[r.type] || "·"
    }

    readonly property var results: {
        const qs = query.trim().toLowerCase()
        if (isAsync) return asyncRes.kind === kind ? asyncRes.items : []
        if (kind === "clip") {
            const list = qs ? clipItems.filter(c => c.text.toLowerCase().includes(qs)) : clipItems
            return list.slice(0, 200).map(c => ({ type: "clip", img: c.img, title: c.text.replace(/\s+/g, " ").slice(0, 200),
                                                  sub: c.img ? "image · enter pastes it to the clipboard" : c.text.length + " chars", id: c.id, full: c.text }))
        }
        if (kind === "run") {
            const cmd = query.slice(1).trim()
            return cmd ? [{ type: "run", title: cmd, sub: "run command", cmd: cmd }] : []
        }
        if (kind === "web") {
            const s = query.slice(1).trim()
            return s ? [{ type: "web", title: s, sub: "search the web · duckduckgo", text: s }] : []
        }
        if (kind === "calc") {
            const r = calc(query.slice(1))
            return r === null ? [{ type: "none", title: "type an operation", sub: "2^10, (3+4)*12, sqrt 2 …" }]
                              : [{ type: "calc", title: r, sub: query.slice(1).trim() + " · enter copies it", text: r }]
        }
        const out = []
        if (kind === "actions" || kind === "windows") {
            const q2 = qs.slice(1).trim()
            const src = kind === "actions" ? actions : windows
            for (const x of src) {
                const sc = !q2 ? (kind === "windows" ? -x.focus : -src.indexOf(x))   // empty query: list order
                    : kind === "actions" ? Math.max(match(q2, x.title), ...x.kw.split(" ").map(k => match(q2, k) * 0.6))
                    : Math.max(match(q2, x.title) * 0.8, match(q2, x.cls))
                if (sc < 0 && q2) continue
                out.push(kind === "actions" ? { type: "action", title: x.title, sub: "system action", cmd: x.cmd, fn: x.fn, score: sc }
                                            : { type: "window", title: x.title, sub: x.ws + " · " + x.cls.toLowerCase(), addr: x.addr, score: sc })
            }
            out.sort((x, y) => y.score - x.score)
            return out
        }
        if (qs.length >= 2) {
            for (const x of actions) {
                const sc = Math.max(match(qs, x.title), ...x.kw.split(" ").map(k => match(qs, k) * 0.6))
                if (sc >= 400) out.push({ type: "action", title: x.title, sub: "system action", cmd: x.cmd, fn: x.fn, score: sc * 0.85 })
            }
            for (const x of windows) {
                const sc = Math.max(match(qs, x.title) * 0.8, match(qs, x.cls))
                if (sc >= 400) out.push({ type: "window", title: x.title, sub: x.ws + " · " + x.cls.toLowerCase(), addr: x.addr, score: sc * 0.9 })
            }
        }
        if (looksLikeMath(qs)) {
            const r = calc(qs)
            if (r !== null) out.push({ type: "calc", title: r, sub: qs + " · enter copies it", text: r, score: 1e9 })
        }
        for (const a of apps) {
            let s
            if (!qs) s = 0
            else {
                const exe = (a.command && a.command.length ? String(a.command[0]).split("/").pop() : "")
                s = Math.max(match(qs, a.name), match(qs, a.genericName) * 0.7, match(qs, exe) * 0.7,
                             Math.max(-1, ...(a.keywords || []).map(k => match(qs, k) * 0.5)))
                if (s < 0) continue
            }
            const hidden = prefs.hidden.indexOf(a.id) !== -1
            if (hidden && s < 800) continue
            const fav = prefs.fav.indexOf(a.id) !== -1
            const used = (usage[a.id] || {}).count || 0
            out.push({ type: "app", entry: a, title: (fav ? "★ " : "") + a.name, fav: fav, hidden: hidden,
                       sub: ((hidden ? "hidden · ctrl+h shows it again · " : "") + (a.genericName || a.comment || "app").toLowerCase() + (used ? " · used " + used + "×" : "")).slice(0, 80),
                       score: s + frecency(a.id) + (fav ? (qs ? 150 : 1e6) : 0) - (hidden ? 300 : 0) })
        }
        out.sort((x, y) => (y.score - x.score) || x.title.localeCompare(y.title))
        return out
    }
    onResultsChanged: if (current >= results.length) current = Math.max(0, results.length - 1)
    onQueryChanged: current = 0
    readonly property var cur: results[current] || null

    // ---------- activate ----------
    property string launching: ""
    function activate(i, alt) {
        const r = results[i === undefined ? current : i]
        if (!r || r.type === "none") return
        let close = true
        if (r.type === "file") run(alt ? "xdg-open " + q(r.dir ? r.path : r.path.replace(/\/[^/]*$/, "")) : "xdg-open " + q(r.path))
        else if (r.type === "project") run(alt && repoApp ? "python3 " + ht + "plugins.py run repo " + q(r.path) : hs + "app.sh run --cwd " + q(r.path) + " nvim .")
        else if (r.type === "zen") {
            const addr = r.tab && !alt ? zenWindowFor(r.title) : ""
            if (addr) Hyprland.dispatch(`hl.dsp.focus({window="address:${addr}"})`)
            else run(hs + "app.sh browser " + q(r.url))
        }
        else if (r.type === "glyph") run(alt ? "wl-copy -- " + q(r.text) : "sh -c " + q("wl-copy -- " + q(r.text) + "; sleep 0.25; wtype -- " + q(r.text)))
        else if (r.type === "event") run("python3 " + q(backend) + " event-add " + q(r.text || query.slice(1).trim()))
        else if (r.type === "app") {
            const a = r.entry
            let cmd = (a.command || []).map(root.q).join(" ")
            if (!cmd) return
            if (a.runInTerminal) cmd = hs + "app.sh run " + cmd
            if (a.workingDirectory) cmd = "cd " + root.q(a.workingDirectory) + " && " + cmd
            run(cmd)
            bump(a.id)
        }
        else if (r.type === "run") run(r.cmd)
        else if (r.type === "action") { if (r.fn) close = doFn(r.fn); else run(r.cmd) }
        else if (r.type === "window") Hyprland.dispatch(`hl.dsp.focus({window="address:${r.addr}"})`)
        else if (r.type === "web") run("xdg-open " + q("https://duckduckgo.com/?q=" + encodeURIComponent(r.text)))
        else if (r.type === "calc") run("wl-copy -- " + q(r.text))
        else if (r.type === "clip") run("sh -c " + q("cliphist decode " + r.id + " | wl-copy"))
        if (!close) return
        // the flash: the eclipse bursts (×5, .9 s) while the caption names what ran; close a bit later
        launching = r.type === "calc" ? "wl-copy " + r.text : r.title
        flash.restart()
        closeLater.restart()
    }
    Timer { id: closeLater; interval: 520; onTriggered: { root.hide(); root.launching = "" } }

    function step(d) { if (results.length) current = Math.max(0, Math.min(results.length - 1, current + d)) }

    // ================= window =================
    PanelWindow {
        id: win
        FitProbe { name: "launcher"; window: win }   // halo fit (tools/test-screens.sh)
        screen: root.scr
        // stays up while the content leaves (2026-11-25: closing dropped it in one frame); keyboard focus
        // goes as soon as it closes, so a launched app gets the keys at once
        visible: root.open || launchIn.leaving || veilOut.running
        WlrLayershell.namespace: "launcher"
        Cover { name: "launcher"; on: root.open }   // the desktop steps back meanwhile (2026-12-16)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        onVisibleChanged: if (visible) { field.forceActiveFocus(); intro.restart() }
        // the veil, glow and grain fade out after the content on close; in, they are there at once.
        // An explicit animation (2026-11-25): a `Behavior { enabled: !root.open }` flipped in the same
        // instant as the value, so the veil dropped to 0 in one frame and only the eclipse's halo stayed
        // blurred and dark — a round patch around the sphere with the bare desktop around it.
        property real veil: 1
        NumberAnimation { id: veilOut; target: win; property: "veil"; to: 0; duration: 280; easing.type: Easing.InQuad }
        Connections {
            target: root
            function onOpenChanged() { if (root.open) { veilOut.stop(); win.veil = 1 } else veilOut.restart() }
        }

        // the canvas: mockup px → s(); positions from Launcher.dc.html
        // 2026-12-24: the mockup (1440×900) fits whichever side is tighter (a 21:9 screen); on a portrait screen
        // the frame turns to 900×1440 and the layout stacks: the headline, then the list the full width, no eclipse
        readonly property bool portrait: width < height * 1.15
        readonly property real u: portrait ? Math.min(width / 900, height / 1440) : Math.min(height / 900, width / 1440)
        function px(v) { return v * u }

        Ambient { id: amb; running: win.visible }

        // veil over the blurred desktop + a soft light where the horizon would be
        Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.ink, 0.55); opacity: win.veil }
        Glow {
            opacity: win.veil
            anchors.centerIn: parent; anchors.verticalCenterOffset: parent.height * 0.08
            width: parent.width * 0.9; height: parent.height * 0.75
            color: Theme.peri; strength: Theme.light ? 0.10 : 0.14; falloff: 1
        }
        Grain { anchors.fill: parent; t: amb.t; strength: 0.14 * win.veil }   // Grain uses opacity as its strength
        MouseArea { anchors.fill: parent; enabled: root.open; onClicked: root.hide() }   // click outside = close
        // the content, revealed by Enter on every open (2026-11-25): short, the field takes keys at once
        Item {
            id: content
            // 2026-12-24: the mockup stage, centred — on a 21:9 screen it hugged the left and left a third empty
            width: win.px(win.portrait ? 900 : 1440); height: win.px(win.portrait ? 1440 : 900); anchors.centerIn: parent

            // ---------- headline ----------
            Column {
                x: win.px(64); y: win.px(48)
                Text {
                    text: "[go]"
                    font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(20)
                    font.letterSpacing: Theme.tracking(-0.02, win.px(20))
                    color: Theme.glow
                }
                Text {
                    text: root.mode === "clip" ? "CLIP" : "LAUNCH"
                    font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(84)
                    font.letterSpacing: Theme.tracking(-0.055, win.px(84))
                    lineHeight: 0.86
                    color: Theme.glow
                }
            }
            Text {
                x: win.px(64); y: win.px(196)
                text: Sys.key("Apps: Launcher", "SUPER + SPACE") + " · apps, actions, windows\n" + Sys.key("Tools: Clipboard history", "SUPER + SHIFT + V") + " · clipboard history"
                font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.6
                color: Theme.muted
            }

            // ---------- eclipse preview (centre 340,500) ----------
            Item {
                id: preview
                visible: !win.portrait
                x: win.px(340); y: win.px(500)
                // dashed orbit, 70 s a turn
                Shape {
                    x: -width / 2; y: -height / 2
                    width: win.px(356); height: width
                    rotation: 360 * amb.phase(70)
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Qt.alpha(Theme.glow, 0.2); strokeWidth: 1; fillColor: "transparent"
                        strokeStyle: ShapePath.DashLine; dashPattern: [3, 3]
                        PathAngleArc { centerX: win.px(178); centerY: win.px(178); radiusX: win.px(178); radiusY: win.px(178); startAngle: 0; sweepAngle: 360 }
                    }
                }
                // ring orbiting at 196 (16 s) and orb at 164 (10 s, the other way)
                RingBubble {
                    readonly property real a: 2 * Math.PI * amb.phase(16)
                    size: win.px(30)
                    x: Math.cos(a) * win.px(196) - width / 2; y: Math.sin(a) * win.px(196) - height / 2
                }
                Orb {
                    readonly property real a: (140 - 360 * amb.phase(10)) * Math.PI / 180
                    size: win.px(14); glowReach: 0.4
                    x: Math.cos(a) * win.px(164) - width / 2; y: Math.sin(a) * win.px(164) - height / 2
                }
                Eclipse {
                    x: -width / 2; y: -height / 2
                    size: win.px(256)
                    breath: amb.wave(Theme.breathe)
                    Column {
                        id: pv
                        anchors.centerIn: parent
                        width: win.px(190)
                        spacing: win.px(8)
                        Text {
                            width: parent.width; horizontalAlignment: Text.AlignHCenter
                            text: root.cur && root.cur.type !== "none" ? root.tagOf(root.cur) : "NONE"
                            font.family: Theme.mono; font.pixelSize: win.px(10.5)
                            font.letterSpacing: Theme.tracking(0.3, win.px(10.5))
                            color: Theme.darkSoft2
                        }
                        Text {
                            visible: !!root.cur && root.cur.type === "calc"
                            width: parent.width; horizontalAlignment: Text.AlignHCenter
                            text: root.cur ? root.cur.title : ""
                            font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(54)
                            font.letterSpacing: Theme.tracking(-0.04, win.px(54))
                            fontSizeMode: Text.HorizontalFit; minimumPixelSize: win.px(20)
                            color: Theme.darkGlow
                        }
                        Text {
                            id: pvName
                            visible: !root.cur || root.cur.type !== "calc"
                            width: parent.width; horizontalAlignment: Text.AlignHCenter
                            text: root.cur ? (root.cur.type === "glyph" ? root.cur.text + "  " : "") + root.cur.title : (root.mode === "clip" ? "empty." : "nothing.")
                            font.family: Theme.serif; font.pixelSize: win.px(32)
                            lineHeight: 1.05
                            wrapMode: Text.WrapAtWordBoundaryOrAnywhere; maximumLineCount: 3; elide: Text.ElideRight   // whole words first (2026-12-16: "Utilit / y")
                            color: Theme.darkGlow
                            // namein: from +6 px, transparent, .4 s
                            onTextChanged: { opacity = 0; nameShift.y = win.px(6); nameIn.restart() }
                            transform: Translate { id: nameShift }
                            ParallelAnimation {
                                id: nameIn
                                NumberAnimation { target: pvName; property: "opacity"; to: 1; duration: 400; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                                NumberAnimation { target: nameShift; property: "y"; to: 0; duration: 400; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                            }
                        }
                        Text {
                            width: parent.width; horizontalAlignment: Text.AlignHCenter
                            text: root.cur ? root.cur.sub || "" : ""
                            font.family: Theme.mono; font.pixelSize: win.px(10)
                            wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                            color: Theme.darkMuted
                        }
                    }
                }
                // launch flash: white → lilac → peri burst, ×5 and gone in .9 s
                Glow {
                    id: burst
                    x: -width / 2; y: -height / 2
                    width: win.px(256) / 0.72; height: width
                    color: Theme.lilac; strength: 1; falloff: 1
                    opacity: 0
                    ParallelAnimation {
                        id: flash
                        NumberAnimation { target: burst; property: "scale"; from: 1; to: 5; duration: 900; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                        NumberAnimation { target: burst; property: "opacity"; from: 1; to: 0; duration: 900; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                    }
                }
            }
            Text {
                visible: root.launching !== "" && !win.portrait
                anchors.horizontalCenter: preview.horizontalCenter
                y: win.px(790)
                text: "hl.dsp.exec_cmd → " + root.launching
                font.family: Theme.mono; font.pixelSize: win.px(11)
                font.letterSpacing: Theme.tracking(0.2, win.px(11))
                color: Theme.glow
            }

            // ---------- palette (676, 56, 700 wide) ----------
            Item {
                id: palette
                x: win.px(win.portrait ? 64 : 676); y: win.px(win.portrait ? 270 : 56)
                width: win.portrait ? content.width - 2 * x : Math.min(win.px(700), content.width - x - win.px(64))
                height: content.height - y - win.px(80)
                transform: Translate { id: introShift }
                ParallelAnimation {
                    id: intro
                    NumberAnimation { target: palette; property: "opacity"; from: 0; to: 1; duration: 400; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                    NumberAnimation { target: introShift; property: "x"; from: win.px(16); to: 0; duration: 500; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                }
                MouseArea { anchors.fill: parent }   // clicks inside don't close

                Text {
                    id: qLabel
                    text: "[QUERY] " + root.modeLabel
                    font.family: Theme.mono; font.pixelSize: win.px(10.5)
                    font.letterSpacing: Theme.tracking(0.12, win.px(10.5))
                    color: Theme.muted
                }
                // the query: a huge word
                TextInput {
                    id: field
                    anchors { top: qLabel.bottom; topMargin: win.px(8); left: parent.left; right: parent.right }
                    height: win.px(72)
                    text: root.query
                    onTextEdited: root.query = text
                    Connections { target: root; function onQueryChanged() { if (field.text !== root.query) field.text = root.query } }
                    font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(64)
                    font.letterSpacing: Theme.tracking(-0.045, win.px(64))
                    color: Theme.glow
                    selectionColor: Theme.peri
                    clip: true
                    cursorDelegate: Rectangle { width: Theme.stroke(2); color: Theme.lilac; visible: field.cursorVisible }
                    Text {
                        visible: field.text === ""
                        text: root.mode === "clip" ? "search the clipboard" : "type, or a prefix"
                        font: field.font
                        color: Theme.light ? Qt.alpha(Theme.glow, 0.35) : Theme.darkDim
                    }
                    Keys.onPressed: (e) => {
                        if (root.konamiKey(e.key)) { e.accepted = true; return }
                        const ctrl = e.modifiers & Qt.ControlModifier, alt = e.modifiers & Qt.AltModifier
                        if (e.key === Qt.Key_Escape) { if (root.query) root.query = ""; else root.hide() }
                        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) root.activate(undefined, !!ctrl)
                        else if (e.key === Qt.Key_Down || e.key === Qt.Key_Tab || (e.key === Qt.Key_J && ctrl)) root.step(1)
                        else if (e.key === Qt.Key_Up || e.key === Qt.Key_Backtab || (e.key === Qt.Key_K && ctrl)) root.step(-1)
                        else if (e.key === Qt.Key_PageDown) root.step(8)
                        else if (e.key === Qt.Key_PageUp) root.step(-8)
                        else if (e.key === Qt.Key_Delete && (e.modifiers & Qt.ShiftModifier)) root.removeClip()
                        else if (e.key === Qt.Key_Z && ctrl && root.clipRemoved) root.undoClip()
                        else if (ctrl && (e.key === Qt.Key_F || e.key === Qt.Key_H) && root.cur && root.cur.type === "app") root.togglePref(e.key === Qt.Key_F ? "fav" : "hidden", root.cur.entry.id)
                        else if (alt && e.key >= Qt.Key_A && e.key <= Qt.Key_H) root.activate(list.topIndex + e.key - Qt.Key_A)
                        else return
                        e.accepted = true
                    }
                }
                Rectangle {
                    id: underline
                    anchors { top: field.bottom; topMargin: win.px(8); left: parent.left; right: parent.right }
                    height: 1; color: Qt.alpha(Theme.glow, 0.35)
                }
                // prefix chips (the active one inverted)
                Flow {
                    id: chips
                    visible: root.mode === "apps"
                    anchors { top: underline.bottom; topMargin: win.px(16); left: parent.left; right: parent.right }
                    spacing: win.px(6)
                    Repeater {
                        model: root.prefixes
                        Chip {
                            required property var modelData
                            text: modelData[0] + " " + modelData[1]
                            checked: root.activePrefix === modelData[0]
                            activeFocusOnTab: false
                            onClicked: { root.query = checked ? "" : modelData[0]; field.forceActiveFocus() }
                        }
                    }
                }

                // ---------- rows ----------
                ListView {
                    id: list
                    anchors { top: chips.visible ? chips.bottom : underline.bottom; topMargin: win.px(26); left: parent.left; right: parent.right }
                    // 8 rows (A.–H.) as in the mockup, fewer if the screen is short; the rest scrolls
                    height: Math.min(contentHeight, Math.min(8, Math.floor((palette.height - y) / rowH)) * rowH)
                    readonly property real rowH: win.px(56)
                    readonly property int topIndex: Math.floor(contentY / rowH)
                    clip: true
                    interactive: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.results.length
                    currentIndex: root.current
                    highlightFollowsCurrentItem: false
                    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                    // the gliding selection (.28 s, overshoot)
                    highlight: Rectangle {
                        width: list.width; height: list.rowH
                        y: list.currentItem ? list.currentItem.y : 0
                        Behavior on y { NumberAnimation { duration: Theme.durGlide; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
                        // on paper the lilac edge all but vanished (2026-12-16, the design review): the stronger accent there
                        border.width: 1; border.color: Theme.light ? Theme.peri : Qt.alpha(Theme.lilac, 0.85)
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.alpha(Theme.peri, 0.22) }
                            GradientStop { position: 1; color: Qt.alpha(Theme.peri, 0.04) }
                        }
                        visible: root.results.length > 0 && !!root.cur && root.cur.type !== "none"
                    }
                    delegate: Item {
                        id: row
                        required property int index
                        readonly property var r: root.results[index] || ({})
                        readonly property bool on: index === root.current
                        width: list.width; height: list.rowH
                        // rowin: staggered on open; a quick fade in place when typing rebuilds the list
                        opacity: 0
                        readonly property bool cascade: root.rowsFresh && !Sys.still
                        Component.onCompleted: { if (!cascade) rowShift.x = 0; rowIn.start() }
                        transform: Translate { id: rowShift; x: win.px(16) }
                        SequentialAnimation {
                            id: rowIn
                            PauseAnimation { duration: row.cascade ? Math.min(8, row.index) * 30 : 0 }
                            ParallelAnimation {
                                NumberAnimation { target: row; property: "opacity"; to: 1; duration: row.cascade ? 350 : 120; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                                NumberAnimation { target: rowShift; property: "x"; to: 0; duration: 350; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                            }
                        }
                        Text {   // A.–H.
                            x: win.px(10); anchors.verticalCenter: parent.verticalCenter
                            text: String.fromCharCode(65 + (row.index - list.topIndex)) + "."
                            visible: row.index - list.topIndex >= 0 && row.index - list.topIndex < 8
                            font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: win.px(11)
                            color: row.on ? Theme.lilac : Theme.muted
                        }
                        Item {   // the box: circle for apps, square otherwise; an orb when selected
                            id: box
                            x: win.px(52); anchors.verticalCenter: parent.verticalCenter
                            width: win.px(30); height: width
                            readonly property bool round: row.r.type === "app"
                            Orb { visible: row.on && box.round; anchors.fill: parent; size: parent.width; glowReach: 0.3; glowStrength: 0.6 }
                            Rectangle {
                                visible: row.on && !box.round
                                anchors.fill: parent
                                gradient: Gradient {
                                    GradientStop { position: 0; color: Theme.white }
                                    GradientStop { position: 0.45; color: Theme.orbMid }
                                    GradientStop { position: 1; color: Theme.orbEdge }
                                }
                            }
                            Rectangle {
                                visible: !row.on
                                anchors.fill: parent
                                radius: box.round ? width / 2 : 0
                                color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.45)
                            }
                            Text {
                                anchors.centerIn: parent
                                text: root.boxOf(row.r)
                                font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: win.px(13)
                                color: row.on ? Theme.onOrb : Theme.glow
                            }
                        }
                        Column {
                            x: win.px(94); anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - x - tag.width - win.px(28)
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: row.r.title || ""
                                font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(19)
                                font.letterSpacing: Theme.tracking(-0.02, win.px(19))
                                color: row.r.type === "none" ? Theme.muted : Theme.glow
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: row.r.sub || ""
                                font.family: Theme.mono; font.pixelSize: win.px(10)
                                color: Theme.muted
                            }
                        }
                        Rectangle {
                            id: tag
                            visible: row.r.type !== "none"
                            anchors { right: parent.right; rightMargin: win.px(16); verticalCenter: parent.verticalCenter }
                            width: tagT.implicitWidth + win.px(12); height: win.px(20)
                            color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.3)
                            Text {
                                id: tagT
                                anchors.centerIn: parent
                                text: root.tagOf(row.r)
                                font.family: Theme.mono; font.pixelSize: win.px(10)
                                font.letterSpacing: Theme.tracking(0.14, win.px(10))
                                color: Theme.light ? Theme.soft : Theme.darkBright
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onEntered: root.current = row.index
                            onClicked: root.activate(row.index)
                        }
                    }
                }
                Serif {
                    visible: root.results.length === 0
                    anchors { top: list.top; left: parent.left; leftMargin: win.px(10) }
                    topPadding: win.px(18)
                    italic: true; size: 26 * win.u / Theme.scale; color: Theme.soft2
                    text: root.mode === "clip" ? "nothing copied yet."
                        : root.isAsync && root.asyncArg === "" ? ({ files: "type a file name.", projects: "type a repo name.", zen: "tabs, bookmarks, history.",
                                                                    glyphs: "type a name: heart, arrow, check…", event: "mañana 10 dentista · viernes 18:30 cena" })[root.kind]
                        : "nothing here. try ? to search the web."
                }
            }

            // ---------- footer ----------
            Text {
                x: win.px(win.portrait ? 64 : 676); y: content.height - win.px(34) - height
                text: root.mode === "clip" ? "↑↓ move · ⏎ copy · ⇧del remove · ctrl+z undo · esc clear"
                    : ({ files: "⏎ open · ctrl+⏎ open the folder", projects: root.repoApp ? "⏎ nvim in kitty · ctrl+⏎ repo viewer" : "⏎ nvim in kitty",
                         zen: "⏎ jumps to the tab (or opens it)", glyphs: "⏎ types it · ctrl+⏎ only copies",
                         event: "⏎ adds it to the agenda" })[root.kind]
                      || (root.cur && root.cur.type === "app" ? "↑↓ move · ⏎ run · ctrl+f " + (root.cur.fav ? "unpin" : "pin") + " · ctrl+h " + (root.cur.hidden ? "show" : "hide") + " · esc clear"
                                                                : "↑↓ move · ⏎ run · alt+a…h pick · esc clear · sorted by match + usage")
                font.family: Theme.mono; font.pixelSize: win.px(10.5)
                color: Theme.muted
            }
            Text {
                visible: !win.portrait   // it would run into the footer's hints
                anchors.right: parent.right; anchors.rightMargin: win.px(64)
                y: content.height - win.px(34) - height
                text: "psst: ↑↑↓↓←→←→BA"
                font.family: Theme.mono; font.pixelSize: win.px(10.5)
                color: Theme.muted
            }
            Toast {
                id: toast
                anchors { right: parent.right; rightMargin: win.px(64); bottom: parent.bottom; bottomMargin: win.px(70) }
                onAction: root.undoClip()
                onDismissed: root.commitClip()
            }
        }
        Enter { id: launchIn; target: content; when: root.open; duration: 440; spread: 0.28; exitDuration: 220 }
    }
}
