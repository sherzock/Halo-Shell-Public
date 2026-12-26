// Settings (2026-11-24): SUPER+I, mockup 15 / 15b / 15c (Settings.dc.html; mockup px 1440×900, y from the
// screen top). Behaviour ported from the old settings-menu (View.qml): the options live in
// ~/.config/hypr/settings.json, defaults and labels come from settings.schema.json, every change is written at
// once and applied by halo/backends/settings-backend.sh `apply hypr|idle|night|apps|power|clip|weather`
// (250 ms debounce). Live values that are not settings (brightness, power profile, night light, do not
// disturb) are read and changed through the same backend / the notifications IPC.
// Nine sections, each a table of rows. A row is data: {k: "hypr.general.gaps_in", w: "slider"|"toggle"|"seg"|
// "text"|"info"|"button", …}; label/range come from the schema unless the row overrides them.
// Not here, on purpose: the living X and the radar (dropped from HALO).
// Keys: ↑ ↓ sections (or 1–9) · Tab / → into the rows · in the rows: ↑ ↓ move, ← → change, ⏎ / space toggle or
// press, ⏎ on a text row edits it (⏎ saves, Esc cancels) · Esc back to the sections, Esc again closes.
// Anything hard to undo (restart the shell, reset everything) asks in a white bar at the bottom.
// IPC "settings": toggle(ARG) → opened | closed (qs-menu.sh contract), close(), open(SECTION).
// 2026-11-26 (for people installing HALO): Keys (10th section, key 0) — every keybinding with a unique
// description can be changed. ⏎ on a row waits for the new keys: Hyprland switches its binds off meanwhile
// (bind_capture in hyprland.lua, 20 s failsafe) so they reach this panel; Esc cancels, ⌫ restores the default,
// Del turns it off. A combination already in use is refused. Saved in keys.binds and applied live
// (settings-backend.sh apply keys → apply_binds()); the keys menu (Super+H) reads hyprctl, so it follows.
// Also new: lite mode, sounds by kind, workspace slots / names, lock prompt / user name. The section area
// scrolls (Keys is longer than the screen) and follows the chosen row.
// Plugins (2026-12-03, 11th section, key -): the installed plugins with their switch (Del uninstalls one HALO
// ships, after asking), HALO's plugins not installed with an install button, broken folders with the reason.
// The second column holds the settings of every enabled plugin, a group each (plugin.json "settings", saved as
// plugins.ID.KEY); off or uninstalled, its group and keys are gone. Bar modules of plugins move in BAR MODULES.
// Calendars (2026-11-30): Region → CALENDARS lists every calendar (⏎ / ← → show or hide it, Del removes an .ics
// one after asking) and "Add a calendar" takes an iCal link: agenda-backend.py add-url downloads it first and
// only keeps it if it is a calendar. The links stay in ~/.config/hypr/calendars.txt (private, never tracked).
// The bar (2026-11-30): position, style, and BAR MODULES — every module of the bar in its order (start zone,
// the island, end zone): ⏎ / ← → shows or hides it, Shift + ↑ ↓ (or the arrows beside it) moves it within its
// zone. Saved in bar.start / bar.end / bar.hidden (plugin modules too). Notifications: the corner.
// 2026-12-02 (the last two that needed settings.json): Notifications → APPS, every app that has sent a
// notification (notifications/Notifications.qml keeps their names in ~/.local/state/hypr-notifications/apps.json;
// the history and the rules add theirs) with its mode normal / quiet / mute (← →), del forgets it; and
// Bar & desktop → HUB, the tab the clock opens and the hub's tabs in their order (shift ↑ ↓ or the arrows move
// one; saved in hub.order, hub/Hub.qml follows it). A row can carry its own val() / pick(v) (the app modes:
// app names may hold dots, so they can't be a settings path).
// Files (2026-12-03: this one was 1055 lines): SettingRow.qml draws a row, IdleTimeline.qml the idle chain,
// KeyCapture.qml is the Keys logic (binds, capture), PluginsTab.qml the Plugins logic; this file keeps the model
// (settings.json + schema, live values), the sections as data, what a row does (value / change / press), the
// panel and the keys.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import "../common"
import "../common/Logic.js" as Logic

Scope {
    id: root
    property bool open: false
    // opens on the monitor with focus (2026-11-26), and stays there while open
    property var scr: Quickshell.screens[0]
    Connections { target: root; function onOpenChanged() { if (root.open) root.scr = Sys.focusedScreen } }
    property int sec: 0
    property bool inRows: false
    property int row: 0
    property bool editing: false
    property var confirmQ: null

    function show(s) {
        if (s !== undefined && s >= 0) sec = s
        inRows = false; row = 0; editing = false; confirmQ = null
        cfgFile.reload(); live.running = true; infoP.running = true; docP.running = true
        kc.reload(); calsP.running = true; Plugins.rescan()
        open = true
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function hide() { if (!open) return; kc.endCapture(); open = false }
    Connections { target: Shared; function onSettingsRequest() { if (!root.open) root.show() } }
    // IPC "settings": the handler lives in shell.qml, which loads this part on the first call (2026-11-26,
    // memory); these are the functions it forwards to.
    readonly property QtObject ipc: ipcFns
    QtObject {
        id: ipcFns
        function toggle(arg: string): string { if (root.open) { root.hide(); return "closed" } root.show(); return "opened" }
        function close(): void { root.hide() }
        // SECTION: a title prefix ("bar") or a 1-based number (the old settings-menu.sh N)
        function open(section: string): void {
            root.show(Logic.sectionIndex(section, root.sections.map(s => s.title)))   // common/Logic.js (tested)
        }
    }

    // ---------- settings.json + schema ----------
    readonly property string backend: Sys.backends + "/settings-backend.sh"
    FileView { id: schemaFile; path: Sys.home + "/.config/hypr/settings.schema.json"; blockLoading: true; printErrors: false }
    readonly property var baseSchema: { try { return JSON.parse(schemaFile.text()).keys || {} } catch (e) { return {} } }
    // + each enabled plugin's settings (plugin.json) as plugins.ID.KEY (2026-12-03): they exist here only while
    // the plugin is installed and on
    readonly property var schema: {
        const out = Object.assign({}, baseSchema)
        for (const p of Plugins.list.filter(p => p.enabled))
            for (const st of p.settings)
                out["plugins." + p.id + "." + st.key] = { type: st.type === "bool" ? "bool" : st.type === "slider" ? "number" : "string",
                    "default": st["default"], desc: st.label || st.key, enum: st.values, min: st.min, max: st.max, step: st.step }
        return out
    }
    FileView { id: cfgFile; path: Sys.home + "/.config/hypr/settings.json"; blockLoading: true; printErrors: false }
    property var cfg: { try { return JSON.parse(cfgFile.text()) } catch (e) { return {} } }
    function get(path) {
        const v = path.split(".").reduce((a, k) => a === undefined || a === null ? undefined : a[k], cfg)
        return v === undefined ? (schema[path] ? schema[path].default : undefined) : v
    }
    function sectionOf(path) {   // what to re-apply (the old View.qml's table)
        return path.startsWith("hypr.") || path.startsWith("gestures.") || path === "display.refresh" || path === "display.external" || ["display.ext_position", "display.ext_align", "display.ext_workspaces", "display.lid_external"].indexOf(path) >= 0 || path === "display.screens" || path === "ui.reduce_motion" || path === "ui.lite" ? "hypr"
             : path.startsWith("keys.") ? "keys"
             : path.startsWith("idle.") ? "idle"
             : path === "display.nightlight_temp" || path.startsWith("display.night_auto") ? "night"
             : path.startsWith("apps.") ? "apps"
             : path.startsWith("power.lid") ? "power"
             : path === "clipboard.max" ? "clip"
             : path === "ui.text_scale" ? "text"
             : path === "display.cursor_size" ? "cursor"
             : path.startsWith("weather.") ? "weather" : ""
    }
    property var pending: ({})
    function set(path, value) {
        const c = JSON.parse(JSON.stringify(cfg))
        const keys = path.split(".")
        let o = c
        for (const k of keys.slice(0, -1)) o = (o[k] = (o[k] && typeof o[k] === "object") ? o[k] : {})
        o[keys[keys.length - 1]] = value
        cfg = c
        cfgFile.setText(JSON.stringify(c, null, 2) + "\n")
        const s = sectionOf(path)
        if (s) { const p = pending; p[s] = true; pending = p }
        applyT.restart()
    }
    Timer {
        id: applyT; interval: 250
        onTriggered: { for (const s in root.pending) Quickshell.execDetached(["bash", root.backend, "apply", s]); root.pending = {} }
    }

    // ---------- live values ----------
    property int brightness: -1
    property string profile: ""
    property bool night: false
    FileView { id: dndFile; path: Sys.home + "/.local/state/hypr-notifications/dnd"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    readonly property bool dnd: dndFile.loaded && dndFile.text().trim() === "1"
    Proc { part: "settings";
        id: live
        command: ["sh", "-c", 'b="$1"; echo "$(bash "$b" brightness)|$(bash "$b" profile)|$(bash "$b" nightlight)"', "sh", root.backend]
        stdout: StdioCollector { onStreamFinished: { const f = text.trim().split("|"); root.brightness = Number(f[0]) || -1; root.profile = f[1] || ""; root.night = f[2] === "on" } }
    }
    // ---------- other screens (2026-12-24): hyprctl monitors all, while Settings is open and on plug / unplug ----------
    property var mons: []
    Process {
        id: monsP
        running: root.open
        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector { onStreamFinished: { try {
            const all = JSON.parse(text)
            root.mons = all.filter(m => !/^(eDP|LVDS|DSI|FALLBACK|HEADLESS)/.test(m.name))
            root.lap = all.find(m => /^(eDP|LVDS|DSI)/.test(m.name)) || null
            scrInfo.reload()
        } catch (e) {} } }
    }
    property var lap: null
    // what hyprland.lua worked out per screen (recommended scale, the clean one, kind, ppi, inches)
    FileView { id: scrInfo; path: Sys.run + "/halo-screens.json"; printErrors: false }
    readonly property var scrMeta: { try { return scrInfo.loaded ? JSON.parse(scrInfo.text()) : {} } catch (e) { return {} } }
    function pct(v) { return Math.round(Number(v) * 100) + "%" }
    // 2026-12-24, Windows 11 as the reference: the recommended scale per screen (hyprland.lua recommended_scale)
    function scaleRows(m, isLaptop) {
        const desc = String(m.description || m.name), p = screenPrefs[desc] || {}, i = scrMeta[desc] || {}
        const rec = i.recommended ? Number(i.recommended) : 0, clean = i.clean ? Number(i.clean) : rec
        const recLabel = rec ? "auto · " + pct(clean) : "auto"   // the recommended one (short: 7 choices in a row)
        // under 100 % too (2026-12-24): a low-density screen (the 34" LG: 81 ppi) shows everything twice the
        // laptop's size at 100 %; Hyprland draws 80 / 83 % sharp there (Windows stops at 100)
        const vals = ["auto", 0.8, 0.9, 1, 1.25, 1.5, 2]
        const lw = Math.round(m.width / m.scale), lh = Math.round(m.height / m.scale)
        return [
            { w: "seg", id: "scale:" + desc, label: "Scale", values: vals,
              labels: { auto: recLabel, "0.8": "80%", "0.9": "90%", "1": "100%", "1.25": "125%", "1.5": "150%", "1.75": "175%", "2": "200%" },
              val: () => p.scale === undefined ? (isLaptop ? Number(m.scale) : "auto") : p.scale,
              pick: v => root.setScreen(desc, "scale", v === "auto" ? "auto" : Number(v)) },
            { w: "info", label: "  Now", value: () => m.disabled ? "off" : pct(m.scale) + " · works like " + lw + " × " + lh },
            { w: "info", label: "  Why", value: () => !rec ? "…" : (i.kind === "by resolution" ? "no size in its EDID: by resolution"
                : i.inches + "\" " + i.kind + " · " + i.ppi + " ppi → " + pct(rec) + (clean !== rec ? " · " + pct(clean) + " sharp" : "")
                  + (i.kind === "monitor" && i.ppi < 95 ? " · low density: 80–90 % fits more" : "")) } ]
    }
    Connections {
        target: Hyprland
        function onRawEvent(ev) { if (root.open && /^monitor(added|removed)/.test(ev.name)) monsT.restart() }
    }
    Timer { id: monsT; interval: 800; onTriggered: monsP.running = true }
    function monName(m) {   // "LG ULTRAWIDE" from "LG Electronics LG ULTRAWIDE 0x000224BC"
        const d = String(m.model || "").trim() || String(m.description || "").replace(/\s+0x[0-9A-Fa-f]+$/, "")
        return d || m.name
    }
    readonly property var screenPrefs: { const d = get("display.screens"); return d && typeof d === "object" && !Array.isArray(d) ? d : {} }
    function setScreen(desc, key, v) {
        const all = Object.assign({}, screenPrefs), o = Object.assign({}, all[desc] || {})
        if (v === undefined || v === null || v === "auto") delete o[key]; else o[key] = v
        if (Object.keys(o).length) all[desc] = o; else delete all[desc]
        set("display.screens", all)
    }
    function modesOf(m) {   // [{res, w, h, hz}] from "2560x1080@74.99Hz"
        return (m.availableModes || []).map(s => { const r = /^(\d+)x(\d+)@([\d.]+)/.exec(s); return r ? { res: r[1] + "x" + r[2], w: +r[1], h: +r[2], hz: +r[3] } : null }).filter(x => x)
    }
    function screenGroups() {
        if (!mons.length) return [{ label: "THIS SCREEN", rows: [{ w: "info", label: "No other screen connected", value: () => "its own settings appear here when one is" }] }]
        return mons.map(m => {
            const desc = String(m.description || m.name), p = screenPrefs[desc] || {}, modes = modesOf(m)
            const cur = m.width + "x" + m.height
            const ress = []
            for (const md of modes.slice().sort((a, b) => b.w * b.h - a.w * a.h)) if (ress.indexOf(md.res) < 0) ress.push(md.res)
            const res = p.res || cur
            let resVals = ress.slice(0, 3); if (resVals.indexOf(res) < 0) resVals = resVals.slice(0, 2).concat([res])
            const rates = modes.filter(md => md.res === res).map(md => md.hz).sort((a, b) => b - a)
            const uniq = []; for (const r of rates) if (!uniq.some(u => Math.round(u) === Math.round(r))) uniq.push(r)
            const hzVals = uniq.slice(0, 4).reverse(), labels = {}
            for (const r of hzVals) labels[String(r)] = Math.round(r) + " Hz"
            const hzNow = p.hz !== undefined ? Number(p.hz) : m.refreshRate
            const hzVal = hzVals.reduce((best, r) => Math.abs(r - hzNow) < Math.abs(best - hzNow) ? r : best, hzVals[0] || 0)
            const resLabels = {}; for (const r of resVals) resLabels[r] = r.replace("x", "×")
            return { label: (monName(m) + " · " + m.name).toUpperCase(), rows: [
                { w: "seg", id: "res:" + desc, label: "Resolution", values: resVals, labels: resLabels, val: () => res,
                  pick: v => { const best = modes.filter(md => md.res === v).map(md => md.hz).sort((a, b) => b - a)[0]
                               const all = Object.assign({}, root.screenPrefs), o = Object.assign({}, all[desc] || {})
                               o.res = v; if (best) o.hz = best; all[desc] = o; root.set("display.screens", all) } },
                { w: "seg", id: "hz:" + desc, label: "Refresh rate", values: hzVals, labels: labels, val: () => hzVal,
                  pick: v => { const all = Object.assign({}, root.screenPrefs), o = Object.assign({}, all[desc] || {})
                               o.res = res; o.hz = Number(v); all[desc] = o; root.set("display.screens", all) } },
            ].concat(root.scaleRows(m, false), [
                { w: "seg", id: "rot:" + desc, label: "Rotation", values: [0, 90, 180, 270], labels: { "0": "none", "90": "90°", "180": "180°", "270": "270°" },
                  val: () => Number(p.rotate) || 0, pick: v => root.setScreen(desc, "rotate", Number(v) || null) },
                { w: "seg", id: "vrr:" + desc, label: "Adaptive sync", values: [0, 2, 1], labels: { "0": "off", "2": "fullscreen", "1": "always" },
                  val: () => Number(p.vrr) || 0, pick: v => root.setScreen(desc, "vrr", Number(v) || null) },
                { w: "seg", id: "bits:" + desc, label: "Colour depth", values: [8, 10], labels: { "8": "8-bit", "10": "10-bit" },
                  val: () => Number(p.bits) === 10 ? 10 : 8, pick: v => root.setScreen(desc, "bits", Number(v) === 10 ? 10 : null) },
                { w: "button", label: "Its own settings", btn: Object.keys(p).length ? "forget" : "none yet", danger: Object.keys(p).length > 0,
                  act: () => { if (Object.keys(root.screenPrefs[desc] || {}).length) { const all = Object.assign({}, root.screenPrefs); delete all[desc]; root.set("display.screens", all); root.toast = "back to what the screen prefers" } } } ]) }
        })
    }

    // NVIDIA Dynamic Boost (nvidia-powerd moves power between CPU and GPU as the game needs; laptops)
    property string boost: "…"
    Process {
        running: root.open
        command: ["sh", "-c", "systemctl is-active nvidia-powerd 2>/dev/null; [ -e /usr/lib/systemd/system/nvidia-powerd.service ] && echo has"]
        stdout: StdioCollector { onStreamFinished: root.boost = text.indexOf("has") < 0 ? "not on this computer"
            : text.trim().startsWith("active") ? "on · power moves between CPU and GPU" : "off (nvidia-powerd)" }
    }
    // game mode's governor right now (backends/game-governor.py, 2026-12-20): read every 3 s while open
    FileView { id: govFile; path: Sys.run + "/game-governor.json"; printErrors: false }
    Timer { interval: 3000; repeat: true; running: root.open; triggeredOnStart: true; onTriggered: govFile.reload() }
    readonly property var gov: { try { return govFile.loaded ? JSON.parse(govFile.text()) : null } catch (e) { return null } }
    function govLine() {
        const g = gov
        if (!g || !g.profile) return "off · it adapts while a game runs"
        const t = (g.cpu ? Math.round(g.cpu) + " °C CPU" : "") + (g.gpu ? " · " + Math.round(g.gpu) + " °C GPU" : "")
        return g.why + " · " + ({ "power-saver": "saver", balanced: "balanced", performance: "performance" }[g.profile] || g.profile)
             + " · fans " + (g.fans === "max" ? "full" : "auto") + (g.cap < 100 ? " · CPU " + g.cap + " %" : "") + (t ? " · " + t : "")
    }
    Timer { id: brightT; interval: 60; onTriggered: Quickshell.execDetached(["bash", root.backend, "brightness", String(root.brightness)]) }
    property var info: ({})
    property var updates: null
    property var health: null
    Proc { part: "settings"; id: infoP; command: ["bash", root.backend, "info"]; stdout: StdioCollector { onStreamFinished: { try { root.info = JSON.parse(text) } catch (e) { infoP.bad(e, text) } if (!updP.running && root.updates === null) updP.running = true } } }
    Proc { part: "settings"; id: updP; command: ["bash", root.backend, "updates"]; stdout: StdioCollector { onStreamFinished: { try { root.updates = JSON.parse(text) } catch (e) { root.updates = {} } } } }
    Proc { part: "settings"; id: docP; command: [Sys.hyprScripts + "/rice-doctor.sh", "json"]; stdout: StdioCollector { onStreamFinished: { try { root.health = JSON.parse(text) } catch (e) { docP.bad(e, text) } } } }
    // ---------- calendars ----------
    readonly property string agenda: Sys.backends + "/agenda-backend.py"
    property var cals: []
    Proc { part: "settings"; id: calsP; command: ["python3", root.agenda, "calendars"]
        stdout: StdioCollector { onStreamFinished: { try { root.cals = JSON.parse(text) } catch (e) { calsP.bad(e, text) } } } }
    Process {
        id: calAct
        property string done: ""
        stdout: StdioCollector { id: calOut }
        stderr: StdioCollector { id: calErr }
        onExited: (code) => {
            if (code === 0) {
                let n = ""; try { n = JSON.parse(calOut.text).name } catch (e) {}
                root.toast = calAct.done + (n ? " · " + n : "")
            } else root.toast = calErr.text.trim().split("\n").pop() || "that didn't work"
            calsP.running = true
        }
    }
    function calRun(args, done, wait) {
        if (calAct.running) return
        calAct.done = done; toast = wait || ""
        calAct.command = ["python3", agenda].concat(args); calAct.running = true
    }
    function calRows() {
        const rows = cals.map(c => ({ w: "cal", id: "cal:" + c.id, cid: c.id, label: c.id === "local" ? "Local events" : c.name, on: c.on }))
        rows.push({ w: "text", id: "cal:add", label: "Add a calendar", hint: "paste an iCal link",
                    submit: t => { if (t) root.calRun(["add-url", t], "added", "downloading the calendar…") } })
        return rows
    }
    // ---------- bar modules ----------
    readonly property var modLabels: ({ go: "[go] power menu", workspaces: "Workspaces", window: "Workspace and app name",
        island: "Island · clock and events", modes: "Mode chips (game, focus…)",
        volume: "A. Volume", battery: "B. Battery", notifications: "N. Notifications" })
    readonly property var modZones: ({ start: ["go", "workspaces", "window"], end: ["modes", "volume", "battery", "notifications"] })
    // plugins (2026-12-03, common/Plugins.qml): an enabled plugin's bar module is "plugin:ID", in the same order
    // the bar uses: where bar.start / bar.end put it, else at the end of the zone its plugin.json asks for
    readonly property var plugMods: Plugins.on("bar").map(p => ({ id: "plugin:" + p.id, zone: p.bar.zone }))
    function placed(id) { return ["start", "end"].some(z => (get("bar." + z) || []).indexOf(id) >= 0) }
    function modOrder(z) {
        const raw = get("bar." + z)
        const ok = id => modZones[z].indexOf(id) >= 0 || plugMods.some(m => m.id === id)
        const want = Array.isArray(raw) ? raw.filter((id, i, a) => ok(id) && a.indexOf(id) === i) : []
        const rest = modZones[z].filter(id => want.indexOf(id) < 0)
        return want.concat(rest).concat(plugMods.filter(m => m.zone === z && !placed(m.id)).map(m => m.id))
    }
    function modOn(id) { return (get("bar.hidden") || []).indexOf(id) < 0 }
    function modLabel(id) {
        if (!id.startsWith("plugin:")) return modLabels[id]
        const p = Plugins.find(id.slice(7)); return (p ? p.name : id.slice(7)) + " · plugin"
    }
    function modRows() {
        const row = (id, z) => ({ w: "module", id: "mod:" + id, mod: id, zone: z, label: modLabel(id) })
        return modOrder("start").map(id => row(id, "start")).concat([row("island", "")]).concat(modOrder("end").map(id => row(id, "end")))
    }
    function toggleMod(r) {
        const h = (get("bar.hidden") || []).slice(), i = h.indexOf(r.mod)
        if (i < 0) h.push(r.mod); else h.splice(i, 1)
        set("bar.hidden", h)
    }
    function moveRow(r, dir) {   // shift ↑ ↓ / the arrows: true when it moved (the selection follows it)
        if (!r) return false
        if (r.w === "module") return moveMod(r, dir)
        if (r.w !== "order") return false
        const o = hubOrder(), i = o.indexOf(r.tab), j = i + dir
        if (i < 0 || j < 0 || j >= o.length) return false
        o.splice(i, 1); o.splice(j, 0, r.tab)
        set("hub.order", o)
        return true
    }
    function gb(b) { return Math.round((b || 0) / 1073741824) }
    function moveMod(r, dir) {   // true when it moved (the selection follows it)
        if (!r || !r.zone) return false
        const o = modOrder(r.zone), i = o.indexOf(r.mod), j = i + dir
        if (i < 0 || j < 0 || j >= o.length) return false
        o.splice(i, 1); o.splice(j, 0, r.mod)
        set("bar." + r.zone, o)
        return true
    }
    // ---------- notification apps ----------
    FileView { id: seenFile; path: Sys.home + "/.local/state/hypr-notifications/apps.json"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    FileView { id: nhistFile; path: Sys.home + "/.local/state/hypr-notifications/history.json"; printErrors: false }
    readonly property var appModes: { const a = get("notifications.apps"); return a && typeof a === "object" && !Array.isArray(a) ? a : {} }
    readonly property var notifApps: {
        const out = {}
        try { for (const n of JSON.parse(seenFile.text() || "{}").names || []) out[n] = true } catch (e) {}
        try { for (const it of JSON.parse(nhistFile.text() || "{}").items || []) if (it.appName) out[it.appName] = true } catch (e) {}
        for (const n in appModes) out[n] = true
        return Object.keys(out).filter(n => n).sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()))
    }
    function setAppMode(name, mode) {
        const a = Object.assign({}, appModes)
        if (mode === "normal") delete a[name]; else a[name] = mode
        set("notifications.apps", a)
    }
    function forgetApp(name) {
        if (appModes[name] !== undefined) setAppMode(name, "normal")
        let names = []
        try { names = JSON.parse(seenFile.text() || "{}").names || [] } catch (e) {}
        seenFile.setText(JSON.stringify({ names: names.filter(n => n !== name) }) + "\n")
        toast = "forgotten · it comes back with its next notification"
    }
    function appRows() {
        if (!notifApps.length) return [{ w: "info", label: "No apps yet", value: () => "they appear after their first notification" }]
        return notifApps.map(n => ({ w: "seg", id: "napp:" + n, app: n, label: n, values: ["normal", "quiet", "mute"],
                                     val: () => root.appModes[n] || "normal", pick: v => root.setAppMode(n, v) }))
    }
    // ---------- games (activity/Activity.qml keeps Shared.games) ----------
    // per game (2026-12-20): its game mode style — default = the one above; off = never for this game
    readonly property var gamePrefs: { const g = get("power.games"); return g && typeof g === "object" && !Array.isArray(g) ? g : {} }
    function setGameStyle(c, v) {
        const g = Object.assign({}, gamePrefs), o = Object.assign({}, g[c] || {})
        if (v === "default") delete o.style; else o.style = v
        if (Object.keys(o).length) g[c] = o; else delete g[c]
        set("power.games", g)
    }
    function gameRows() {
        const gs = Shared.games, ids = Object.keys(gs).sort((a, b) => String(gs[a].name || a).localeCompare(String(gs[b].name || b)))
        if (!ids.length) return [{ w: "info", label: "No games yet", value: () => "each appears the first time it opens" }]
        return ids.reduce((acc, c) => acc.concat([{ w: "seg", id: "game:" + c, label: gs[c].name || c, values: ["default", "auto", "cool", "full", "off"],
                               labels: { auto: "adapts", full: "full", off: "never" },
                               val: () => { const s = (root.gamePrefs[c] || {}).style; return ["auto", "cool", "full", "off"].indexOf(s) >= 0 ? s : "default" },
                               pick: v => root.setGameStyle(c, v) }], root.fpsRow(c)), [])
    }
    // fps limit per Steam game on Proton (backends/game-fps.py: DXVK's own limiter in the game's dxvk.conf;
    // 2026-12-20 — not MangoHud, which crashed games); Direct3D 8-11 only, from the next launch
    function fpsRow(c) {
        const appid = String((Shared.games[c] || {}).appid || (String(c).match(/^steam_app_([0-9]+)$/) || [])[1] || "")
        if (!/^[0-9]+$/.test(appid)) return []
        return [{ w: "seg", id: "fps:" + c, label: "  fps limit · Direct3D", values: [0, 30, 60, 120, 144],
                  labels: { "0": "none", "30": "30", "60": "60", "120": "120", "144": "144" },
                  val: () => Number((root.gamePrefs[c] || {}).fps) || 0,
                  pick: v => {
                      const g = Object.assign({}, root.gamePrefs), o = Object.assign({}, g[c] || {})
                      if (v) o.fps = v; else delete o.fps
                      if (Object.keys(o).length) g[c] = o; else delete g[c]
                      root.set("power.games", g)
                      Quickshell.execDetached(["python3", Sys.backends + "/game-fps.py", "set", appid, String(v)])
                      root.toast = v ? "fps limit " + v + " · from the next launch" : "no fps limit · from the next launch"
                  } }]
    }
    // ---------- held packages (upkeep/Upkeep.qml, 2026-12-20): one row each, until it is resolved ----------
    function pinRows() {
        return (Shared.pins || []).filter(p => !p.resolved).map(p => ({ w: "info", label: "Held · " + p.pkg,
            value: () => !p.pinned ? "listed, not held yet (IgnorePkg)"
                       : p.news.length ? p.news.join(", ") + " out · worth a try"
                       : "at " + String(p.installed).replace(/-\d+$/, "") + " since " + p.since + " · waiting for a fix" }))
    }
    // ---------- hub tabs ----------
    readonly property var hubTabs: ["today", "control", "system", "activity", "wifi", "bt", "sound"]
    readonly property var hubLabels: ({ today: "Today", control: "Control", system: "System", activity: "Activity", wifi: "Wi-Fi", bt: "Bluetooth", sound: "Sound" })
    function hubOrder() {   // the same rule as hub/Hub.qml: known ids in the saved order, then the rest
        const raw = get("hub.order")
        const want = Array.isArray(raw) ? raw.filter((id, i, a) => hubTabs.indexOf(id) >= 0 && a.indexOf(id) === i) : []
        return want.concat(hubTabs.filter(id => want.indexOf(id) < 0))
    }
    function hubRows() {
        const o = hubOrder()
        return o.map((id, i) => ({ w: "order", id: "hub:" + id, tab: id, label: hubLabels[id], pos: i }))
    }
    PluginsTab { id: pt; s: root }

    // ---------- formats ----------
    function mins(v) { if (!v) return "off"; const m = v / 60; return (Number.isInteger(m) ? m : m.toFixed(1)) + " min" }
    function hour(v) { return String(v).padStart(2, "0") + ":00" }

    KeyCapture { id: kc; s: root }
    readonly property QtObject keyCap: kc        // the rows read the capture state

    // desktops (2026-11-26): no battery → no battery / lid rows, and "suspend when plugged in" is simply "suspend"
    readonly property bool hasBattery: !!UPower.displayDevice && UPower.displayDevice.ready && UPower.displayDevice.isLaptopBattery

    // ---------- the sections ----------
    readonly property var sections: [
        { title: "Display", sub: "light, colour, screens", cols: [
            [{ label: "LIGHT", rows: [
                { w: "live", id: "brightness", label: "Brightness", min: 1, max: 100, step: 5, fmt: v => v + "%" },
                { w: "livetoggle", id: "night", label: "Night light" },
                { k: "display.nightlight_temp", w: "slider", step: 100, fmt: v => v + " K" },
                { k: "display.night_auto.mode", w: "seg" },
                { k: "display.night_auto.from", w: "slider", step: 1, fmt: v => root.hour(v), label: "Night light from" },
                { k: "display.night_auto.to", w: "slider", step: 1, fmt: v => root.hour(v), label: "Night light until" } ] }],
            [{ label: "SCREEN", rows: [
                { k: "display.refresh", w: "seg", labels: { auto: "auto", "60": "60 Hz", "240": "240 Hz" } },
                { w: "button", label: "Other screens", btn: "Screens…", act: () => root.show(root.sections.findIndex(x => x.title === "Screens")) },
                { k: "display.brightness", w: "seg", labels: { auto: "auto", software: "software", monitor: "monitor" }, label: "Brightness" } ] },
             { label: "LOOK", rows: [
                { w: "button", label: "Theme and wallpaper", btn: "open…", act: () => { root.hide(); Quickshell.execDetached(["quickshell", "ipc", "-c", "halo", "call", "themes", "toggle", "x"]) } },
                { k: "ui.size", w: "seg", label: "HALO's size next to apps", labels: { "1": "100%", "1.1": "110%", "1.2": "120%", "1.3": "130%", auto: "auto" } },
                // 2026-12-24: it did nothing (nothing read it) — now HALO's text (Theme.t) and the apps' (GTK's
                // text-scaling-factor), like Windows' Text size: the words bigger, the rest as it is
                { k: "display.cursor_size", w: "seg", label: "Pointer size", values: [16, 20, 24, 32], labels: { "16": "small", "20": "20", "24": "24", "32": "large" } },
                { k: "ui.text_scale", w: "seg", label: "Text size · HALO and apps", values: [1, 1.1, 1.2, 1.3], labels: { "1": "100%", "1.1": "110%", "1.2": "120%", "1.3": "130%" } },
                { k: "ui.contrast", w: "seg" },
                { k: "ui.reduce_motion", w: "toggle" },
                { k: "ui.lite", w: "toggle", label: "Lite mode" } ] }] ] },
        // 2026-12-24, the user: lots of options for a second / external screen. hyprland.lua (apply_external) does
        // them; each screen keeps its own by its model (display.screens), the same on any port.
        { title: "Screens", sub: root.mons.length ? root.mons.map(m => root.monName(m)).join(" · ") : "a second screen, when there is one", cols: [
            [{ label: "WHEN ONE IS CONNECTED", rows: [
                { k: "display.external", w: "seg", label: "Use it to", values: ["extend", "mirror", "external", "laptop"],
                  labels: { extend: "extend", mirror: "mirror", external: "only it", laptop: "only laptop" } },
                { k: "display.ext_position", w: "seg", label: "Where it is", values: ["left", "right", "above", "below"] },
                { k: "display.ext_align", w: "seg", label: "Lined up", values: ["start", "center"], labels: { start: "at the edge", center: "centred" } },
                { k: "display.ext_workspaces", w: "seg", label: "Workspaces on it", values: ["6-10", "none"], labels: { "6-10": "6–10", none: "none" } },
                { k: "display.lid_external", w: "seg", label: "Lid closed", values: ["off", "on"], labels: { off: "work on it", on: "keep both on" } },
                { k: "display.ext_sound", w: "seg", label: "Sound when it connects", values: ["on", "off"] } ] },
             { label: "ON THE OTHER SCREENS", rows: [
                { k: "display.ext_bar", w: "seg", label: "Bar", values: ["on", "off"], labels: { on: "there too", off: "laptop only" } },
                { k: "display.notify_on", w: "seg", label: "Notifications", values: ["focused", "laptop", "external"], labels: { focused: "where I am", laptop: "laptop", external: "external" } } ] }]
            .concat(root.lap ? [{ label: "THIS LAPTOP · " + root.lap.name, rows: root.scaleRows(root.lap, true) }] : []),
            root.screenGroups() ] },
        { title: "Windows", sub: "how tiles look and move", cols: [
            [{ label: "LAYOUT", rows: [
                { k: "hypr.general.gaps_in", w: "slider", fmt: v => v + " px", label: "Gaps between windows" },
                { k: "hypr.general.gaps_out", w: "slider", fmt: v => v + " px", label: "Gaps to the screen edge" },
                { k: "hypr.general.border_size", w: "slider", fmt: v => v + " px" },
                { k: "hypr.decoration.rounding", w: "slider", fmt: v => v + " px" } ] },
             { label: "TRANSPARENCY", rows: [
                { k: "hypr.decoration.active_opacity", w: "slider", step: 0.05, fmt: v => Math.round(v * 100) + "%", label: "Focused window" },
                { k: "hypr.decoration.inactive_opacity", w: "slider", step: 0.05, fmt: v => Math.round(v * 100) + "%", label: "Other windows" },
                { k: "hypr.decoration.blur.enabled", w: "toggle" },
                { k: "hypr.decoration.blur.size", w: "slider", fmt: v => String(v), label: "Blur strength" } ] }],
            [{ label: "EFFECTS", rows: [
                { k: "hypr.animations.enabled", w: "toggle" },
                { k: "hypr.decoration.shadow.enabled", w: "toggle" } ] }] ] },
        { title: "Input", sub: "keyboard, pointer, touchpad", cols: [
            [{ label: "KEYBOARD", rows: [
                { k: "hypr.input.kb_layout", w: "text", label: "Layout" },
                { k: "hypr.input.kb_options", w: "text", label: "XKB options" },
                { k: "input.caps", w: "seg" },
                { k: "hypr.input.repeat_delay", w: "slider", step: 50, fmt: v => v + " ms" },
                { k: "hypr.input.repeat_rate", w: "slider", fmt: v => v + " /s" },
                { k: "hypr.input.numlock_by_default", w: "toggle" } ] }],
            [{ label: "POINTER", rows: [
                { k: "hypr.input.sensitivity", w: "slider", step: 0.1, fmt: v => (v > 0 ? "+" : "") + Number(v).toFixed(1) },
                { k: "hypr.input.scroll_factor", w: "slider", step: 0.25, fmt: v => "×" + v },
                { k: "hypr.input.follow_mouse", w: "seg", values: [1, 0], labels: { "1": "follows", "0": "click" }, label: "Focus" } ] },
             { label: "TOUCHPAD", rows: [
                { k: "hypr.input.touchpad.tap_to_click", w: "toggle" },
                { k: "hypr.input.touchpad.natural_scroll", w: "toggle" },
                { k: "hypr.input.touchpad.disable_while_typing", w: "toggle" },
                { k: "gestures.swipe", w: "toggle" },
                { k: "gestures.fingers", w: "seg", labels: { "3": "3 fingers", "4": "4 fingers" } },
                { k: "hypr.gestures.workspace_swipe_invert", w: "toggle" } ] }] ] },
        { title: "Power", sub: root.hasBattery ? "idle, battery, lid" : "idle and power", cols: [
            [{ label: "WHEN IDLE", timeline: true, rows: [
                { k: "idle.screensaver", w: "slider", max: 1800, step: 30, fmt: v => root.mins(v), label: "Screensaver after" },
                { k: "idle.dim", w: "slider", max: 1800, step: 30, fmt: v => root.mins(v), label: "Dim after" },
                { k: "idle.lock", w: "slider", max: 3600, step: 30, fmt: v => root.mins(v), label: "Lock after" },
                { k: "idle.screen_off", w: "slider", max: 3600, step: 60, fmt: v => root.mins(v), label: "Screen off after" },
                { k: "idle.suspend", w: "slider", max: 7200, step: 60, fmt: v => root.mins(v), label: "Suspend after" },
                { k: "idle.suspend_on_ac", w: "toggle", label: root.hasBattery ? undefined : "Suspend when idle" },
                { k: "idle.music", w: "toggle", label: "Stay awake while music plays" } ] },
             { label: "PROFILE", rows: [
                { w: "liveseg", id: "profile", label: "Power profile", values: ["power-saver", "balanced", "performance"], labels: { "power-saver": "saver", balanced: "balanced", performance: "performance" } },
                { w: "info", label: "Automatic", value: () => root.hasBattery ? "battery → saver · AC → balanced" : "game mode → adapts" } ] }],
            (root.hasBattery ? [{ label: "BATTERY", rows: [
                { k: "battery.warn", w: "slider", fmt: v => v + "%" },
                { k: "battery.critical", w: "slider", fmt: v => v + "%" },
                { k: "battery.suspend", w: "seg", values: [0, 5, 3], labels: { "0": "never", "5": "5%", "3": "3%" } } ] },
             { label: "LID", rows: [
                { k: "power.lid_battery", w: "seg", label: "Closed on battery" },
                { k: "power.lid_ac", w: "seg", label: "Closed plugged in" } ] }] : []) ] },
        // 2026-12-20: its own section (it outgrew Power): how game mode behaves, and each game seen
        { title: "Games", sub: "game mode and each game", cols: [
            // game mode adapts the profile, the fans and the CPU's speed to the game, under these limits
            // (backends/game-governor.py); 2026-12-17: light games heated the OMEN as much as heavy ones
            [{ label: "GAME MODE", rows: [
                { k: "power.game_style", w: "seg", label: "Style", values: ["auto", "cool", "full"], labels: { auto: "adapts", cool: "cool", full: "full power" } },
                { k: "power.game_sched", w: "seg", label: "CPU scheduler", values: ["lavd", "off"], labels: { lavd: "for games", off: "kernel's" } },
                { k: "power.game_fans", w: "seg", label: "Fans", values: ["adaptive", "quiet", "max"], labels: { adaptive: "as needed", quiet: "quiet", max: "always full" } },
                { k: "power.game_cpu_temp", w: "seg", label: "CPU limit", values: [80, 85, 90, 95], labels: { "80": "80°", "85": "85°", "90": "90°", "95": "95°" } },
                { k: "power.game_gpu_temp", w: "seg", label: "GPU limit", values: [75, 80, 83, 87], labels: { "75": "75°", "80": "80°", "83": "83°", "87": "87°" } },
                { k: "power.game_cpu_ceiling", w: "seg", label: "CPU speed at most", values: [100, 90, 80, 70], labels: { "100": "100%", "90": "90%", "80": "80%", "70": "70%" } },
                { w: "info", label: "Right now", value: () => root.govLine() } ] },
             { label: "GRAPHICS CARD", rows: [
                { w: "info", label: "Dynamic Boost", value: () => root.boost } ] }],
            // game mode by itself (activity/Activity.qml), the games seen with their own style and fps limit
            [{ label: "GAMES", rows: [
                { k: "power.game_auto", w: "toggle", label: "Game mode on its own" },
                { w: "info", label: "Each game below", value: () => "its own style, or never game mode" } ].concat(root.gameRows()) }] ] },
        { title: "Notifications", sub: "what reaches you, and when", cols: [
            [{ label: "SHOWING", rows: [
                { w: "livetoggle", id: "dnd", label: "Do not disturb" },
                { k: "notifications.timeout", w: "slider", fmt: v => v + " s" },
                { k: "notifications.timeout_low", w: "slider", fmt: v => v + " s" },
                { k: "notifications.dnd_fullscreen", w: "toggle", label: "Quiet while fullscreen" },
                { k: "notifications.corner", w: "seg", label: "Corner",
                  labels: { "top-left": "↖", "top-right": "↗", "bottom-left": "↙", "bottom-right": "↘" } } ] },
             { label: "QUIET HOURS", rows: [
                { k: "notifications.quiet.enabled", w: "toggle" },
                { k: "notifications.quiet.from", w: "slider", step: 1, fmt: v => root.hour(v) },
                { k: "notifications.quiet.to", w: "slider", step: 1, fmt: v => root.hour(v) } ] }],
            [{ label: "SOUNDS", rows: [
                { k: "sounds.enabled", w: "toggle" },
                { k: "sounds.volume", w: "slider", step: 5, fmt: v => v + "%" },
                { k: "sounds.notify", w: "toggle", label: "Notifications and alerts" },
                { k: "sounds.modes", w: "toggle", label: "Modes" },
                { k: "sounds.devices", w: "toggle", label: "Volume and devices" },
                { k: "sounds.lock", w: "toggle", label: "Lock and unlock" },
                { k: "sounds.welcome", w: "toggle", label: "Welcome screen" },
                { k: "sounds.ui", w: "toggle", label: "Hover and select" } ] },
             { label: "APPS", rows: root.appRows() }] ] },
        { title: "Bar & desktop", sub: "what is always there", cols: [
            [{ label: "BAR", rows: [
                { k: "bar.position", w: "seg", label: "Position" },
                { k: "bar.style", w: "seg", label: "Style" },
                { k: "bar.autohide", w: "toggle", label: "Hide over tiled windows" },
                { k: "bar.clock24", w: "seg", values: [false, true], labels: { "false": "12 h", "true": "24 h" } } ] },
             { label: "BAR MODULES", rows: root.modRows() }],
            [{ label: "WORKSPACES", rows: [
                { k: "workspaces.shown", w: "slider", step: 1, fmt: v => String(v), label: "Always shown" },
                { k: "workspaces.style", w: "seg", label: "Look" },
                { k: "workspaces.names", w: "text", label: "Names (comma-separated)" } ] },
             { label: "STARTUP", rows: [
                { k: "startup.welcome", w: "toggle", label: "Welcome screen" },
                { k: "startup.restore", w: "seg" },
                { k: "ui.hub", w: "toggle" } ] },
             { label: "DESKTOP", rows: [
                { k: "desktop.enabled", w: "toggle", label: "Desktop widgets" },
                { k: "desktop.notes", w: "toggle" },
                { k: "shelf.downloads", w: "toggle" },
                { k: "shelf.sort_downloads", w: "toggle" },
                { k: "shelf.old_downloads", w: "seg", labels: { "0": "never", "30": "30 days", "60": "60 days", "90": "90 days" } } ] },
             { label: "HUB", rows: [
                { k: "hub.default", w: "seg", values: root.hubTabs, labels: { today: "today", control: "control", system: "system", activity: "activity", wifi: "wi-fi", bt: "bt", sound: "sound" }, label: "Clock opens" } ].concat(root.hubRows()) }] ] },
        { title: "Apps", sub: "defaults, capture, clipboard", cols: [
            [{ label: "DEFAULT APPS", rows: [
                { k: "apps.terminal", w: "text", label: "Terminal" },
                { k: "apps.browser", w: "text", label: "Browser" },
                { k: "apps.files", w: "text", label: "Files" },
                { k: "apps.editor", w: "text", label: "Editor" } ] },
             { label: "CLIPBOARD", rows: [
                { k: "clipboard.max", w: "slider", step: 50, fmt: v => String(v) },
                { k: "clipboard.clear_on_lock", w: "toggle" },
                { k: "privacy.clipguard", w: "toggle" },
                { k: "privacy.clipguard_secs", w: "slider", step: 5, fmt: v => v + " s", label: "Forget them after" } ] },
             { label: "USB DRIVES", rows: [
                { k: "usb.automount", w: "toggle", label: "Mount by themselves" } ] }],
            [{ label: "CAPTURE", rows: [
                { k: "capture.dir", w: "text" },
                { k: "capture.autosave", w: "toggle" },
                { k: "capture.rec_dir", w: "text" },
                { k: "capture.rec_audio", w: "seg" },
                { k: "capture.rec_fps", w: "seg", labels: { "30": "30 fps", "60": "60 fps" } },
                { k: "privacy.share_mode", w: "toggle", label: "Screen-share mode" } ] },
             { label: "LOFI MODE", rows: [
                { k: "lofi.stream", w: "text", label: "Music (link or Spotify)" } ] }] ] },
        { title: "Region", sub: "dates, calendars, weather", cols: [
            [{ label: "DATES", rows: [
                { k: "region.date", w: "seg", labels: { iso: "2026-11-24", dmy: "24/11/2026", mdy: "11/24/2026" } },
                { k: "region.week_start", w: "seg", labels: { "1": "monday", "0": "sunday" } },
                { k: "region.tz_auto", w: "toggle", label: "Check the time zone at login" },
                { k: "region.remind", w: "seg", label: "Remind me of events", labels: { "0": "off", "5": "5 min", "10": "10 min", "15": "15 min", "30": "30 min" } } ] },
             { label: "CALENDARS", rows: root.calRows() }],
            [{ label: "WEATHER", rows: [
                { k: "weather.city", w: "text", label: "City (empty = by IP)" },
                { k: "weather.units", w: "seg", labels: { c: "°C", f: "°F" } } ] }] ] },
        { title: "System", sub: "this computer and the shell", cols: [
            [{ label: "THIS COMPUTER", rows: [
                { w: "info", label: "System", value: () => root.info.os || "…" },
                { w: "info", label: "Kernel", value: () => root.info.kernel || "…" },
                { w: "info", label: "Hyprland", value: () => String(root.info.hyprland || "…").replace(/^v/, "") },
                { w: "info", label: "Memory", value: () => root.info.mem ? root.gb(root.info.mem.total) + " GB" : "…" },
                { w: "info", label: "Disk", value: () => root.info.disk ? root.gb(root.info.disk.total - root.info.disk.used) + " G free" : "…" } ] },
             { label: "HEALTH", rows: [
                { w: "info", label: "Services", value: () => !root.health ? "…" : root.health.failed.length ? root.health.failed.join(" · ") + " failed" : root.health.services + " running ✓" },
                { w: "info", label: "Config", value: () => !root.health ? "…" : (root.health.settings_errors.length + root.health.qml_errors.length + root.health.hypr_errors.length) ? "errors · halo doctor" : "no errors" },
                { k: "dev.live_reload", w: "toggle", label: "Reload on .qml save" },
                { w: "button", label: "Shell", btn: "restart", act: () => root.ask("Restart the HALO shell? Open panels close.", () => Quickshell.execDetached(["quickshell", "ipc", "-c", "halo", "call", "halo", "reload"])) } ] }],
            [{ label: "SOFTWARE", rows: [
                { w: "info", label: "Packages", value: () => String(root.info.packages || "…") },
                { w: "button", label: "Updates", btn: "", btnFn: () => root.updates === null ? "checking…" : root.updates.repo < 0 ? "update…" : ((root.updates.repo || 0) + (root.updates.aur || 0)) + " · update…",
                  act: () => { root.hide(); Quickshell.execDetached([Sys.hyprScripts + "/app.sh", "run", "--hold", Sys.home + "/.local/bin/rice", "update"]) } } ].concat(root.pinRows()) },
             { label: "LOCK SCREEN", rows: [
                { k: "lock.engine", w: "seg", values: ["halo", "hyprlock"], labels: { halo: "halo", hyprlock: "hyprlock" }, label: "Lock screen" },
                { k: "lock.text", w: "text", label: "Prompt (10 characters)" },
                { k: "lock.show_user", w: "toggle", label: "Show the user name" } ] },
             { label: "BACKUP", rows: [
                { w: "button", label: "Export settings", btn: "export", act: () => { Quickshell.execDetached(["bash", root.backend, "export"]); root.toast = "exported · ~/Documents" } },
                { w: "button", label: "Import settings", btn: "import…", act: () => Quickshell.execDetached(["bash", root.backend, "import"]) },
                { w: "button", label: "Reset everything", btn: "reset…", danger: true, act: () => root.ask("Reset every setting to the HALO defaults? Your export stays.", () => Quickshell.execDetached(["bash", root.backend, "reset-all"])) } ] }] ] },
        { title: "Keys", sub: "every shortcut, your way", keys: true, cols: kc.keyCols },
        { title: "Plugins", sub: "install, switch, set up", cols: pt.plugCols() }
    ]
    readonly property var cur: sections[sec]
    // the section list's row pitch (mockup px): 40, tighter once plugin sections would reach the footer (2026-12-03)
    readonly property real navStep: Math.min(40, 580 / Math.max(1, sections.length))
    // the rows of this section in key order (column 1 then column 2)
    readonly property var flat: { const out = []; for (const col of cur.cols) for (const g of col) for (const r of g.rows) out.push(r); return out }
    property string toast: ""
    // rows are compared by key: QML hands out copies of the arrays, so object identity doesn't hold
    function rid(r) { return r ? (r.k || r.id || r.label) : "" }
    function ask(text, run) { confirmQ = { text: text, run: run } }

    // a row's facts (schema + overrides)
    function meta(r) {
        const s = r.k ? (schema[r.k] || {}) : {}
        const values = r.values || (Array.isArray(s.enum) ? s.enum : Array.isArray(s.values) ? s.values : null)
        return { label: r.label || s.desc || s.label || r.k, min: r.min !== undefined ? r.min : (s.min !== undefined ? s.min : 0), max: r.max !== undefined ? r.max : (s.max !== undefined ? s.max : 100),
                 step: r.step || s.step || (s.type === "number" ? 0.1 : 1), values: values }
    }
    function value(r) {
        if (r.val) return r.val()
        if (r.w === "order") return r.pos + 1
        if (r.w === "live") return brightness
        if (r.w === "livetoggle") return r.id === "night" ? night : dnd
        if (r.w === "liveseg") return profile
        if (r.w === "key") return r.keys
        if (r.w === "cal") return r.on
        if (r.w === "module") return modOn(r.mod)
        return r.k ? get(r.k) : undefined
    }
    function change(r, dir) {   // ← → on a row
        const m = meta(r), v = value(r)
        if (r.w === "slider" || r.w === "live") {
            const nv = Math.max(m.min, Math.min(m.max, Math.round(((Number(v) || 0) + dir * m.step) / m.step) * m.step))
            const fixed = Number(nv.toFixed(3))
            if (r.w === "live") { brightness = fixed; brightT.restart() } else set(r.k, fixed)
        } else if (r.w === "seg" || r.w === "liveseg") {
            const vals = m.values || []
            if (!vals.length) return
            const i = vals.findIndex(x => String(x) === String(v))
            const nv = vals[Math.max(0, Math.min(vals.length - 1, (i < 0 ? 0 : i) + dir))]
            pickSeg(r, nv)
        } else if (r.w === "toggle" || r.w === "livetoggle" || r.w === "cal" || r.w === "module") press(r)
    }
    function pickSeg(r, nv) {
        if (r.pick) r.pick(nv)
        else if (r.w === "liveseg") { profile = nv; Quickshell.execDetached(["bash", backend, "profile", nv]) }
        else set(r.k, nv)
    }
    function press(r) {
        if (r.flip) r.flip()
        else if (r.w === "toggle") set(r.k, !get(r.k))
        else if (r.w === "module") toggleMod(r)
        else if (r.w === "cal") calRun(["toggle", r.cid], r.on ? "hidden" : "shown")
        else if (r.w === "livetoggle") {
            if (r.id === "night") { night = !night; Quickshell.execDetached(["bash", backend, "nightlight", "toggle"]) }
            else Quickshell.execDetached(["quickshell", "ipc", "-c", "halo", "call", "notif", "toggleDnd"])
        }
        else if (r.w === "button" && r.act) r.act()
        else if (r.w === "text") editing = true
        else if (r.w === "key") kc.startCapture(r)
    }

    // what the rows (SettingRow.qml) and the tabs' logic (PluginsTab, KeyCapture) call back (2026-12-03)
    function reloadCfg() { cfgFile.reload() }
    function setBrightness(v) { brightness = v; brightT.restart() }
    function focusKeys() { keys.forceActiveFocus() }
    function showRow(item) { flick.show(item) }

    Ambient { id: amb; running: root.open; fps: 10 }

    PanelWindow {
        id: win
        FitProbe { name: "settings"; window: win }   // halo fit (tools/test-screens.sh)
        visible: root.open || stage.opacity > 0
        screen: root.scr
        WlrLayershell.namespace: "settings-menu"
        Cover { name: "settings-menu"; on: root.open }   // the desktop steps back meanwhile (2026-12-16)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore   // full screen, over the bar (2026-11-25, the user's call)
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        // 2026-12-24: the mockup (1440×900) fits whichever side is tighter (a 21:9 screen); on a portrait screen
        // the frame turns to 900×1440: the panel is tall and a section's columns stack (the Flow below)
        readonly property bool portrait: width < height * 1.15
        readonly property real u: portrait ? Math.min(width / 900, height / 1440) : Math.min(height / 900, width / 1440)
        function px(v) { return v * u }
        function py(v) { return v * u }   // mockup y (the bar strip is empty backdrop now)

        Item {
            id: stage
            anchors.fill: parent
            opacity: root.open ? 1 : 0
            // closing: the content leaves first (Enter's exit, .3 s), the veil follows a beat later (2026-11-25)
            Behavior on opacity { NumberAnimation { duration: root.open ? 200 : 380; easing.type: root.open ? Easing.Linear : Easing.InQuad } }
            Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.ink, 0.55) }
            MouseArea { anchors.fill: parent; onClicked: root.hide() }
            // the content, revealed by Enter on every open (2026-11-25); the veil, glow and grain above just fade
            Item {
                id: content
                // 2026-12-24: the mockup stage, centred — on a 21:9 screen it hugged the left and left a third empty
                width: win.px(win.portrait ? 900 : 1440); height: win.px(win.portrait ? 1440 : 900); anchors.centerIn: parent

                Rectangle {
                    id: panel
                    x: win.px(win.portrait ? 32 : 64); y: win.py(win.portrait ? 48 : 72); width: parent.width - 2 * x; height: win.py(win.portrait ? 1392 : 860) - y
                    color: Qt.alpha(Theme.night, 0.97); border.width: 1; border.color: Theme.panelBorder
                    clip: true
                    MouseArea { anchors.fill: parent }   // clicks inside don't close
                    Glow { x: parent.width * 0.6 - width / 2; y: parent.height * 0.75 - height / 2; width: parent.width; color: Theme.peri; strength: 0.08; falloff: 1 }
                    Grain { anchors.fill: parent; t: amb.t; strength: 0.1 }

                    // ---------- nav ----------
                    Rectangle { x: win.px(270); width: 1; height: parent.height; color: Theme.hairline }
                    Text { x: win.px(27); y: win.px(28); text: "[go]"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(20); font.letterSpacing: -win.px(20) * 0.04; color: Theme.glow }
                    Text { x: win.px(26); y: win.px(47); text: "SETTINGS"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(46); font.letterSpacing: -win.px(46) * 0.06; color: Theme.glow }
                    Rectangle {   // gliding selection
                        x: win.px(17); y: win.px(118) + root.sec * win.px(root.navStep); width: win.px(236); height: win.px(root.navStep + 1)
                        color: Qt.alpha(Theme.peri, 0.14); border.width: 1; border.color: root.inRows ? Qt.alpha(Theme.lilac, 0.5) : Theme.lilac
                        Behavior on y { NumberAnimation { duration: Theme.durGlide; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
                    }
                    Repeater {
                        model: root.sections
                        Item {
                            id: nv
                            required property var modelData
                            required property int index
                            x: win.px(17); y: win.px(118) + index * win.px(root.navStep); width: win.px(236); height: win.px(root.navStep + 1)
                            Text { x: win.px(10); anchors.verticalCenter: parent.verticalCenter; text: String(nv.index + 1).padStart(2, "0"); font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted }
                            Text { x: win.px(38); anchors.verticalCenter: parent.verticalCenter; text: nv.modelData.title; font.family: Theme.display; font.weight: root.sec === nv.index ? Font.Bold : Font.Normal; font.pixelSize: win.px(16); font.letterSpacing: -win.px(16) * 0.03; color: Theme.glow }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.sec = nv.index; root.inRows = false; root.row = 0; keys.forceActiveFocus() } }
                        }
                    }
                    Column {
                        x: win.px(27); y: win.portrait ? parent.height - height - win.px(28) : win.px(720)
                        Text { text: "~/.config/hypr/settings.json"; font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.5; color: Theme.muted }
                        Text { text: "every change applies at once"; font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.5; color: Theme.muted }
                        Text { text: "↑ ↓ sections · tab in · esc"; font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.5; color: Theme.muted }
                    }

                    // ---------- the section ----------
                    Row {
                        id: secHead
                        x: win.px(318); y: win.px(22)
                        spacing: win.px(16)
                        Text { id: secT; text: root.cur.title; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(64); font.letterSpacing: -win.px(64) * 0.055; color: Theme.glow }
                        Text { anchors.baseline: secT.baseline; text: root.cur.sub; font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(24); color: Theme.soft }
                    }
                    // a new section comes in like a hub tab, shorter (2026-12-16, the motion review: it swapped in a frame
                    // while the nav glided); the headline leads, the rows follow a beat later
                    Enter { id: headIn; target: secHead; duration: 420; spread: 0; rise: Theme.s(8); blur: Theme.s(5) }
                    Enter { id: rowsIn; target: flick; duration: 480; spread: 0.25; rise: Theme.s(10); blur: Theme.s(5) }
                    Flickable {   // scrolls when a section is taller than the panel (Keys); follows the chosen row
                        id: flick
                        x: win.px(306); y: win.px(108)
                        width: parent.width - x - win.px(16); height: parent.height - y - win.py(44)
                        contentWidth: secRow.width; contentHeight: secRow.height
                        clip: true; boundsBehavior: Flickable.StopAtBounds
                        interactive: contentHeight > height
                        Behavior on contentY { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
                        function show(item) {
                            const p = item.mapToItem(flick.contentItem, 0, 0), pad = win.px(48)
                            const top = p.y - pad, bottom = p.y + item.height + pad
                            if (top < contentY) contentY = Math.max(0, top)
                            else if (bottom > contentY + height) contentY = Math.min(Math.max(0, contentHeight - height), bottom - height)
                        }
                    Flow {   // a Flow (2026-12-24): side by side when they fit, one under the other on a narrow panel
                        id: secRow
                        width: flick.width
                        spacing: win.px(36)
                        Repeater {
                            model: root.cur.cols
                            Column {
                                id: col
                                required property var modelData
                                required property int index
                                width: win.portrait ? flick.width : win.px(464)   // one column the panel's width
                                spacing: win.px(14)
                                Repeater {
                                    model: col.modelData
                                    Column {
                                        id: grp
                                        required property var modelData
                                        width: col.width
                                        Item {
                                            width: parent.width; height: win.px(40)
                                            Rectangle { y: win.px(8); width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.22) }
                                            Rectangle { x: win.px(12); width: 1; height: win.px(18); color: Qt.alpha(Theme.glow, 0.3) }
                                            Text { x: win.px(12); y: win.px(20); text: grp.modelData.label; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.soft }
                                        }
                                        IdleTimeline { s: root; u: win.u; visible: !!grp.modelData.timeline; x: win.px(12); width: parent.width - win.px(24) }
                                        Repeater {
                                            model: grp.modelData.rows
                                            SettingRow { required property var modelData; s: root; u: win.u; r: modelData; x: win.px(12); width: grp.width - win.px(24) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: win.px(30); anchors.bottom: parent.bottom; anchors.bottomMargin: win.px(18)
                        text: kc.capture ? (root.toast ? root.toast + " · " : "") + "press the new keys · esc cancel · ⌫ default · del off"
                            : root.toast || (root.inRows ? (root.cur.keys ? "↑ ↓ rows · ⏎ new keys · esc back"
                                : root.flat[root.row] && root.flat[root.row].w === "module" ? "↑ ↓ rows · ⏎ show / hide" + (root.flat[root.row].zone ? " · shift ↑ ↓ move" : "") + " · esc back"
                                : root.flat[root.row] && root.flat[root.row].w === "order" ? "↑ ↓ rows · shift ↑ ↓ move · esc back"
                                : root.flat[root.row] && root.flat[root.row].app !== undefined ? "↑ ↓ rows · ← → normal / quiet / mute · del forget · esc back"
                                : root.flat[root.row] && root.flat[root.row].w === "cal" ? "↑ ↓ rows · ⏎ show / hide" + (root.flat[root.row].cid !== "local" ? " · del remove" : "") + " · esc back"
                                : "↑ ↓ rows · ← → change · ⏎ toggle / edit · esc back") : "")
                        font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.muted
                    }

                    // confirmation
                    Rectangle {
                        visible: !!root.confirmQ
                        x: win.px(270); width: parent.width - x; height: win.px(52); anchors.bottom: parent.bottom
                        color: Theme.glow
                        Text { x: win.px(28); anchors.verticalCenter: parent.verticalCenter; text: root.confirmQ ? root.confirmQ.text : ""; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(15); font.letterSpacing: -win.px(15) * 0.03; color: Theme.ink }
                        Row {
                            anchors.right: parent.right; anchors.rightMargin: win.px(28); anchors.verticalCenter: parent.verticalCenter
                            spacing: win.px(6)
                            Rectangle { width: win.px(70); height: win.px(30); color: Theme.ink
                                Text { anchors.centerIn: parent; text: "⏎ yes"; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.glow }
                                MouseArea { anchors.fill: parent; onClicked: { const q = root.confirmQ; root.confirmQ = null; q.run() } } }
                            Rectangle { width: win.px(80); height: win.px(30); color: "transparent"; border.width: 1; border.color: Theme.ink
                                Text { anchors.centerIn: parent; text: "esc keep"; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.ink }
                                MouseArea { anchors.fill: parent; onClicked: root.confirmQ = null } }
                        }
                    }
                }
            }
            Enter { target: content; when: root.open }
        }

        FocusScope {
            id: keys
            anchors.fill: parent
            z: -1
            Keys.onPressed: (e) => {
                const k = e.key, n = root.flat.length
                if (kc.capture) { kc.captureKey(e); e.accepted = true; return }
                if (root.confirmQ) {
                    if (k === Qt.Key_Return || k === Qt.Key_Enter) { const q = root.confirmQ; root.confirmQ = null; q.run() }
                    else if (k === Qt.Key_Escape) root.confirmQ = null
                    e.accepted = true; return
                }
                if (!root.inRows) {
                    if (k === Qt.Key_Escape) root.hide()
                    else if (k === Qt.Key_Down) root.sec = (root.sec + 1) % root.sections.length
                    else if (k === Qt.Key_Up) root.sec = (root.sec + root.sections.length - 1) % root.sections.length
                    else if (k >= Qt.Key_1 && k <= Qt.Key_9) root.sec = k - Qt.Key_1
                    else if (k === Qt.Key_0 && root.sections.length > 9) root.sec = 9
                    else if (k === Qt.Key_Minus && root.sections.length > 10) root.sec = 10
                    else if (k === Qt.Key_Tab || k === Qt.Key_Right || k === Qt.Key_Return || k === Qt.Key_Enter) { root.inRows = true; root.row = 0 }
                    else return
                } else {
                    const r = root.flat[root.row]
                    if ((e.modifiers & Qt.ShiftModifier) && r && (r.w === "module" || r.w === "order") && (k === Qt.Key_Up || k === Qt.Key_Down)) {
                        const d = k === Qt.Key_Up ? -1 : 1
                        if (root.moveRow(r, d)) root.row += d
                    }
                    else if (k === Qt.Key_Escape || k === Qt.Key_Backtab) root.inRows = false
                    else if (k === Qt.Key_Down || k === Qt.Key_Tab) root.row = Math.min(n - 1, root.row + 1)
                    else if (k === Qt.Key_Up) { if (root.row === 0) root.inRows = false; else root.row-- }
                    else if (k === Qt.Key_Right) root.change(r, 1)
                    else if (k === Qt.Key_Left) root.change(r, -1)
                    else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) root.press(r)
                    else if (k === Qt.Key_Delete && r && r.app !== undefined) root.forgetApp(r.app)
                    else if (k === Qt.Key_Delete && r && r.plug !== undefined) pt.uninstallPlug(r)
                    else if (k === Qt.Key_Delete && r && r.w === "cal" && r.cid !== "local")
                        root.ask("Remove the calendar " + r.label + "?", () => root.calRun(["remove-url", r.cid], "removed"))
                    else return
                }
                e.accepted = true
            }
        }
        Connections { target: root; function onSecChanged() { kc.endCapture(); root.row = 0; root.toast = ""; flick.contentY = 0; if (root.open) { headIn.play(); rowsIn.play() } } }
    }

}
