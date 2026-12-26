pragma ComponentBehavior: Bound
// Bridge (2026-12-26): what shell.qml needs from common/ (Sys, Theme, Plugins, PluginCtx), loaded like a part.
// shell.qml is loaded as "@common" and every part by file:// URL, and Qt counts those as two modules: a singleton
// used from shell.qml was a second copy of it (2026-11-26 note there). Uses had crept back in anyway — two
// Theme, two Sys (its IPC handlers registered twice), two Plugins scans, plugin settings from the wrong copy —
// and `halo fit` asked the copy no window had registered with. Loaded by URL from shell.qml, this file sees the
// same copies as the parts; shell.qml reaches common/ only through it.
import QtQuick
import Quickshell
import "../common"

Scope {
    id: bridge
    property var shell: null   // shell.qml's root (halo.on), set when it loads this

    // `halo fit`: what draws past the screen edges in the windows open now (common/FitProbe.qml)
    function fit() { return JSON.stringify(Sys.fitReport()) }
    // `halo plugins`: read ~/.config/halo/plugins again
    function rescanPlugins() { Plugins.rescan() }
    // `halo theme light|dark|toggle` (persisted in ~/.local/state/halo/theme, every part follows live)
    function theme(mode) {
        const m = mode === "toggle" ? (Theme.light ? "dark" : "light") : mode
        if (m !== "light" && m !== "dark") return "usage: theme light|dark|toggle"
        Theme.setMode(m)
        return m
    }
    readonly property string backends: Sys.backends

    // ---------- plugin panels (2026-12-03, moved from shell.qml) ----------
    // One LazyLoader per installed + enabled plugin with a panel (common/Plugins.qml), loaded on its first IPC call
    // like the on-demand parts; uninstalling or turning it off destroys it. The panel gets `halo`
    // (PluginCtx: its settings…) and keeps the parts' contract: an `ipc` object with toggle(ARG) / close().
    property var plugWoken: ({})
    property var plugSlots: ({})
    Instantiator {
        model: bridge.shell && bridge.shell.on("plugins") ? Plugins.on("panel") : []
        delegate: QtObject {
            id: slot
            required property var modelData
            readonly property PluginCtx ctx: PluginCtx { pid: slot.modelData.id }
            readonly property LazyLoader loader: LazyLoader {
                active: bridge.plugWoken[slot.modelData.id] === true
                source: slot.modelData.panel.url
                onItemChanged: if (item) item.halo = slot.ctx
            }
        }
        onObjectAdded: (i, o) => { const m = Object.assign({}, bridge.plugSlots); m[o.modelData.id] = o; bridge.plugSlots = m }
        onObjectRemoved: (i, o) => { const m = Object.assign({}, bridge.plugSlots); delete m[o.modelData.id]
                                     const w = Object.assign({}, bridge.plugWoken); delete w[o.modelData.id]; bridge.plugWoken = w; bridge.plugSlots = m }
    }
    function wakePlugin(id) {
        const s = plugSlots[id]
        if (!s) return null
        if (!plugWoken[id]) { const w = Object.assign({}, plugWoken); w[id] = true; plugWoken = w }
        return s.loader.item
    }
    function closePlugin(id) { const s = plugSlots[id]; if (s && s.loader.item && s.loader.item.ipc) s.loader.item.ipc.close() }
}
