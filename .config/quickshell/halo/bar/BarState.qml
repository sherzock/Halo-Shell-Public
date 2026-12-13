// BarState (2026-12-03, split out of Bar.qml): what the bar and the island show — audio, battery, the modes,
// privacy, the timer, recording, the player — and the island's state: which face it shows (islandMode), the
// flashes (flash / modeFlash, from events here and from the OSD through Shared.flash), Caps Lock / layout, the
// demo, and IPC `island`. One per shell; Bar.qml makes it (`st`), the islands read it. No drawing here.
pragma ComponentBehavior: Bound
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import "../common"

Scope {
    id: root
    property bool ipcHidden: false
    readonly property bool fsFocused: !!Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.hasFullscreen
    property bool tucked: false          // auto-hide: the focused screen's bar is away (Bar.qml, 2026-12-13)
    onFsFocusedChanged: Shared.barHidden = ipcHidden || fsFocused || tucked
    onIpcHiddenChanged: Shared.barHidden = ipcHidden || fsFocused || tucked
    onTuckedChanged: { Shared.barHidden = ipcHidden || fsFocused || tucked; Shared.barTucked = tucked }

    readonly property SystemClock clock: SystemClock { precision: SystemClock.Minutes }

    // --- audio ---
    readonly property var sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: [root.sink] }
    readonly property int vol: sink && sink.audio ? Math.round(sink.audio.volume * 100) : 0
    readonly property bool muted: sink && sink.audio ? sink.audio.muted : false

    // --- battery ---
    readonly property var batt: UPower.displayDevice
    readonly property int battPct: batt && batt.ready ? Math.round(batt.percentage * 100) : 0
    readonly property bool plugged: !UPower.onBattery
    readonly property bool hasBattery: batt && batt.ready && batt.isLaptopBattery

    // --- modes (2026-11-27: in-process, was bar-state.py — one Python process, ~15 MB, for six flags) ---
    // The mode scripts keep one flag file each in $XDG_RUNTIME_DIR (awake-until lives as long as the awake unit,
    // awake-mode.sh's ExecStopPost); a FolderListModel watches them (inotify, no process). Ghost mode: ghost.json.
    FolderListModel {
        id: modeWatch
        folder: "file://" + Sys.run
        nameFilters: ["game-mode", "focus-mode", "lofi-mode", "hypr-panic", "awake-until"]
        showDirs: false
        property var names: []
        function scan() { const n = []; for (let i = 0; i < count; i++) n.push(get(i, "fileName")); names = n; lofiFile.reload() }
        onCountChanged: scan()
        onStatusChanged: if (status === FolderListModel.Ready) scan()
    }
    FileView { id: lofiFile; path: Sys.run + "/lofi-mode"; printErrors: false }
    FileView { id: ghostFile; path: Sys.home + "/.local/state/hypr-privacy/ghost.json"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    function has(n) { return modeWatch.names.indexOf(n) !== -1 }
    readonly property bool gameOn: has("game-mode")
    readonly property bool focusOn: has("focus-mode")
    readonly property bool lofiOn: has("lofi-mode")
    readonly property bool lofiRadio: { if (!lofiOn) return false; try { return !!JSON.parse(lofiFile.text()).stream } catch (e) { return false } }
    readonly property bool awakeOn: has("awake-until")
    readonly property bool ghostOn: { try { return JSON.parse(ghostFile.text()).on === true } catch (e) { return false } }
    readonly property bool panicOn: has("hypr-panic")

    // --- privacy (privacy-watch.py writes who uses mic / cam / screen) ---
    FileView {
        id: privFile
        path: Sys.run + "/hypr-privacy.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
    }
    Connections { target: Sys; function onRunFilesChanged() { privFile.reload(); timerFile.reload() } }   // rewritten by rename (Sys.runFilesChanged, 2026-11-26)
    readonly property var priv: { try { return JSON.parse(privFile.text()) } catch (e) { return {} } }
    readonly property var micApps: priv.mic || []
    readonly property var camApps: priv.cam || []
    readonly property var screenApps: priv.screen || []
    readonly property string privWord: screenApps.length ? "SCREEN" : camApps.length ? "CAM" : micApps.length ? "MIC" : ""

    // --- timer (timer.sh: the file exists while one runs) ---
    property var timerState: null
    FileView {
        id: timerFile
        path: Sys.run + "/hypr-timer.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.timerState = JSON.parse(text()) } catch (e) { root.timerState = null } }
        onLoadFailed: root.timerState = null
    }
    property real nowS: Date.now() / 1000
    Timer {
        interval: 1000; repeat: true; triggeredOnStart: true
        running: root.timerState !== null || root.recStart > 0
        onTriggered: root.nowS = Date.now() / 1000
    }
    readonly property real timerLeft: !timerState ? 0 : timerState.paused !== null && timerState.paused !== undefined ? timerState.paused
                                      : Math.max(0, timerState.end - nowS)

    // --- recording (record.sh writes "start<TAB>file" while recording) ---
    property real recStart: 0
    property bool recRegion: false
    FileView {
        id: recFile
        path: Sys.run + "/waybar-recording"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: recCheck.poll()
        onLoadFailed: root.recStart = 0
    }
    Process {
        id: recCheck
        function poll() { if (!running) running = true }
        command: ["pgrep", "-f", "^gpu-screen-recorder"]
        onExited: (code) => {
            const parts = (recFile.text() || "").split("\t"), start = parseInt(parts[0])
            root.recStart = code === 0 && start > 0 ? start : 0
            root.recRegion = /region/.test(parts.slice(1).join(" "))
        }
    }

    // --- music: like the music menu, prefer a player that is not the browser, then one that plays ---
    readonly property var player: Media.player   // common/Media.qml picks it
    readonly property bool playing: Media.playing
    readonly property string trackKey: player ? player.trackTitle + "\n" + player.trackArtist : ""
    onTrackKeyChanged: if (playing && player.trackTitle) flash("music", {}, 4500)
    onPlayingChanged: if (player && player.trackTitle) flash("music", {}, 1500)

    // ================= island state =================
    property string flashMode: ""
    property var flashData: ({})
    property bool armed: false            // at start every value arrives at once: no flashes
    Timer { interval: 2500; running: true; onTriggered: root.armed = true }
    property bool islandHovered: false
    Timer { id: flashTimer; onTriggered: if (root.islandHovered) restart(); else root.flashMode = "" }
    function flash(mode, data, ms) {
        if (!armed) return
        flashData = data || {}
        flashMode = mode
        flashTimer.interval = ms || 2500
        flashTimer.restart()
    }
    Connections {
        target: Shared
        function onFlash(kind, data) {
            root.flash(kind === "charge" ? "charge" : "level", Object.assign({ kind: kind }, data), kind === "charge" ? 3000 : 1500)
        }
    }
    // each mode has its sound (2026-11-26, tools/make-sounds.py build P): "off" is the same gesture backwards.
    // Only once `armed` (at start every state arrives at once: no flashes, no sounds).
    function modeFlash(title, sub, alarm, snd) {
        if (armed && snd) Sys.sound(snd)
        flash("mode", { title: title, sub: sub, alarm: !!alarm }, 2600)
    }
    onGameOnChanged: modeFlash(gameOn ? "GAME MODE ON" : "GAME MODE OFF", gameOn ? "performance · notifications held" : "back to normal", false, gameOn ? "game-on" : "game-off")
    onFocusOnChanged: if (!lofiOn) modeFlash(focusOn ? "FOCUS ON" : "FOCUS OFF", focusOn ? "dimmed windows · do not disturb" : "back to normal", false, focusOn ? "focus-on" : "focus-off")
    onAwakeOnChanged: modeFlash(awakeOn ? "AWAKE ON" : "AWAKE OFF", awakeOn ? "screen stays on" : "idle timers back", false, awakeOn ? "awake-on" : "awake-off")
    onGhostOnChanged: modeFlash(ghostOn ? "GHOST ON" : "GHOST OFF", ghostOn ? "vpn · dns · new mac · hostname" : "back to normal", false, ghostOn ? "ghost-on" : "ghost-off")
    onLofiOnChanged: { if (!lofiOn) modeFlash("LOFI OFF", "back to normal", false, "lofi-off"); else if (armed) Sys.sound("lofi-on") }
    onRecStartChanged: if (armed) Sys.sound(recStart > 0 ? "rec-on" : "rec-off")
    readonly property string micKey: micApps.join(",")
    readonly property string camKey: camApps.join(",")
    readonly property string screenKey: screenApps.join(",")
    onMicKeyChanged: if (micApps.length) modeFlash("MIC IN USE", micApps.join(", "), true, "privacy-alert")
    onCamKeyChanged: if (camApps.length) modeFlash("CAMERA ON", camApps.join(", "), true, "privacy-alert")
    onScreenKeyChanged: if (screenApps.length) modeFlash("SCREEN SHARED", screenApps.join(", ") + (priv.share_mode ? " · private" : ""), true, "privacy-alert")

    // Caps Lock and keyboard layout (2026-11-26, as caelestia): a short flash in the island. Caps Lock has no
    // Hyprland event: hyprland.lua binds Caps_Lock (non-consuming) to `bar caps`, which reads the state back
    // from `hyprctl devices`. The layout comes from Hyprland's activelayout event (once per change, not per device).
    property string capsWas: ""
    Timer { id: capsDelay; interval: 120; onTriggered: capsProc.running = true }
    Proc { part: "bar";
        id: capsProc
        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let on = false
                try { const ks = JSON.parse(text).keyboards || []; const m = ks.find(k => k.main) ; on = m ? m.capsLock : ks.some(k => k.capsLock) } catch (e) { return }
                root.modeFlash(on ? "CAPS LOCK ON" : "CAPS LOCK OFF", on ? "typing in capitals" : "back to normal", false, "")
            }
        }
    }
    property string layoutWas: ""
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name !== "activelayout") return
            const name = ev.data.slice(ev.data.indexOf(",") + 1)
            if (!name || name === root.layoutWas) return
            const first = root.layoutWas === ""
            root.layoutWas = name
            if (!first && root.armed) root.modeFlash("KEYBOARD", name.toLowerCase(), false, "")
        }
    }

    // demo (island demo …) — to show it off without waiting for events
    property bool demoRec: false
    property bool demoTimer: false
    property bool demoLofi: false
    readonly property string baseMode: recStart > 0 || demoRec ? "rec" : timerState || demoTimer ? "timer"
                                     : lofiOn || demoLofi ? "lofi" : "clock"
    readonly property string islandMode: flashMode || baseMode

    IpcHandler {
        target: "island"
        function demo(what: string): void {
            const was = root.armed; root.armed = true
            if (what === "rec") root.demoRec = !root.demoRec
            else if (what === "timer") root.demoTimer = !root.demoTimer
            else if (what === "lofi") root.demoLofi = !root.demoLofi
            else if (what === "off") { root.demoRec = root.demoTimer = root.demoLofi = false; root.flashMode = "" }
            else if (what === "volume") root.flash("level", { kind: "volume", value: 64, label: "64" }, 6000)
            else if (what === "charge") root.flash("charge", { value: 84, label: "84%", plugged: true }, 6000)
            else if (what === "mode") root.modeFlash("FOCUS ON", "dimmed windows · do not disturb")
            else root.flash(what, {}, 6000)
            root.armed = was
        }
        // a short notice from a script (2026-12-03: halo doctor --notify at login): the mode flash, 8 s
        function notice(title: string, sub: string, alarm: bool): void { root.flash("mode", { title: title, sub: sub, alarm: alarm }, 8000) }
    }

    // the island's music face hands its click to a plugin that handles "island-music" (the visualizer's panel)
    function openMusic() { const h = Plugins.handler("island-music"); if (h) Sys.script("qs-menu.sh", "plugin:" + h, "center") }

    // slow pulse for the red dots (2 changes/s, not an animation at the refresh rate)
    readonly property QtObject pulse: QtObject {
        id: pulse
        property bool on: true
        property Timer t: Timer {
            interval: 800; repeat: true
            running: root.micApps.length + root.camApps.length + root.screenApps.length > 0 || root.recStart > 0 || root.demoRec
            onTriggered: pulse.on = !pulse.on
            onRunningChanged: pulse.on = true
        }
    }

    // what IPC `bar refresh` / `bar caps` ask for
    function refresh() { recCheck.poll(); modeWatch.scan(); ghostFile.reload(); timerFile.reload() }
    function caps() { capsDelay.restart() }
}
