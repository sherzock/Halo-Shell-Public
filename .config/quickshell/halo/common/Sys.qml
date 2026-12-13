pragma Singleton
// Sys (2026-11-24): the old rice's plumbing that HALO reuses as-is — settings.json (the same file the old
// Settings menu edits: bar.clock24, notifications.*, sounds.*, region.date…), the UI sounds
// (~/.config/hypr/sounds, same rules as hypr/scripts/sound.sh) and the paths of the backends.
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
    readonly property string hyprScripts: home + "/.config/hypr/scripts"
    // HALO's own tools (2026-12-03): found from this file, so a HALO installed or tried elsewhere (quickshell -p,
    // a copy) runs its own copy and not ~/.config/quickshell/halo's
    readonly property string halo: String(Qt.resolvedUrl("..")).replace(/^file:\/\//, "").replace(/\/$/, "")
    readonly property string tools: halo + "/tools"
    // the backends (2026-12-03: moved here from ~/.config/waybar/scripts, which stays as a link for what still
    // calls the old path: root's installed helpers, a session started before the move)
    readonly property string backends: halo + "/backends"

    // ---- state files in $XDG_RUNTIME_DIR (2026-11-26): FileView.watchChanges misses a file that is created
    // later or replaced by rename (how the backends write them), so parts polled them every 2–3 s. One watch
    // on the folder instead (inotify through FolderListModel, no process): `runFilesChanged` fires after any of
    // these files appears, is replaced or goes; parts reload their FileView on it.
    signal runFilesChanged()
    property FolderListModel _runWatch: FolderListModel {
        folder: "file://" + sys.run
        nameFilters: ["hypr-privacy.json", "hypr-timer.json", "lofi-mode", "halo-binds.json"]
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
        // a typo while editing by hand keeps the last good settings and says so
        onLoaded: { try { sys.settings = JSON.parse(text()) } catch (e) { if (text().trim()) sys.problem("shell", "settings.json is not valid JSON: the last good settings stay", String(e)) } }
    }
    function cfg(section) { return settings[section] || {} }
    // where the windows' outer edge sits from the reserved area (2026-12-13): Hyprland's gaps_out + border, in
    // logical px (not HALO's scale). Panels that drop from the bar (hub, notifications) start a clear step past
    // it, so their edge never lines up with — or crosses — the windows' edge as they open.
    readonly property real winEdge: {
        const g = (settings.hypr || {}).general || {}
        const go = Number(g.gaps_out), b = Number(g.border_size)
        return (go >= 0 && String(g.gaps_out) !== "" ? go : 16) + (b >= 0 && String(g.border_size) !== "" ? b : 1)
    }

    // ---- keybindings (2026-11-30): hints on screen show the keys really bound — Settings → Keys can rebind
    // any action or make Alt the main modifier (try.sh does), and fixed "SUPER + O" text was then wrong.
    // hyprland.lua's apply_binds() writes $XDG_RUNTIME_DIR/halo-binds.json: { mod, binds: [{desc, keys}] }.
    property var bindKeys: ({})            // description → current keys ("SUPER + SHIFT + D", "none")
    property string bindMod: "SUPER"
    FileView {
        id: bindsFile
        path: sys.run + "/halo-binds.json"
        printErrors: false
        onLoaded: {
            try {
                const j = JSON.parse(text()), m = {}
                for (const b of j.binds || []) m[b.desc] = b.keys
                sys.bindKeys = m; sys.bindMod = j.mod || "SUPER"
            } catch (e) { sys.problem("common", "halo-binds.json unreadable", String(e)) }
        }
    }
    onRunFilesChanged: bindsFile.reload()
    // key("Privacy: Menu (mic, camera, DNS shield)", "SUPER + O") → "ALT + O" when Alt is the modifier;
    // compact: "SUPER⇧D", "SUPER Y" (the KeyCap style). "" when the action has no key.
    function key(desc, fallback, compact) {
        let k = bindKeys[desc]
        if (k === undefined) k = (fallback || "").replace(/SUPER/g, bindMod)
        if (!k || k === "none") return ""
        return compact ? k.replace(/ \+ SHIFT \+ /g, "⇧").replace(/ \+ /g, " ") : k
    }

    // ---- demo (2026-11-25, tools/readme-*.sh): public screenshots show a sample identity — user "halo",
    // no city, no VPN server. On with HALO_DEMO=1 (standalone parts: the lock preview) or `demo set true`.
    property bool demo: Quickshell.env("HALO_DEMO") === "1"
    readonly property string demoUser: "halo"
    IpcHandler {
        target: "demo"
        function set(on: bool): void { sys.demo = on }
    }
    IpcHandler {   // `quickshell ipc -c halo call problems note PART WHAT` — scripts can report too (2026-11-28)
        target: "problems"
        function note(part: string, what: string): void { sys.problem(part, what, "") }
    }

    // ---- commands ----
    // ---- problems (2026-11-28): one place where things that went wrong are written down, so an empty panel
    // can be explained. Each goes to the shell's log (console.warn reaches the journal) at most once per 10 min
    // per part + what, and to $XDG_RUNTIME_DIR/halo-problems.log (last 200, survives a crash): `halo problems`.
    property var _problemAt: ({})
    function problem(part, what, detail) {
        const key = part + "|" + what, now = Date.now()
        if (_problemAt[key] && now - _problemAt[key] < 600000) return
        _problemAt[key] = now
        const d = String(detail === undefined ? "" : detail).trim().split("\n").filter(l => l.trim()).slice(-3).join(" | ").slice(0, 300)
        console.warn("[halo] " + part + ": " + what + (d ? " — " + d : ""))
        Quickshell.execDetached(["sh", "-c", 'f="$1/halo-problems.log"; printf "%s\t%s\t%s\t%s\n" "$(date +%T)" "$2" "$3" "$4" >> "$f"; tail -n 200 "$f" > "$f.t" && mv "$f.t" "$f"',
                                 "sh", run, String(part), String(what), d])
    }
    // a data file that doesn't parse (2026-12-03): the part starts empty and its next save would write over it, so
    // a copy goes next to it (FILE.broken-DATE) before that can happen, and it shows in `halo problems`. A missing
    // or empty file is just "nothing yet" and says nothing.
    function unreadable(part, path, text, err) {
        if (String(text || "").trim() === "") return
        problem(part, path.replace(home, "~") + " is not valid JSON: a copy was kept as .broken-…", String(err))
        Quickshell.execDetached(["sh", "-c", 'cp -n "$1" "$1.broken-$(date +%F-%H%M%S)"', "sh", path])
    }
    function sh(cmd) { Quickshell.execDetached(["sh", "-c", cmd]) }
    function script(name, ...args) { Quickshell.execDetached([backends + "/" + name].concat(args)) }

    // ---- motion (2026-11-26): ui.reduce_motion (Hyprland already honoured it; now the shell too) and ui.lite
    // (lite mode: no blur / shadows in Hyprland, no cava, decorative motion frozen). Ambient reads `still`.
    readonly property bool reduceMotion: (settings.ui || {}).reduce_motion === true
    readonly property bool lite: (settings.ui || {}).lite === true
    readonly property bool still: reduceMotion || lite

    // ---- workspaces (2026-11-26): workspaces.shown = slots the bar always shows (1–10, default 4);
    // workspaces.names = "code, web, chat" (comma-separated, by number; empty = the number)
    readonly property int wsShown: Math.max(1, Math.min(10, Number((settings.workspaces || {}).shown) || 4))
    readonly property var wsNames: String((settings.workspaces || {}).names || "").split(",").map(x => x.trim())
    // a workspace "has windows" for the desktop / the horizon (2026-12-10) only when one of them is tiled: floating
    // ones (a pin, a calculator, a picture-in-picture) sit on top of the desktop without hiding it. A window Hyprland
    // hasn't described yet (just opened, lastIpcObject still empty) doesn't count until the resync reads it: counted
    // as tiled, a floating one made the widgets blink out for that instant (the user, 2026-12-10). A tiled one covers
    // the desktop anyway, so the ~100 ms before it counts can't be seen.
    function hasTiled(ws) {
        if (!ws) return false
        const ts = ws.toplevels.values
        for (let i = 0; i < ts.length; i++) { const o = ts[i].lastIpcObject; if (o && o.floating === false) return true }
        return false
    }
    // a media title / artist on one line (2026-12-11): some players send line breaks or runs of spaces inside
    // them, and the island, the music panel and the hub drew two lines on top of each other in a one-line slot
    function oneLine(s) { return String(s || "").replace(/[\s\u2028\u2029]+/g, " ").trim() }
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
