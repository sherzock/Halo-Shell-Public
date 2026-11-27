pragma Singleton
// Sys (2026-11-24): the old rice's plumbing that HALO reuses as-is — settings.json (the same file the old
// Settings menu edits: bar.clock24, notifications.*, sounds.*, region.date…), the UI sounds
// (~/.config/hypr/sounds, same rules as hypr/scripts/sound.sh) and the paths of the old backends.
// Backends stay where they are until PLAN phase 9 moves them into HALO.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Qt.labs.folderlistmodel

Singleton {
    id: sys
    readonly property string home: Quickshell.env("HOME")
    readonly property real startedAt: Date.now()
    // the screen of the focused monitor (2026-11-26): panels open there, not always on the first one
    readonly property var focusedScreen: {
        const m = Hyprland.focusedMonitor, ss = Quickshell.screens
        for (let i = 0; i < ss.length; i++) if (m && ss[i].name === m.name) return ss[i]
        return ss[0] || null
    }   // the shell's start (Sys loads with the first part)
    readonly property string run: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    readonly property string scripts: home + "/.config/waybar/scripts"     // historical name: the backends
    readonly property string hyprScripts: home + "/.config/hypr/scripts"

    // ---- state files in $XDG_RUNTIME_DIR (2026-11-26): FileView.watchChanges misses a file that is created
    // later or replaced by rename (how the backends write them), so parts polled them every 2–3 s. One watch
    // on the folder instead (inotify through FolderListModel, no process): `runFilesChanged` fires after any of
    // these files appears, is replaced or goes; parts reload their FileView on it.
    signal runFilesChanged()
    property FolderListModel _runWatch: FolderListModel {
        folder: "file://" + sys.run
        nameFilters: ["hypr-privacy.json", "hypr-timer.json", "lofi-mode"]
        showDirs: false; showHidden: true; showOnlyReadable: true
        onStatusChanged: if (status === FolderListModel.Ready) sys.runFilesChanged()
    }

    // ---- settings.json (watched) ----
    property var settings: ({})
    FileView {
        id: settingsFile
        path: sys.home + "/.config/hypr/settings.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { sys.settings = JSON.parse(text()) } catch (e) {} }
    }
    function cfg(section) { return settings[section] || {} }

    // ---- demo (2026-11-25, tools/readme-*.sh): public screenshots show a sample identity — user "halo",
    // no city, no VPN server. On with HALO_DEMO=1 (standalone parts: the lock preview) or `demo set true`.
    property bool demo: Quickshell.env("HALO_DEMO") === "1"
    readonly property string demoUser: "halo"
    IpcHandler {
        target: "demo"
        function set(on: bool): void { sys.demo = on }
    }

    // ---- commands ----
    function sh(cmd) { Quickshell.execDetached(["sh", "-c", cmd]) }
    function script(name, ...args) { Quickshell.execDetached([scripts + "/" + name].concat(args)) }

    // ---- motion (2026-11-26): ui.reduce_motion (Hyprland already honoured it; now the shell too) and ui.lite
    // (lite mode: no blur / shadows in Hyprland, no cava, decorative motion frozen). Ambient reads `still`.
    readonly property bool reduceMotion: (settings.ui || {}).reduce_motion === true
    readonly property bool lite: (settings.ui || {}).lite === true
    readonly property bool still: reduceMotion || lite

    // ---- workspaces (2026-11-26): workspaces.shown = slots the bar always shows (1–10, default 4);
    // workspaces.names = "code, web, chat" (comma-separated, by number; empty = the number)
    readonly property int wsShown: Math.max(1, Math.min(10, Number((settings.workspaces || {}).shown) || 4))
    readonly property var wsNames: String((settings.workspaces || {}).names || "").split(",").map(x => x.trim())
    function wsName(id) { return id > 0 && wsNames[id - 1] ? wsNames[id - 1] : String(id) }

    // ---- sounds: sounds.enabled / sounds.volume (%), and one switch per kind (2026-11-26; the same table is
    // in hypr/scripts/sound.sh): ui, notify, modes, devices, lock, welcome. A kind that is off stays silent.
    function soundKind(name) {
        return /^(open|close|click|hover|select)$/.test(name) ? "ui"
             : /^(notify|critical|timer-done|privacy-alert)$/.test(name) ? "notify"
             : /-(on|off)$/.test(name) ? "modes"
             : /^(device-in|device-out|volume-\d+)$/.test(name) ? "devices"
             : /^(lock|unlock)$/.test(name) ? "lock"
             : /^welcome/.test(name) ? "welcome" : ""
    }
    function sound(name) {
        const s = settings.sounds || {}
        if (s.enabled === false) return
        const kind = soundKind(name)
        if (kind && s[kind] === false) return
        const vol = (s.volume === undefined ? 50 : s.volume) / 100
        Quickshell.execDetached(["pw-play", "--volume", String(vol), home + "/.config/hypr/sounds/" + name + ".wav"])
    }

    // ---- time formatting shared by bar, island, notifications ----
    readonly property bool clock24: (settings.bar || {}).clock24 === true
    function hm(d) {
        const h = d.getHours(), m = String(d.getMinutes()).padStart(2, "0")
        return clock24 ? String(h).padStart(2, "0") + ":" + m : ((h % 12) || 12) + ":" + m
    }
    function ampm(d) { return clock24 ? "" : d.getHours() < 12 ? "AM" : "PM" }
    function isoDate(d) { return Qt.formatDate(d, "yyyy.MM.dd") }
    function mmss(t) {
        t = Math.max(0, Math.round(t))
        return (t >= 3600 ? Math.floor(t / 3600) + ":" : "") + String(Math.floor(t % 3600 / 60)).padStart(2, "0") + ":" + String(t % 60).padStart(2, "0")
    }
}
