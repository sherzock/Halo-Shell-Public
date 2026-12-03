pragma Singleton
// Plugins (2026-12-03, v2 the same day): what ~/.config/halo/plugins holds, as tools/plugins.py checked it (only
// valid ones come here, with `enabled` from settings plugins.off). A plugin nobody installed or turned on is
// never loaded: no memory, no timers, no trace in the bar, the desktop, the panels or Settings.
//   list            [{id, name, description, bundled, enabled, bar?, desktop?, panel?, app?, keys, settings, handles}]
//   bad             [{id, error}]: folders that are not valid plugins (Settings → Plugins says why)
//   available       [{id, name, description}]: what HALO ships and isn't installed
//   on(kind)        the enabled plugins that have a bar / desktop / panel / app
//   find(id), url(id) (its bar module's URL), handler(job) (the enabled plugin with a panel that handles job)
//   cfg(id)         its settings: plugins.ID.KEY over the defaults of its plugin.json (live)
// Read at start and on `quickshell ipc -c halo call halo plugins` (plugins.py sync, after any change).
// HALO_NO_PLUGINS=1 leaves them all out (halo plugin cost, debugging).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: pl
    // off: HALO_NO_PLUGINS=1, or safe mode (the way out of a broken plugin, too)
    readonly property bool off: (Quickshell.env("HALO_NO_PLUGINS") || "") === "1" || safeFile.loaded
                                || (Quickshell.env("HALO_SKIP") || "").split(",").indexOf("plugins") >= 0
    FileView { id: safeFile; path: Quickshell.env("HOME") + "/.local/state/halo/safe-mode"; blockLoading: true; printErrors: false }
    property var list: []
    property var bad: []
    property var available: []
    property bool loaded: false
    function rescan() { if (!off) scanP.running = true }
    function find(id) { return list.find(p => p.id === id) || null }
    function url(id) { const p = find(id); return p && p.bar ? p.bar.url : "" }
    function on(kind) { return off ? [] : list.filter(p => p.enabled && !!p[kind]) }
    function handler(job) { const p = off ? null : list.find(p => p.enabled && p.panel && p.handles.indexOf(job) >= 0); return p ? p.id : "" }
    function cfg(id) {
        const p = find(id), o = (Sys.cfg("plugins") || {})[id] || {}, out = {}
        if (p) for (const s of p.settings) out[s.key] = o[s.key] !== undefined ? o[s.key] : s["default"]
        return out
    }
    Proc {
        id: scanP
        part: "plugins"
        running: !pl.off
        command: ["python3", Quickshell.shellDir + "/tools/plugins.py", "json"]
        stdout: StdioCollector { onStreamFinished: {
            try { const j = JSON.parse(text); pl.list = j.ok || []; pl.bad = j.bad || []; pl.available = j.available || []; pl.loaded = true }
            catch (e) { scanP.bad(e, text) } } }
    }
}
