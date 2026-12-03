// Settings (2026-11-24): SUPER+I, mockup 15 / 15b / 15c (Settings.dc.html; mockup px 1440×900, y from the
// screen top). Behaviour ported from the old settings-menu (View.qml): the options live in
// ~/.config/hypr/settings.json, defaults and labels come from settings.schema.json, every change is written at
// once and applied by waybar/scripts/settings-backend.sh `apply hypr|idle|night|apps|power|clip|weather`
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
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.UPower
import "../common"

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
        bindsFile.reload(); calsP.running = true; Plugins.rescan()
        open = true
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function hide() { if (!open) return; endCapture(); open = false }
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
            const n = parseInt(section)
            const i = !isNaN(n) && String(n) === section.trim() ? n - 1
                    : root.sections.findIndex(s => s.title.toLowerCase().startsWith(section.toLowerCase()))
            root.show(Math.max(0, Math.min(root.sections.length - 1, i)))
        }
    }

    // ---------- settings.json + schema ----------
    readonly property string backend: Sys.scripts + "/settings-backend.sh"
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
        return path.startsWith("hypr.") || path.startsWith("gestures.") || path === "display.refresh" || path === "display.external" || path === "ui.reduce_motion" || path === "ui.lite" ? "hypr"
             : path.startsWith("keys.") ? "keys"
             : path.startsWith("idle.") ? "idle"
             : path === "display.nightlight_temp" || path.startsWith("display.night_auto") ? "night"
             : path.startsWith("apps.") ? "apps"
             : path.startsWith("power.lid") ? "power"
             : path === "clipboard.max" ? "clip"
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
    Timer { id: brightT; interval: 60; onTriggered: Quickshell.execDetached(["bash", root.backend, "brightness", String(root.brightness)]) }
    property var info: ({})
    property var updates: null
    property var health: null
    Proc { part: "settings"; id: infoP; command: ["bash", root.backend, "info"]; stdout: StdioCollector { onStreamFinished: { try { root.info = JSON.parse(text) } catch (e) { infoP.bad(e, text) } if (!updP.running && root.updates === null) updP.running = true } } }
    Proc { part: "settings"; id: updP; command: ["bash", root.backend, "updates"]; stdout: StdioCollector { onStreamFinished: { try { root.updates = JSON.parse(text) } catch (e) { root.updates = {} } } } }
    Proc { part: "settings"; id: docP; command: [Sys.hyprScripts + "/rice-doctor.sh", "json"]; stdout: StdioCollector { onStreamFinished: { try { root.health = JSON.parse(text) } catch (e) { docP.bad(e, text) } } } }
    // ---------- calendars ----------
    readonly property string agenda: Sys.scripts + "/agenda-backend.py"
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
    // ---------- hub tabs ----------
    readonly property var hubTabs: ["today", "control", "system", "wifi", "bt", "sound"]
    readonly property var hubLabels: ({ today: "Today", control: "Control", system: "System", wifi: "Wi-Fi", bt: "Bluetooth", sound: "Sound" })
    function hubOrder() {   // the same rule as hub/Hub.qml: known ids in the saved order, then the rest
        const raw = get("hub.order")
        const want = Array.isArray(raw) ? raw.filter((id, i, a) => hubTabs.indexOf(id) >= 0 && a.indexOf(id) === i) : []
        return want.concat(hubTabs.filter(id => want.indexOf(id) < 0))
    }
    function hubRows() {
        const o = hubOrder()
        return o.map((id, i) => ({ w: "order", id: "hub:" + id, tab: id, label: hubLabels[id], pos: i }))
    }
    // ---------- Plugins (2026-12-03, v2): installed ones on / off, HALO's not installed, broken folders ----------
    // On / off = settings plugins.off (+ plugins.py sync: Hyprland's keys and rules follow); install / uninstall
    // run plugins.py (a link to halo/plugins/ID; uninstalling forgets its settings and its place in the bar).
    // Del on an installed one uninstalls it (asks); your own plugins aren't deleted from here.
    function plugOn(id) { return (get("plugins.off") || []).indexOf(id) < 0 }
    function flipPlug(id) {
        const off = (get("plugins.off") || []).filter(x => x !== id)
        set("plugins.off", plugOn(id) ? off.concat([id]) : off)
        plugSyncT.restart()
    }
    Timer { id: plugSyncT; interval: 400; onTriggered: root.plugRun(["sync"], "") }
    Proc {
        id: plugP
        part: "settings"
        property string done: ""
        onExited: (code) => { cfgFile.reload(); Plugins.rescan(); if (plugP.done) root.toast = code === 0 ? plugP.done : "that didn't work · halo plugin list" }
    }
    function plugRun(args, done) {
        if (plugP.running) return
        plugP.done = done
        plugP.command = ["python3", Sys.tools + "/plugins.py"].concat(args)
        plugP.running = true
    }
    function plugParts(p) { return ["bar", "desktop", "panel", "app"].filter(k => !!p[k]).join(" + ") }
    function plugCols() {
        const inst = Plugins.list.length ? Plugins.list.map(p => ({ w: "toggle", id: "plug:" + p.id, plug: p.id, bundled: p.bundled,
                label: p.name, note: plugParts(p) + (p.description ? " · " + p.description : ""),
                val: () => root.plugOn(p.id), flip: () => root.flipPlug(p.id) }))
            : [{ w: "info", id: "noplug", label: "None installed", value: () => "install one on the right" }]
        const avail = Plugins.available.map(a => ({ w: "button", id: "avail:" + a.id, label: a.name, btn: "install",
                act: () => root.plugRun(["install", a.id], a.name + " installed") }))
        const tools = { label: "YOUR OWN", rows: [
            { w: "info", id: "plugdir", label: "Folder", value: () => "~/.config/halo/plugins" },
            { w: "button", id: "plugopen", label: "Open the folder", btn: "open", act: () => { Quickshell.execDetached(["sh", "-c", "mkdir -p \"$HOME/.config/halo/plugins\" && xdg-open \"$HOME/.config/halo/plugins\""]) } },
            { w: "button", id: "plugscan", label: "Look again", btn: "rescan", act: () => root.plugRun(["sync"], "plugins read again") },
            { w: "info", id: "plugnew", label: "Start one", value: () => "halo plugin new NAME" } ] }
        const broken = Plugins.bad.length ? [{ label: "NOT LOADED", rows: Plugins.bad.map(b => ({ w: "info", id: "bad:" + b.id, label: b.id, value: () => b.error })) }] : []
        // the settings of every enabled plugin, one group each, in the second column (2026-12-03, the user's call:
        // all in this tab, not a section per plugin); off or uninstalled, its group and keys are gone
        const sets = Plugins.list.filter(p => p.enabled && p.settings.length).map(p => ({ label: p.name.toUpperCase(),
            rows: p.settings.map(st => ({ k: "plugins." + p.id + "." + st.key,
                w: st.type === "bool" ? "toggle" : st.type, label: st.label || st.key, values: st.values, labels: st.labels,
                step: st.step, fmt: st.unit ? (v => v + " " + st.unit) : undefined })) }))
        return [[{ label: "INSTALLED · DEL UNINSTALLS", rows: inst }].concat(avail.length ? [{ label: "FROM HALO", rows: avail }] : []).concat([tools]).concat(broken),
                sets.length ? sets : [{ label: "SETTINGS", rows: [{ w: "info", id: "noplugset", label: "No settings", value: () => "the plugins that are on have none" }] }]]
    }
    function uninstallPlug(r) {
        if (!r.bundled) { toast = "your own plugin: delete its folder to remove it"; return }
        ask("Uninstall " + r.label + "? Its settings go with it; you can install it again.", () => root.plugRun(["uninstall", r.plug], r.label + " uninstalled"))
    }

    // ---------- formats ----------
    function mins(v) { if (!v) return "off"; const m = v / 60; return (Number.isInteger(m) ? m : m.toFixed(1)) + " min" }
    function hour(v) { return String(v).padStart(2, "0") + ":00" }

    // ---------- keybindings (Keys) ----------
    // written by apply_binds() in hyprland.lua: {mod, binds: [{desc, default, keys, editable}]}
    FileView { id: bindsFile; path: Sys.run + "/halo-binds.json"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    readonly property var bindsData: { try { return JSON.parse(bindsFile.text() || "{}") } catch (e) { return {} } }
    // the editable ones, grouped by the part before ":" ("Apps: Terminal" → APPS), in hyprland.lua's order
    readonly property var bindGroups: {
        const out = [], at = {}
        for (const b of (bindsData.binds || [])) {
            if (!b.editable) continue
            const i = b.desc.indexOf(":")
            const g = i > 0 ? b.desc.slice(0, i) : "Other"
            if (at[g] === undefined) { at[g] = out.length; out.push({ label: g.toUpperCase(), rows: [] }) }
            out[at[g]].rows.push({ w: "key", id: "bind:" + b.desc, desc: b.desc, label: i > 0 ? b.desc.slice(i + 1).trim() : b.desc,
                                   keys: b.keys, def: b.default })
        }
        return out
    }
    // two columns, split where the row count is closest to half (groups stay whole)
    readonly property var keyCols: {
        const head = { label: "MODIFIER", rows: [
            { k: "keys.mod", w: "seg", labels: { SUPER: "super", ALT: "alt" }, label: "Main modifier" },
            { w: "button", label: "Every keybinding", btn: "defaults…", act: () => root.ask("Put every keybinding back to its default?", () => root.set("keys.binds", {})) } ] }
        const gs = bindGroups
        if (!gs.length) return [[head, { label: "KEYBINDINGS", rows: [{ w: "info", label: "Not read yet", value: () => "Hyprland writes them at its next reload" }] }]]
        const size = g => g.rows.length + 1
        const total = gs.reduce((a, g) => a + size(g), 3)
        let best = 0, bestDiff = Infinity, n = 3
        for (let i = 0; i <= gs.length; i++) {
            const diff = Math.abs(total - 2 * n)
            if (diff < bestDiff) { bestDiff = diff; best = i }
            if (i < gs.length) n += size(gs[i])
        }
        return [[head].concat(gs.slice(0, best)), gs.slice(best)]
    }
    property string capture: ""     // the desc whose new keys we wait for
    property var hyprBinds: []      // hyprctl binds -j, for the "already in use" check
    Proc { part: "settings"; id: hbP; command: ["hyprctl", "binds", "-j"]; stdout: StdioCollector { onStreamFinished: { try { root.hyprBinds = JSON.parse(text) } catch (e) { root.hyprBinds = [] } } } }
    function startCapture(r) {
        capture = r.desc; toast = ""
        hbP.running = false; hbP.running = true
        Quickshell.execDetached(["hyprctl", "eval", "bind_capture(true)"])
    }
    function endCapture() {
        if (!capture) return
        capture = ""
        Quickshell.execDetached(["hyprctl", "eval", "bind_capture(false)"])
    }
    function setBind(desc, keysStr, def) {
        const m = JSON.parse(JSON.stringify(get("keys.binds") || {}))
        if (keysStr === null || keysStr === def) delete m[desc]; else m[desc] = keysStr
        set("keys.binds", m)
    }
    // Hyprland's name for a key. The number row by scan code (layout-proof: Shift+1 is "!" on most layouts)
    readonly property var keyNames: ({
        [Qt.Key_Return]: "RETURN", [Qt.Key_Enter]: "KP_Enter", [Qt.Key_Space]: "SPACE", [Qt.Key_Tab]: "TAB",
        [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down",
        [Qt.Key_Home]: "Home", [Qt.Key_End]: "End", [Qt.Key_PageUp]: "Prior", [Qt.Key_PageDown]: "Next",
        [Qt.Key_Insert]: "Insert", [Qt.Key_Delete]: "Delete", [Qt.Key_Backspace]: "BackSpace", [Qt.Key_Print]: "Print",
        [Qt.Key_Period]: "period", [Qt.Key_Comma]: "comma", [Qt.Key_Minus]: "minus", [Qt.Key_Plus]: "plus",
        [Qt.Key_Slash]: "slash", [Qt.Key_Semicolon]: "semicolon", [Qt.Key_Apostrophe]: "apostrophe"
    })
    function keyName(e) {
        const sc = e.nativeScanCode
        if (sc >= 10 && sc <= 19) return String((sc - 9) % 10)
        if (e.key >= Qt.Key_A && e.key <= Qt.Key_Z) return String.fromCharCode(e.key)
        if (e.key >= Qt.Key_F1 && e.key <= Qt.Key_F24) return "F" + (e.key - Qt.Key_F1 + 1)
        return keyNames[e.key] || ""
    }
    function captureKey(e) {
        const k = e.key
        if (k === Qt.Key_Escape) { endCapture(); return }
        if ([Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_Hyper_L, Qt.Key_Hyper_R].includes(k)) return
        const b = (bindsData.binds || []).find(x => x.desc === capture)
        const bare = e.modifiers === Qt.NoModifier || e.modifiers === Qt.KeypadModifier
        if (bare && k === Qt.Key_Backspace) { setBind(capture, null, b ? b.default : ""); toast = "back to the default"; endCapture(); return }
        if (bare && k === Qt.Key_Delete) { setBind(capture, "none", b ? b.default : ""); toast = "turned off"; endCapture(); return }
        const name = keyName(e)
        if (!name) { toast = "that key can't be used — try another"; return }
        const mods = [], m = e.modifiers
        let mask = 0
        if (m & Qt.MetaModifier) { mods.push("SUPER"); mask |= 64 }
        if (m & Qt.ControlModifier) { mods.push("CTRL"); mask |= 4 }
        if (m & Qt.AltModifier) { mods.push("ALT"); mask |= 8 }
        if (m & Qt.ShiftModifier) { mods.push("SHIFT"); mask |= 1 }
        // a bare letter would stop you typing it anywhere: only F-keys and Print may go without a modifier
        if (!mask && !/^(F\d+|Print)$/.test(name)) { toast = "add super, ctrl or alt"; return }
        const taken = hyprBinds.find(h => h.modmask === mask && String(h.key).toLowerCase() === name.toLowerCase() && h.description !== capture)
        if (taken) { toast = "already used by " + (taken.description || "another binding") + " — try another"; return }
        setBind(capture, mods.concat([name]).join(" + "), b ? b.default : "")
        toast = ""
        endCapture()
    }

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
            [{ label: "SCREENS", rows: [
                { k: "display.refresh", w: "seg", labels: { auto: "auto", "60": "60 Hz", "240": "240 Hz" } },
                { k: "display.external", w: "seg" },
                { k: "display.brightness", w: "seg", labels: { auto: "auto", software: "software", monitor: "monitor" }, label: "Brightness" } ] },
             { label: "LOOK", rows: [
                { w: "button", label: "Theme and wallpaper", btn: "open…", act: () => { root.hide(); Quickshell.execDetached(["quickshell", "ipc", "-c", "halo", "call", "themes", "toggle", "x"]) } },
                { k: "ui.text_scale", w: "seg", labels: { "1": "100%", "1.1": "110%", "1.2": "120%" } },
                { k: "ui.contrast", w: "seg" },
                { k: "ui.reduce_motion", w: "toggle" },
                { k: "ui.lite", w: "toggle", label: "Lite mode" } ] }] ] },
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
                { w: "info", label: "Automatic", value: () => root.hasBattery ? "battery → saver · AC → balanced" : "game mode → performance" } ] }],
            root.hasBattery ? [{ label: "BATTERY", rows: [
                { k: "battery.warn", w: "slider", fmt: v => v + "%" },
                { k: "battery.critical", w: "slider", fmt: v => v + "%" },
                { k: "battery.suspend", w: "seg", values: [0, 5, 3], labels: { "0": "never", "5": "5%", "3": "3%" } } ] },
             { label: "LID", rows: [
                { k: "power.lid_battery", w: "seg", label: "Closed on battery" },
                { k: "power.lid_ac", w: "seg", label: "Closed plugged in" } ] }] : [] ] },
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
                { k: "shelf.downloads", w: "toggle" } ] },
             { label: "HUB", rows: [
                { k: "hub.default", w: "seg", values: root.hubTabs, labels: { today: "today", control: "control", system: "system", wifi: "wi-fi", bt: "bt", sound: "sound" }, label: "Clock opens" } ].concat(root.hubRows()) }] ] },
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
                { k: "region.tz_auto", w: "toggle", label: "Check the time zone at login" } ] },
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
                { w: "button", label: "Updates", btn: "", btnFn: () => root.updates === null ? "checking…" : ((root.updates.repo || 0) + (root.updates.aur || 0)) + " · update…",
                  act: () => { root.hide(); Quickshell.execDetached([Sys.hyprScripts + "/app.sh", "run", "--hold", Sys.home + "/.local/bin/rice", "update"]) } } ] },
             { label: "LOCK SCREEN", rows: [
                { k: "lock.engine", w: "seg", values: ["halo", "hyprlock"], labels: { halo: "halo", hyprlock: "hyprlock" }, label: "Lock screen" },
                { k: "lock.text", w: "text", label: "Prompt (10 characters)" },
                { k: "lock.show_user", w: "toggle", label: "Show the user name" } ] },
             { label: "BACKUP", rows: [
                { w: "button", label: "Export settings", btn: "export", act: () => { Quickshell.execDetached(["bash", root.backend, "export"]); root.toast = "exported · ~/Documents" } },
                { w: "button", label: "Import settings", btn: "import…", act: () => Quickshell.execDetached(["bash", root.backend, "import"]) },
                { w: "button", label: "Reset everything", btn: "reset…", danger: true, act: () => root.ask("Reset every setting to the HALO defaults? Your export stays.", () => Quickshell.execDetached(["bash", root.backend, "reset-all"])) } ] }] ] },
        { title: "Keys", sub: "every shortcut, your way", keys: true, cols: root.keyCols },
        { title: "Plugins", sub: "install, switch, set up", cols: root.plugCols() }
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
        else if (r.w === "key") startCapture(r)
    }

    Ambient { id: amb; running: root.open; fps: 10 }

    PanelWindow {
        id: win
        visible: root.open || stage.opacity > 0
        screen: root.scr
        WlrLayershell.namespace: "settings-menu"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore   // full screen, over the bar (2026-11-25, the user's call)
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        readonly property real u: height / 900   // the whole mockup frame, bar strip included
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
                anchors.fill: parent

                Rectangle {
                    id: panel
                    x: win.px(64); y: win.py(72); width: parent.width - 2 * win.px(64); height: win.py(860) - y
                    color: Qt.alpha(Theme.night, 0.97); border.width: 1; border.color: Theme.panelBorder
                    clip: true
                    MouseArea { anchors.fill: parent }   // clicks inside don't close
                    Glow { x: parent.width * 0.6 - width / 2; y: parent.height * 0.75 - height / 2; width: parent.width; color: Theme.peri; strength: 0.08; falloff: 1 }
                    Grain { anchors.fill: parent; t: amb.t; strength: 0.1 }

                    // ---------- nav ----------
                    Rectangle { x: win.px(270); width: 1; height: parent.height; color: Theme.hairline }
                    Text { x: win.px(27); y: win.px(28); text: "[go]"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(20); font.letterSpacing: -win.px(20) * 0.04; color: Theme.glow }
                    Text { x: win.px(26); y: win.px(40); text: "SETTINGS"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(46); font.letterSpacing: -win.px(46) * 0.06; color: Theme.glow }
                    Rectangle {   // gliding selection
                        x: win.px(17); y: win.px(118) + root.sec * win.px(root.navStep); width: win.px(236); height: win.px(root.navStep + 1)
                        color: Qt.alpha(Theme.peri, 0.14); border.width: 1; border.color: root.inRows ? Qt.alpha(Theme.lilac, 0.5) : Theme.lilac
                        Behavior on y { NumberAnimation { duration: 300; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
                    }
                    Repeater {
                        model: root.sections
                        Item {
                            id: nv
                            required property var modelData
                            required property int index
                            x: win.px(17); y: win.px(118) + index * win.px(root.navStep); width: win.px(236); height: win.px(root.navStep + 1)
                            Text { x: win.px(10); anchors.verticalCenter: parent.verticalCenter; text: String(nv.index + 1).padStart(2, "0"); font.family: Theme.mono; font.pixelSize: win.px(9.5); color: Theme.muted }
                            Text { x: win.px(38); anchors.verticalCenter: parent.verticalCenter; text: nv.modelData.title; font.family: Theme.display; font.weight: root.sec === nv.index ? Font.Bold : Font.Normal; font.pixelSize: win.px(16); font.letterSpacing: -win.px(16) * 0.03; color: Theme.glow }
                            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { root.sec = nv.index; root.inRows = false; root.row = 0; keys.forceActiveFocus() } }
                        }
                    }
                    Column {
                        x: win.px(27); y: win.px(720)
                        Text { text: "~/.config/hypr/settings.json"; font.family: Theme.mono; font.pixelSize: win.px(9.5); lineHeight: 1.5; color: Theme.muted }
                        Text { text: "every change applies at once"; font.family: Theme.mono; font.pixelSize: win.px(9.5); lineHeight: 1.5; color: Theme.muted }
                        Text { text: "↑ ↓ sections · tab in · esc"; font.family: Theme.mono; font.pixelSize: win.px(9.5); lineHeight: 1.5; color: Theme.muted }
                    }

                    // ---------- the section ----------
                    Row {
                        x: win.px(318); y: win.px(22)
                        spacing: win.px(16)
                        Text { id: secT; text: root.cur.title; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(64); font.letterSpacing: -win.px(64) * 0.055; color: Theme.glow }
                        Text { anchors.baseline: secT.baseline; text: root.cur.sub; font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(24); color: Theme.soft }
                    }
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
                    Row {
                        id: secRow
                        spacing: win.px(36)
                        Repeater {
                            model: root.cur.cols
                            Column {
                                id: col
                                required property var modelData
                                required property int index
                                width: win.px(464)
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
                                        Timeline { visible: !!grp.modelData.timeline; x: win.px(12); width: parent.width - win.px(24) }
                                        Repeater {
                                            model: grp.modelData.rows
                                            RowItem { required property var modelData; r: modelData; x: win.px(12); width: grp.width - win.px(24) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: win.px(30); anchors.bottom: parent.bottom; anchors.bottomMargin: win.px(18)
                        text: root.capture ? (root.toast ? root.toast + " · " : "") + "press the new keys · esc cancel · ⌫ default · del off"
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
                if (root.capture) { root.captureKey(e); e.accepted = true; return }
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
                    else if (k === Qt.Key_Delete && r && r.plug !== undefined) root.uninstallPlug(r)
                    else if (k === Qt.Key_Delete && r && r.w === "cal" && r.cid !== "local")
                        root.ask("Remove the calendar " + r.label + "?", () => root.calRun(["remove-url", r.cid], "removed"))
                    else return
                }
                e.accepted = true
            }
        }
        Connections { target: root; function onSecChanged() { root.endCapture(); root.row = 0; root.toast = ""; flick.contentY = 0 } }
    }

    // ---------- row ----------
    component RowItem: Item {
        id: ri
        property var r
        readonly property var m: root.meta(r)
        readonly property var v: root.value(r)
        readonly property bool chosen: root.inRows && root.rid(root.flat[root.row]) === root.rid(r)
        readonly property real u: win.u
        height: 41 * u
        onChosenChanged: if (chosen) flick.show(ri)
        Rectangle { anchors.fill: parent; anchors.leftMargin: -8 * ri.u; anchors.rightMargin: -8 * ri.u; color: ri.chosen ? Qt.alpha(Theme.peri, 0.16) : "transparent"; border.width: ri.chosen ? 1 : 0; border.color: Qt.alpha(Theme.lilac, 0.6) }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hairline }
        Text { anchors.verticalCenter: parent.verticalCenter; width: parent.width * 0.45; elide: Text.ElideRight; text: ri.m.label; font.family: Theme.display; font.pixelSize: 15 * ri.u; font.letterSpacing: -15 * ri.u * 0.02; color: Theme.glow }
        MouseArea { anchors.fill: parent; onClicked: { root.inRows = true; root.row = root.flat.findIndex(x => root.rid(x) === root.rid(ri.r)); keys.forceActiveFocus() } }

        // slider
        Item {
            visible: ri.r.w === "slider" || ri.r.w === "live"
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: 245 * ri.u; height: 20 * ri.u
            readonly property real f: Math.max(0, Math.min(1, ((Number(ri.v) || 0) - ri.m.min) / Math.max(1e-6, ri.m.max - ri.m.min)))
            Rectangle {
                id: track
                width: 170 * ri.u; height: Math.max(1, 2 * ri.u); anchors.verticalCenter: parent.verticalCenter
                gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Qt.alpha(Theme.peri, 0.4) } GradientStop { position: 1; color: Theme.glow } }
            }
            Orb { x: track.width * parent.f - width / 2; anchors.verticalCenter: parent.verticalCenter; size: 14 * ri.u; glowReach: 0.5; glowStrength: 0.5 }
            Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: ri.r.fmt ? ri.r.fmt(ri.v) : String(ri.v); font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: Theme.glow }
            MouseArea {
                width: track.width; height: parent.height
                function at(x) {
                    const raw = ri.m.min + Math.max(0, Math.min(1, x / track.width)) * (ri.m.max - ri.m.min)
                    const nv = Number((Math.round(raw / ri.m.step) * ri.m.step).toFixed(3))
                    if (ri.r.w === "live") { root.brightness = nv; brightT.restart() } else if (nv !== ri.v) root.set(ri.r.k, nv)
                }
                onPressed: (mm) => at(mm.x)
                onPositionChanged: (mm) => { if (pressed) at(mm.x) }
            }
        }
        // toggle
        Text {   // a short note left of the switch (plugin rows: the description)
            visible: !!ri.r.note
            anchors.right: tgl.left; anchors.rightMargin: 14 * ri.u; anchors.verticalCenter: parent.verticalCenter
            width: parent.width * 0.42; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
            text: ri.r.note || ""; font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: Theme.muted
        }
        Rectangle {
            id: tgl
            visible: ri.r.w === "toggle" || ri.r.w === "livetoggle" || ri.r.w === "cal" || ri.r.w === "module"
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: 46 * ri.u; height: 24 * ri.u; radius: height / 2
            color: ri.v ? Theme.glow : "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
            Rectangle {
                x: ri.v ? parent.width - width - 4 * ri.u : 4 * ri.u; anchors.verticalCenter: parent.verticalCenter
                width: 16 * ri.u; height: width; radius: width / 2
                color: ri.v ? Theme.peri2 : Theme.muted
                Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
            }
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.press(ri.r) }
        }
        // a bar module: move it within its zone
        Row {
            visible: (ri.r.w === "module" && !!ri.r.zone) || ri.r.w === "order"
            anchors.right: ri.r.w === "order" ? parent.right : tgl.left; anchors.rightMargin: ri.r.w === "order" ? 0 : 12 * ri.u
            anchors.verticalCenter: parent.verticalCenter
            spacing: 4 * ri.u
            Repeater {
                model: [-1, 1]
                Text {
                    id: mvb
                    required property int modelData
                    text: modelData < 0 ? "↑" : "↓"
                    font.family: Theme.mono; font.pixelSize: 12 * ri.u; color: mvm.containsMouse ? Theme.glow : Theme.muted
                    MouseArea { id: mvm; anchors.fill: parent; anchors.margins: -5 * ri.u; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: root.moveRow(ri.r, mvb.modelData) }
                }
            }
        }
        // a calendar from a link: remove (asks first)
        Text {
            visible: ri.r.w === "cal" && ri.r.cid !== "local"
            anchors.right: tgl.left; anchors.rightMargin: 14 * ri.u; anchors.verticalCenter: parent.verticalCenter
            text: "remove"; font.family: Theme.mono; font.pixelSize: 10 * ri.u; color: rmm.containsMouse ? Theme.glow : Theme.muted
            MouseArea { id: rmm; anchors.fill: parent; anchors.margins: -6 * ri.u; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: root.ask("Remove the calendar " + ri.r.label + "?", () => root.calRun(["remove-url", ri.r.cid], "removed")) }
        }
        // segmented
        Row {
            visible: ri.r.w === "seg" || ri.r.w === "liveseg"
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            spacing: 4 * ri.u
            Repeater {
                model: ri.m.values || []
                Rectangle {
                    id: sgb
                    required property var modelData
                    readonly property bool on: String(modelData) === String(ri.v)
                    width: sgt.width + 20 * ri.u; height: 26 * ri.u
                    color: on ? Theme.glow : "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.45)
                    Text { id: sgt; anchors.centerIn: parent; text: ri.r.labels && ri.r.labels[String(sgb.modelData)] !== undefined ? ri.r.labels[String(sgb.modelData)] : String(sgb.modelData); font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: sgb.on ? Theme.ink : Theme.glow }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.pickSeg(ri.r, sgb.modelData) }
                }
            }
        }
        // text
        Item {
            visible: ri.r.w === "text"
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: parent.width * 0.5; height: 26 * ri.u
            readonly property bool edit: ri.chosen && root.editing
            Text { visible: !parent.edit; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: parent.width; horizontalAlignment: Text.AlignRight; elide: Text.ElideLeft; text: ri.v ? String(ri.v) : ri.r.hint ? ri.r.hint + " · ⏎" : "—"; font.family: Theme.mono; font.pixelSize: 11 * ri.u; color: ri.v ? Theme.glow : Theme.muted }
            Rectangle {
                visible: parent.edit
                anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.lilac
                TextInput {
                    id: ti
                    anchors.fill: parent; anchors.margins: 6 * ri.u
                    verticalAlignment: TextInput.AlignVCenter; clip: true
                    font.family: Theme.mono; font.pixelSize: 11 * ri.u; color: Theme.glow; selectionColor: Theme.peri
                    Keys.onPressed: (e) => {
                        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                            if (ri.r.submit) ri.r.submit(text.trim()); else root.set(ri.r.k, text.trim())
                            root.editing = false; keys.forceActiveFocus()
                        }
                        else if (e.key === Qt.Key_Escape) { root.editing = false; keys.forceActiveFocus() }
                        else return
                        e.accepted = true
                    }
                }
            }
            onEditChanged: if (edit) { ti.text = String(ri.v || ""); ti.selectAll(); ti.forceActiveFocus() }
        }
        // key (Keys): the current keys; ⏎ / click waits for new ones. Changed ones are lilac with the default after
        Rectangle {
            visible: ri.r.w === "key"
            readonly property bool waiting: root.capture !== "" && root.capture === ri.r.desc
            readonly property bool changed: ri.r.w === "key" && ri.r.keys !== ri.r.def
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: Math.max(kt.width + 22 * ri.u, 120 * ri.u); height: 28 * ri.u
            color: waiting ? Qt.alpha(Theme.peri, 0.22) : kbm.containsMouse ? Theme.hover : "transparent"
            border.width: 1; border.color: waiting ? Theme.lilac : Qt.alpha(Theme.glow, changed ? 0.7 : 0.35)
            Text {
                id: kt
                anchors.centerIn: parent
                text: parent.waiting ? "press keys…" : ri.r.keys === "none" ? "off" : String(ri.v || "").replace(/ \+ /g, " ")
                font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: parent.changed && !parent.waiting ? Theme.lilac : Theme.glow
            }
            Text {
                visible: parent.changed && !parent.waiting
                anchors.right: parent.left; anchors.rightMargin: 10 * ri.u; anchors.verticalCenter: parent.verticalCenter
                text: "was " + String(ri.r.def || "").replace(/ \+ /g, " ")
                font.family: Theme.mono; font.pixelSize: 9.5 * ri.u; color: Theme.muted
            }
            MouseArea { id: kbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                onClicked: { root.inRows = true; root.row = root.flat.findIndex(x => root.rid(x) === root.rid(ri.r)); keys.forceActiveFocus(); root.startCapture(ri.r) } }
        }
        // info
        Text {
            visible: ri.r.w === "info"
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            text: ri.r.value ? ri.r.value() : ""
            font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: Theme.soft
        }
        // button
        Rectangle {
            visible: ri.r.w === "button"
            anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
            width: bbt.width + 22 * ri.u; height: 28 * ri.u
            color: bbm.containsMouse ? Theme.hover : "transparent"; border.width: 1; border.color: ri.r.danger ? Theme.alarmSoft : Qt.alpha(Theme.glow, 0.5)
            Text { id: bbt; anchors.centerIn: parent; text: ri.r.btnFn ? ri.r.btnFn() : (ri.r.btn || ""); font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: ri.r.danger ? Theme.alarmSoft : Theme.glow }
            MouseArea { id: bbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.press(ri.r) }
        }
    }

    // the idle chain as a line: saver · dim · lock · off · sleep at their times
    component Timeline: Item {
        id: tl
        readonly property real u: win.u
        readonly property real maxT: Math.max(60, root.get("idle.screensaver"), root.get("idle.dim"), root.get("idle.lock"), root.get("idle.screen_off"), root.get("idle.suspend")) * 1.06
        // [name, seconds, outer]: when two events sit close, the earlier one's labels move out (time higher,
        // name lower), as in the mockup
        readonly property var ev: {
            const e = [["saver", root.get("idle.screensaver")], ["dim", root.get("idle.dim")], ["lock", root.get("idle.lock")],
                       ["off", root.get("idle.screen_off")], ["sleep", root.get("idle.suspend")]].filter(x => x[1] > 0).map(x => [x[0], x[1], false])
            for (let i = 1; i < e.length; i++) if (Math.abs(e[i][1] - e[i - 1][1]) / maxT < 0.08 && !e[i - 1][2]) e[i - 1][2] = true
            return e
        }
        height: 96 * u
        Rectangle { y: 40 * tl.u; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.35) }
        Repeater {
            model: tl.ev
            Item {
                id: te
                required property var modelData
                required property int index
                readonly property real cx: tl.width * te.modelData[1] / tl.maxT
                // labels alternate above / below when two events sit close
                readonly property bool low: !!te.modelData[2]
                Rectangle { x: te.cx - width / 2; y: 40 * tl.u - height / 2; width: 12 * tl.u; height: width; radius: width / 2; color: te.modelData[0] === "lock" ? Theme.glow : Theme.night; border.width: 1; border.color: Theme.glow }
                Text { x: te.cx - width / 2; y: (te.low ? 4 : 14) * tl.u; text: root.mins(te.modelData[1]); font.family: Theme.mono; font.pixelSize: 9.5 * tl.u; color: Theme.soft }
                Text { x: te.cx - width / 2; y: (te.low ? 66 : 52) * tl.u; text: te.modelData[0]; font.family: Theme.mono; font.pixelSize: 9.5 * tl.u; color: Theme.soft }
            }
        }
    }
}
