pragma Singleton
// Plugins (2026-12-03): your own bar modules and desktop widgets, from ~/.config/halo/plugins (tools/plugins.py
// checks each folder; only the valid ones come here). The bar loads "plugin:ID" entries of bar.start / bar.end,
// the desktop the ids in desktop.plugins: a plugin nobody turned on is never loaded (no memory, no timers).
// Read at start and again on `quickshell ipc -c halo call halo plugins` (halo plugin enable / new does it).
// HALO_NO_PLUGINS=1 leaves them all out (halo plugin cost, safe mode-like debugging).
//   list         [{id, name, kind, url, description}]
//   bad          [{id, error}]: folders that are not valid plugins (Settings → Plugins says why)
//   url(id)      the entry's file:// URL, or "" when there is no such plugin
//   ofKind(kind) the plugins of one kind ("bar" | "desktop")
// Each plugin gets `halo` (see context()): the theme, the bar's orientation and thickness, a size function.
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: pl
    readonly property bool off: (Quickshell.env("HALO_NO_PLUGINS") || "") === "1"
    property var list: []
    property var bad: []
    function rescan() { if (!off) scanP.running = true }
    function find(id) { return list.find(p => p.id === id) || null }
    function url(id) { const p = find(id); return p ? p.url : "" }
    function ofKind(kind) { return list.filter(p => p.kind === kind) }
    Proc {
        id: scanP
        part: "plugins"
        running: !pl.off
        command: ["python3", Quickshell.shellDir + "/tools/plugins.py", "json"]
        stdout: StdioCollector { onStreamFinished: { try { const j = JSON.parse(text); pl.list = j.ok || []; pl.bad = j.bad || [] } catch (e) { scanP.bad(e, text) } } }
    }
}
