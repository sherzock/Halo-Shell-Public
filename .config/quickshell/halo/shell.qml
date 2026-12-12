// HALO shell (2026-11-24): every always-on part in ONE Quickshell process (`quickshell -c halo`, later
// halo.service). Same design as the old rice/shell.qml, which proved itself:
//
// Isolation: each part is loaded by URL in its own LazyLoader, so a broken file only takes down that part;
// `halo status` reports it. Each part keeps a standalone shell.qml next to it for debugging.
// Safe mode: ~/.local/state/halo/safe-mode exists → only the essentials load. Read once at start.
// Live reload: Quickshell's own watcher doesn't see files loaded by URL, so tools/qs-watch.py syntax-checks
// changed files and the shell reloads only when they are valid (a broken edit leaves the shell alone).
//
// IPC: quickshell ipc -c halo call halo status         → {"wallpaper":"ok",…}
//      quickshell ipc -c halo call halo restart PART   → re-create one part
//      quickshell ipc -c halo call halo reload         → restart the whole shell (picks up edits)
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "common"

ShellRoot {
    id: halo
    settings.watchFiles: false   // tools/qs-watch.py does it (below)

    function part(rel) { return "file://" + Quickshell.shellDir + "/" + rel }

    readonly property bool safeMode: safeFile.loaded
    FileView { id: cfgFile; path: Quickshell.env("HOME") + "/.config/hypr/settings.json"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    readonly property bool liveReload: { try { return (JSON.parse(cfgFile.text()).dev || {}).live_reload === true } catch (e) { return false } }
    readonly property var essential: ["wallpaper", "bar", "notifications", "osd", "launcher"]
    // HALO_SKIP=part,part (2026-12-03, tools/mem-probe.sh): leave parts out, to measure what each one costs
    readonly property var skip: (Quickshell.env("HALO_SKIP") || "").split(",").map(x => x.trim()).filter(x => x)
    function on(k) { return skip.indexOf(k) === -1 && (!safeMode || essential.indexOf(k) !== -1) }

    // On demand (2026-11-26, memory): parts you open now and then load on their first IPC call and then stay
    // (unloading gave nothing back: measured, the process keeps the memory). Saves ~17–21 MB until they are
    // opened; they load in 2–33 ms, so the first open isn't slower to the eye. Their IPC handlers live here
    // and forward to the part's `ipc`.
    // 2026-12-03: power, music and overview too (only IPC opens them; tools/mem-probe.sh: ~11 + 17 + 18 MB idle)
    readonly property var lazy: ["settings", "keys", "themes", "welcome", "onboard", "power", "overview"]   // onboard: first start (2026-11-30)
    property var woken: ({})
    function want(k) { return on(k) && (lazy.indexOf(k) === -1 || woken[k] === true) }
    function wake(k) {
        if (!on(k)) return null
        if (!woken[k]) { const w = Object.assign({}, woken); w[k] = true; woken = w }
        return loaders[k].item   // `active` follows want(k) and loads synchronously
    }
    FileView {
        id: safeFile
        path: Quickshell.env("HOME") + "/.local/state/halo/safe-mode"
        blockLoading: true; printErrors: false
    }

    // order = load order
    // the bar first (it is what you see), notifications next (D-Bus name)
    readonly property var loaders: ({ wallpaper: wallpaper, bar: bar, notifications: notifications, osd: osd, launcher: launcher, hub: hub, desktop: desktop, shelf: shelf, power: power, welcome: welcome, privacy: privacy, overview: overview, switcher: switcher, keys: keys, themes: themes, settings: settings, onboard: onboard, safe: safe })
    LazyLoader { id: wallpaper;     active: halo.on("wallpaper");     source: halo.part("wallpaper/Wallpaper.qml") }
    LazyLoader { id: bar;           active: halo.on("bar");           source: halo.part("bar/Bar.qml") }
    LazyLoader { id: notifications; active: halo.on("notifications"); source: halo.part("notifications/Notifications.qml") }
    LazyLoader { id: osd;           active: halo.on("osd");           source: halo.part("osd/Osd.qml") }
    LazyLoader { id: launcher;      active: halo.on("launcher");      source: halo.part("launcher/Launcher.qml") }
    LazyLoader { id: hub;           active: halo.on("hub");           source: halo.part("hub/Hub.qml") }
    LazyLoader { id: desktop;       active: halo.on("desktop");       source: halo.part("desktop/Desktop.qml") }
    LazyLoader { id: shelf;         active: halo.on("shelf");         source: halo.part("shelf/Shelf.qml") }
    LazyLoader { id: power;         active: halo.want("power");         source: halo.part("power/Power.qml") }
    LazyLoader { id: welcome;       active: halo.want("welcome");       source: halo.part("welcome/Welcome.qml") }
    LazyLoader { id: privacy;       active: halo.on("privacy");       source: halo.part("privacy/Privacy.qml") }
    LazyLoader { id: overview;      active: halo.want("overview");      source: halo.part("overview/Overview.qml") }
    LazyLoader { id: switcher;      active: halo.on("switcher");      source: halo.part("switcher/Switcher.qml") }
    LazyLoader { id: keys;          active: halo.want("keys");          source: halo.part("keys/Keys.qml") }
    LazyLoader { id: themes;        active: halo.want("themes");        source: halo.part("themes/Themes.qml") }
    LazyLoader { id: settings;      active: halo.want("settings");      source: halo.part("settings/Settings.qml") }
    LazyLoader { id: onboard;       active: halo.want("onboard");       source: halo.part("onboard/Onboard.qml") }
    LazyLoader { id: safe;          active: halo.safeMode;            source: halo.part("rescue/SafeMode.qml") }   // only in safe mode

    function statusMap() {
        const r = {}
        for (const k in loaders) r[k] = loaders[k].item ? "ok" : !loaders[k].active ? (lazy.indexOf(k) !== -1 && on(k) ? "idle" : "off") : "failed"   // inactive = off (safe mode, or the safe part outside it); idle = on demand, not loaded
        return r
    }
    Timer {
        running: true; interval: 3000
        onTriggered: {
            const s = halo.statusMap(), bad = Object.keys(s).filter(k => s[k] === "failed")
            if (bad.length) console.warn("halo: failed to load: " + bad.join(", "))
        }
    }

    IpcHandler {
        target: "halo"
        function status(): string { return JSON.stringify(halo.statusMap()) }
        function restart(part: string): string {
            const l = halo.loaders[part]
            if (!l) return "unknown part: " + part
            if (!halo.on(part)) return part + " is off (safe mode)"
            l.active = false
            Qt.callLater(() => { l.active = true })
            return "restarting " + part
        }
        function reload(): void { halo.restartShell() }
        // plugins (2026-12-03): read ~/.config/halo/plugins again (halo plugin new / enable call it)
        function plugins(): string { Plugins.rescan(); return "rescanning" }
        // memory work (2026-11-27): load / unload an on-demand part without showing it, and run the JS GC
        function load(part: string): string { return halo.lazy.indexOf(part) === -1 ? "not on demand" : (halo.wake(part) ? "loaded" : "off") }
        function unload(part: string): string {
            if (halo.lazy.indexOf(part) === -1) return "not on demand"
            const w = Object.assign({}, halo.woken); delete w[part]; halo.woken = w
            Qt.callLater(() => gc())
            return "unloaded"
        }
        function collect(): void { gc() }
        function off(part: string): string { const l = halo.loaders[part]; if (!l) return "unknown"; l.active = false; Qt.callLater(() => gc()); return "off (restart brings it back)" }
        function safe(): bool { return halo.safeMode }
        // theme: light | dark | toggle (persisted in ~/.local/state/halo/theme, every part follows live)
        function theme(mode: string): string {
            const m = mode === "toggle" ? (Theme.light ? "dark" : "light") : mode
            if (m !== "light" && m !== "dark") return "usage: theme light|dark|toggle"
            Theme.setMode(m)
            return m
        }
    }

    // ---- the on-demand parts' IPC (same functions as before, so qs-menu.sh and the keybinds don't change) ----
    IpcHandler {
        target: "settings"
        function toggle(arg: string): string { const p = halo.wake("settings"); return p ? p.ipc.toggle(arg) : "off" }
        function close(): void { const it = halo.loaders.settings.item; if (it) it.ipc.close() }
        function open(section: string): void { const p = halo.wake("settings"); if (p) p.ipc.open(section) }
    }
    IpcHandler {
        target: "keys"
        function toggle(arg: string): string { const p = halo.wake("keys"); return p ? p.ipc.toggle(arg) : "off" }
        function close(): void { const it = halo.loaders.keys.item; if (it) it.ipc.close() }
    }
    IpcHandler {
        target: "themes"
        function toggle(arg: string): string { const p = halo.wake("themes"); return p ? p.ipc.toggle(arg) : "off" }
        function close(): void { const it = halo.loaders.themes.item; if (it) it.ipc.close() }
    }
    IpcHandler {
        target: "onboard"
        function start(): string { const p = halo.wake("onboard"); return p ? p.ipc.start() : "off" }
        function close(): void { const it = halo.loaders.onboard.item; if (it) it.ipc.close() }
        function step(n: int): void { const it = halo.loaders.onboard.item; if (it) it.ipc.step(n) }
    }
    IpcHandler {
        target: "welcome"
        function toggle(align: string): string { const p = halo.wake("welcome"); return p ? p.ipc.toggle(align) : "off" }
        function close(): void { const it = halo.loaders.welcome.item; if (it) it.ipc.close() }
        function replay(): void { const p = halo.wake("welcome"); if (p) p.ipc.replay() }
    }
    IpcHandler {
        target: "power"
        function toggle(align: string): string { const p = halo.wake("power"); return p ? p.ipc.toggle(align) : "off" }
        function close(): void { const it = halo.loaders.power.item; if (it) it.ipc.close() }
    }
    // ---------- plugin panels (2026-12-03) ----------
    // One LazyLoader per installed + enabled plugin with a panel (common/Plugins.qml), loaded on its first IPC call
    // like the on-demand parts above; uninstalling or turning it off destroys it. The panel gets `halo`
    // (PluginCtx: its settings…) and keeps the parts' contract: an `ipc` object with toggle(ARG) / close().
    //   quickshell ipc -c halo call plugin toggle ID ARG → opened | closed | off (no such panel)
    //   quickshell ipc -c halo call plugin close ID
    property var plugWoken: ({})
    property var plugSlots: ({})
    Instantiator {
        model: halo.on("plugins") ? Plugins.on("panel") : []
        delegate: QtObject {
            id: slot
            required property var modelData
            readonly property PluginCtx ctx: PluginCtx { pid: slot.modelData.id }
            readonly property LazyLoader loader: LazyLoader {
                active: halo.plugWoken[slot.modelData.id] === true
                source: slot.modelData.panel.url
                onItemChanged: if (item) item.halo = slot.ctx
            }
        }
        onObjectAdded: (i, o) => { const m = Object.assign({}, halo.plugSlots); m[o.modelData.id] = o; halo.plugSlots = m }
        onObjectRemoved: (i, o) => { const m = Object.assign({}, halo.plugSlots); delete m[o.modelData.id]
                                     const w = Object.assign({}, halo.plugWoken); delete w[o.modelData.id]; halo.plugWoken = w; halo.plugSlots = m }
    }
    function wakePlugin(id) {
        const s = plugSlots[id]
        if (!s) return null
        if (!plugWoken[id]) { const w = Object.assign({}, plugWoken); w[id] = true; plugWoken = w }
        return s.loader.item
    }
    IpcHandler {
        target: "plugin"
        function toggle(id: string, arg: string): string { const p = halo.wakePlugin(id); return p && p.ipc ? p.ipc.toggle(arg) : "off" }
        function close(id: string): void { const s = halo.plugSlots[id]; if (s && s.loader.item && s.loader.item.ipc) s.loader.item.ipc.close() }
    }
    IpcHandler {
        target: "overview"
        function toggle(arg: string): string { const p = halo.wake("overview"); return p ? p.ipc.toggle(arg) : "off" }
        function close(): void { const it = halo.loaders.overview.item; if (it) it.ipc.close() }
    }
    IpcHandler {
        target: "setups"
        function toggle(arg: string): string { const p = halo.wake("overview"); return p ? p.ipc.setups(arg) : "off" }
        function close(): void { const it = halo.loaders.overview.item; if (it) it.ipc.close() }
    }
    // Hyprland resync (from the old rice, 2026-11-16): Quickshell's model of workspaces/windows can drift
    // after long uptimes or a suspend; re-read it after workspace/window events (debounced) and every minute.
    Connections {
        target: Hyprland
        function onRawEvent(e) {
            // a new window or a float toggle: read its state at once (Sys.hasTiled: the desktop waits for it)
            if (/^(openwindow|changefloatingmode)/.test(e.name)) Hyprland.refreshToplevels()
            if (/^(workspace|focusedmon|openwindow|closewindow|movewindow|changefloatingmode|fullscreen|monitoradded|monitorremoved)/.test(e.name))
                resync.restart()
        }
    }
    Timer { id: resync; interval: 300; running: true; onTriggered: { Hyprland.refreshWorkspaces(); Hyprland.refreshToplevels() } }
    Timer {
        interval: 60000; running: true; repeat: true
        onTriggered: { Hyprland.refreshMonitors(); Hyprland.refreshWorkspaces(); Hyprland.refreshToplevels() }
    }

    // event reminders (2026-12-10): the agenda backend sends a notice before each event (region.remind minutes,
    // Settings → Region); it remembers what it announced, so a minute's tick is all it needs
    Timer {
        interval: 60000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: Quickshell.execDetached(["python3", Sys.backends + "/agenda-backend.py", "remind"])
    }

    // load stamp (2026-11-27): `halo restart PART` only re-creates a part from the code already compiled, so it
    // compares the .qml files with this time and reloads the whole shell when one is newer (tools/halo.sh)
    Component.onCompleted: Quickshell.execDetached(["sh", "-c", 'touch "${XDG_RUNTIME_DIR:-/tmp}/halo-loaded"'])

    function restartShell() {
        if (Quickshell.env("INVOCATION_ID")) Quickshell.execDetached(["systemctl", "--user", "restart", "halo.service"])
        else Quickshell.reload(false)
    }
    Process {
        // off unless settings dev.live_reload (2026-11-26: people who just use HALO don't need a watcher on
        // every folder; Settings → System turns it on for editing)
        // (read here, not through Sys: this file is loaded as "@common", the parts as file:// — Sys / Shared used
        // here would be a second copy of the singleton, 2026-11-26)
        running: Quickshell.env("HALO_NOWATCH") !== "1" && halo.liveReload
        command: ["python3", Quickshell.shellDir + "/tools/qs-watch.py", Quickshell.shellDir]
        stdout: SplitParser {
            onRead: (l) => {
                const sp = l.indexOf(" "), kind = l.slice(0, sp), what = l.slice(sp + 1)
                if (kind === "broken") {
                    console.warn("halo: not reloaded, syntax error: " + what)
                    Quickshell.execDetached(["notify-send", "-a", "HALO", "-u", "critical", "QML syntax error, not reloaded", what])
                } else {
                    console.info("halo: changed " + what + ", reloading")
                    halo.restartShell()
                }
            }
        }
    }
}
