// Bar (2026-11-24): HALO top bar + dynamic island (mockup 02). Part of the HALO shell; bar/shell.qml runs
// it alone. Behaviour ported from the old bar/Bar.qml; the look is new (DESIGN.md "Bar" / "Island").
//
//   [go] ●○○·  01 / app  ılıl        ( island )        LOFI GAME… MIC  A.VOL 64  B.BAT 84%  N.3
// (2026-11-25: no NET / PRIV slots — the user's call; Wi-Fi lives in the hub, privacy opens from the hub)
//
// Left: [go] = power menu (the old POWER slot; right-click = launcher). Workspace orbs: one 18 px orb travels
// between the slots with a light trail (2026-11-25), active 18 px orb,
// occupied 14 px ring, empty 10 px ring; click focuses, right-click opens setups (as before). Then the
// workspace number / focused app, and cava (only while something plays, stops 4 s after — as before).
// Right: active modes as inverted chips (REC and PANIC red), then A.–D. and N.:
//   A. network (click: wifi menu)  B. volume (scroll ±5, middle mute, click audio menu)
//   C. battery (click battery menu) D. privacy: mic / cam / screen in use, red (middle: mute mic)
//   N. notifications count or DND (click centre, right-click DND)
// The old menus are still the old rice's scripts (waybar/scripts/*-menu.sh) until the hub (phase 4).
//
// Island: idle = clock + date; a running REC, timer or lofi replaces the clock while it lasts. Events
// flash it for a moment: track change / play-pause, volume · mic · brightness · charger (from the OSD
// part via Shared.flash), modes on/off, mic / camera / screen-share in use. Hover keeps a flash open.
// Click: music menu on a music flash, calendar otherwise; scroll = volume. Width glides (.55 s overshoot).
//
// Hidden while the monitor's active workspace has a fullscreen window (checked here; the old
// hyprland.lua `bar setHidden` IPC still works and is OR-ed in). Layer Top + namespace "bar" so the
// existing Hyprland rules (blur, order) apply. The bar takes no keyboard focus: everything it opens has
// a Super bind, as in the old rice.
//
// Layout (2026-11-30, Settings → Bar & desktop): top / bottom / left / right, edge / floating / compact, the
// modules of each end in any order or hidden, workspaces as orbs / numbers / both — see "layout" below. On a side
// bar the island stands up (VIsland), volume / battery get a level line, the workspace number stays upright.
//
// IPC (same names as the old rice, so scripts only change `-c rice` → `-c halo` at cut-over):
//   bar setHidden BOOL | refresh          island demo music|volume|charge|mode|rec|timer|lofi|off
pragma ComponentBehavior: Bound
import QtQuick
import Qt.labs.folderlistmodel
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import "../common"

Scope {
    id: root
    Component.onCompleted: Shared.barLoaded = true
    Component.onDestruction: { Shared.barLoaded = false; Shared.barReach = 0 }
    Binding { target: Shared; property: "barEdge"; value: root.pos }
    Binding { target: Shared; property: "barReach"; value: root.gapOut + root.ov + root.thick }

    // ================= state =================
    property bool ipcHidden: false
    readonly property bool fsFocused: !!Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.hasFullscreen
    onFsFocusedChanged: Shared.barHidden = ipcHidden || fsFocused
    onIpcHiddenChanged: Shared.barHidden = ipcHidden || fsFocused

    SystemClock { id: clock; precision: SystemClock.Minutes }
    FileView { id: safeFile; path: Theme.stateDir + "/safe-mode"; printErrors: false; blockLoading: true }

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
    readonly property var browserRe: /firefox|zen|chrom|brave|vivaldi|opera|plasma-browser|edge/i
    function isBrowser(p) { return browserRe.test(p.identity + " " + p.dbusName + " " + p.desktopEntry) }
    readonly property var player: {
        let best = null, br = -1
        for (const p of Mpris.players.values) {
            const r = (isBrowser(p) ? 0 : 2) + (p.isPlaying ? 1 : 0)
            if (r > br) { best = p; br = r }
        }
        return best
    }
    readonly property bool playing: player !== null && player.isPlaying
    readonly property string trackKey: player ? player.trackTitle + "\n" + player.trackArtist : ""
    onTrackKeyChanged: if (playing && player.trackTitle) flash("music", {}, 4500)
    onPlayingChanged: if (player && player.trackTitle) flash("music", {}, 1500)

    // --- cava: only while something plays; stops 4 s after (the bars fall flat first) ---
    readonly property bool anyPlaying: Mpris.players.values.some(p => p.isPlaying)
    property bool cavaWanted: anyPlaying
    onAnyPlayingChanged: if (anyPlaying) { cavaStop.stop(); cavaWanted = true } else cavaStop.restart()
    readonly property int cavaBars: 12
    readonly property var cavaFlat: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    Timer { id: cavaStop; interval: 4000; onTriggered: { root.cavaWanted = false; root.cava = root.cavaFlat } }
    property var cava: cavaFlat
    readonly property real cavaLevel: cava.reduce((a, v) => a + v, 0) / (cavaBars * 16)   // 0–1, for the glow
    property string cavaRaw: ""
    Process {
        id: cavaProc
        command: ["cava", "-p", Sys.home + "/.config/quickshell/halo/bar/cava.conf"]   // 12 bars, ascii 0–16, 30 fps
        running: (Sys.cfg("bar").cava !== false) && !Sys.lite && !Shared.barHidden && root.cavaWanted
        stdout: SplitParser {
            onRead: (l) => {
                if (l === root.cavaRaw) return
                root.cavaRaw = l
                root.cava = l.trim().split(/[ ;]/).filter(v => v !== "").slice(0, root.cavaBars).map(v => Math.max(0, Math.min(16, parseInt(v) || 0)))
            }
        }
    }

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
    Process {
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
    IpcHandler {
        target: "bar"
        function setHidden(h: bool): void { root.ipcHidden = h }
        function refresh(): void { recCheck.poll(); modeWatch.scan(); ghostFile.reload(); timerFile.reload() }
        function caps(): void { capsDelay.restart() }
        // what each bar holds right now (2026-11-30, for debugging the layout): zones, their size, each module
        function layout(): string {
            return JSON.stringify({ pos: root.pos, style: root.barStyle, start: root.startMods, end: root.endMods,
                bars: barsV.instances.map(b => b.describe()) })
        }
    }

    // ================= layout (2026-11-30, settings bar.* / workspaces.style) =================
    // Position: top (default) | bottom | left | right. On the sides the bar is a column: the orbs stack, and the
    // island, the window name and cava turn a quarter (they read bottom-up on the left, top-down on the right,
    // like a book's spine); A.VOL 62 becomes two lines. Style: edge (along the screen edge, as before) |
    // floating (a Panel off the edge, with the blueprint overshoot lines like every HALO panel) | compact
    // (thinner, smaller island). Modules: two zones (start = left / top, end = right / bottom), each in the order
    // of bar.start / bar.end (unknown ids dropped, missing ones appended); bar.hidden hides any of them or the
    // island; cava keeps its own switch (bar.cava, shared with the old rice). Workspaces: orbs | numbers | both.
    // Plugins (2026-12-03, common/Plugins.qml): "plugin:ID" in bar.start / bar.end loads that plugin's QML by URL
    // in the module's slot, with `halo` (plugCtx) set on it. Only placed ones load; an unknown or broken one
    // leaves no gap.
    readonly property var barCfg: Sys.cfg("bar")
    readonly property string pos: ["top", "bottom", "left", "right"].indexOf(barCfg.position) >= 0 ? barCfg.position : "top"
    readonly property bool vert: pos === "left" || pos === "right"
    readonly property string barStyle: ["edge", "floating", "compact"].indexOf(barCfg.style) >= 0 ? barCfg.style : "edge"
    readonly property bool floating: barStyle === "floating"
    readonly property bool compact: barStyle === "compact"
    readonly property real thick: Theme.s(vert ? (compact ? 50 : 60) : (compact ? 34 : Theme.barHeight))   // across the bar
    readonly property real islandH: Theme.s(compact ? 24 : Theme.islandHeight)
    readonly property real ov: floating ? Theme.s(Theme.overshootLen) : 0   // room for the overshoot lines
    readonly property real gapOut: floating ? Theme.s(4) : 0                // + ov = the floating panel's distance from the edge
    readonly property real pad: Theme.s(vert ? 16 : floating ? 18 : Theme.barPad)
    readonly property real turn: pos === "left" ? -90 : 90
    readonly property string wsStyle: ["orbs", "numbers", "both"].indexOf(Sys.cfg("workspaces").style) >= 0 ? Sys.cfg("workspaces").style : "orbs"
    readonly property var hiddenMods: Array.isArray(barCfg.hidden) ? barCfg.hidden : []
    function shown(id) { return hiddenMods.indexOf(id) < 0 && (id !== "cava" || (barCfg.cava !== false && !Sys.lite)) }
    readonly property var known: ({ start: ["go", "workspaces", "window", "cava"], end: ["modes", "volume", "battery", "notifications"] })
    function isPlug(id) { return typeof id === "string" && id.startsWith("plugin:") }
    function zone(z) {
        const ok = id => known[z].indexOf(id) >= 0 || (isPlug(id) && Plugins.url(id.slice(7)) !== "" && Plugins.find(id.slice(7)).kind === "bar")
        const want = Array.isArray(barCfg[z]) ? barCfg[z].filter((id, i, a) => ok(id) && a.indexOf(id) === i) : []
        return want.concat(known[z].filter(id => want.indexOf(id) < 0)).filter(id => shown(id))
    }
    // a module with nothing to show right now takes no room (no battery on a desktop, no mode on)
    readonly property bool anyMode: recStart > 0 || panicOn || lofiOn || gameOn || focusOn || awakeOn || ghostOn || privWord !== ""
    function present(id) { return id === "battery" ? !!hasBattery : id === "modes" ? anyMode : true }
    // what a plugin sees of the bar (live: it follows the position / style)
    readonly property QtObject plugCtx: QtObject {
        readonly property var theme: Theme
        readonly property var sys: Sys
        readonly property bool vertical: root.vert
        readonly property string edge: root.pos
        readonly property real thick: root.thick
        readonly property bool compact: root.compact
        function s(n) { return Theme.s(n) }
    }
    readonly property var startMods: zone("start")
    readonly property var endMods: zone("end")

    // ================= look =================
    component Mono: Text {
        property real size: Theme.fsMeta
        font.family: Theme.mono
        font.pixelSize: Theme.s(size)
        color: Theme.soft
        renderType: Text.NativeRendering
        verticalAlignment: Text.AlignVCenter
    }
    // a horizontal piece, turned a quarter on a side bar. The piece is the first child, placed at 0,0 (no anchors)
    component Turn: Item {
        id: tn
        default property alias content: inner.data
        readonly property Item kid: inner.children.length ? inner.children[0] : null
        implicitWidth: !kid ? 0 : root.vert ? kid.height : kid.width
        implicitHeight: !kid ? 0 : root.vert ? kid.width : kid.height
        Item {
            id: inner
            width: tn.kid ? tn.kid.width : 0; height: tn.kid ? tn.kid.height : 0
            anchors.centerIn: parent
            rotation: root.vert ? root.turn : 0
        }
    }
    // a zone of modules: a row, or a column on a side bar
    component Zone: Grid {
        columns: root.vert ? 1 : 64
        spacing: Theme.s(root.vert ? 14 : 16)
        horizontalItemAlignment: Grid.AlignHCenter
        verticalItemAlignment: Grid.AlignVCenter
    }
    component Dot: Item {
        width: Theme.s(13); height: Theme.s(14)
        Rectangle {
            anchors.centerIn: parent
            width: Theme.s(7); height: width; radius: width / 2
            color: Theme.alarm
            opacity: pulse.on ? 1 : 0.25
            Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutSine } }
        }
    }
    // "A.VOL 62": letter + label in glow, value soft; two lines on a side bar
    component Slot: Item {
        id: sl
        property string letter: ""
        property string label: ""
        property string value: ""
        property bool alarm: false
        property bool dot: false
        property real level: -1          // 0–1: a thin level line under the value on a side bar (-1 = none)
        signal leftClicked()
        signal rightClicked()
        signal middleClicked()
        signal scrolled(int dir)
        implicitWidth: root.vert ? root.thick : hrow.implicitWidth
        implicitHeight: root.vert ? vcol.implicitHeight + Theme.s(6) : root.thick
        Row {
            id: hrow
            visible: !root.vert
            anchors.verticalCenter: parent.verticalCenter
            Mono { text: sl.letter + "."; color: Theme.glow; font.weight: Font.Medium }
            Dot { visible: sl.dot }
            Mono { text: sl.label + (sl.value !== "" ? " " + sl.value : ""); color: sl.alarm ? Theme.alarmSoft : Theme.soft }
        }
        Column {
            id: vcol
            visible: root.vert
            anchors.centerIn: parent
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                Mono { text: sl.letter + "." + sl.label; color: Theme.glow; font.weight: Font.Medium; size: 10 }
            }
            Row {
                anchors.horizontalCenter: parent.horizontalCenter
                Dot { visible: sl.dot }
                Mono { text: sl.value; color: sl.alarm ? Theme.alarmSoft : Theme.soft; size: 10 }
            }
            // the level, as the island draws it: a hairline track, the fill in the accent (red when alarming)
            Item {
                visible: sl.level >= 0
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.thick * 0.46; height: Theme.s(6)
                Rectangle {
                    y: Theme.s(4); width: parent.width; height: Math.max(1, Theme.s(2))
                    color: Qt.alpha(Theme.glow, 0.15)
                    Rectangle {
                        height: parent.height
                        width: parent.width * Math.max(0, Math.min(1, sl.level))
                        Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: sl.alarm ? Theme.alarm : Theme.peri }
                            GradientStop { position: 1; color: sl.alarm ? Theme.alarmSoft : Theme.glow }
                        }
                    }
                }
            }
        }
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
            cursorShape: Qt.PointingHandCursor
            onClicked: (e) => e.button === Qt.RightButton ? sl.rightClicked() : e.button === Qt.MiddleButton ? sl.middleClicked() : sl.leftClicked()
            onWheel: (w) => sl.scrolled(w.angleDelta.y > 0 ? 1 : -1)
        }
    }
    // slow pulse for the red dots (2 changes/s, not an animation at the refresh rate)
    QtObject {
        id: pulse
        property bool on: true
        property Timer t: Timer {
            interval: 800; repeat: true
            running: root.micApps.length + root.camApps.length + root.screenApps.length > 0 || root.recStart > 0 || root.demoRec
            onTriggered: pulse.on = !pulse.on
            onRunningChanged: pulse.on = true
        }
    }
    // island faces: only one visible; each is a Row centred in the pill
    component Face: Row {
        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
        height: parent ? parent.height : 0
        spacing: Theme.s(10)
    }
    component IT: Text {   // island text: soft mono on black (the island stays black on paper too)
        property real size: Theme.fsMeta
        property bool bright: false
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        font.family: Theme.mono; font.pixelSize: Theme.s(size)
        color: bright ? Theme.darkGlow : "#d6d3f0"
        elide: Text.ElideRight
    }
    component ModeChip: Rectangle {
        property string text: ""
        property bool alarm: false
        signal clicked()
        visible: false
        implicitWidth: t.implicitWidth + Theme.s(12)
        implicitHeight: Theme.s(18)
        color: alarm ? Theme.alarm : Theme.glow
        Mono { id: t; anchors.centerIn: parent; text: parent.text; color: Theme.night; font.weight: Font.Bold; size: 10.5 }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: parent.clicked() }
    }

    Variants {
        id: barsV
        model: Quickshell.screens
        PanelWindow {
            id: bar
            required property var modelData
            screen: modelData
            readonly property var mon: Hyprland.monitorFor(modelData)
            readonly property var ws: mon ? mon.activeWorkspace : null
            visible: !root.ipcHidden && !(ws && ws.hasFullscreen)

            WlrLayershell.namespace: "bar"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            anchors { top: root.pos !== "bottom"; bottom: root.pos !== "top"; left: root.pos !== "right"; right: root.pos !== "left" }
            margins { top: root.gapOut; bottom: root.gapOut; left: root.gapOut; right: root.gapOut }
            implicitHeight: root.vert ? 0 : root.thick + 2 * root.ov
            implicitWidth: root.vert ? root.thick + 2 * root.ov : 0
            // Hyprland adds the margin on the bar's edge; the overshoot room past the panel is not reserved
            exclusiveZone: root.thick + root.ov
            color: "transparent"

            function describe() {
                const z = g => ({ w: Math.round(g.width), h: Math.round(g.height), x: Math.round(g.x), y: Math.round(g.y),
                    kids: Array.from(g.children).map(c => (c.modelData || "?") + ":" + (c.visible ? "v" : "h") + ":" + (c.item ? Math.round(c.item.width) + "x" + Math.round(c.item.height) : "none")) })
                return { screen: bar.modelData.name, w: Math.round(bar.width), h: Math.round(bar.height), start: z(startZone), end: z(endZone) }
            }
            // ---------- the modules ----------
            function comp(id) {
                return ({ go: goC, workspaces: wsC, window: windowC, cava: cavaC, modes: modesC,
                          volume: volumeC, battery: batteryC, notifications: notifC })[id] || null
            }
            Component {
                id: goC
                Text {
                    text: "[go]"
                    font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: Theme.s(15)
                    font.letterSpacing: Theme.tracking(-0.02, Theme.s(15))
                    color: Theme.glow
                    MouseArea {
                        anchors.fill: parent; anchors.margins: -Theme.s(6)
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (e) => e.button === Qt.RightButton ? Sys.sh(Sys.hyprScripts + "/launcher.sh") : Sys.script("power-menu.sh")
                    }
                }
            }
            // workspaces: 1..max(Sys.wsShown (settings workspaces.shown, default 4), highest on this monitor).
            // Motion (2026-11-25): ONE orb travels between the slots instead of each slot swapping a ring for an
            // orb — the head glides (easeGlide, overshoot) and a soft light trail follows it a beat later (a comet
            // across the rings); it lands with a small swell. Rings resize / fade smoothly when a workspace fills
            // or empties, and new slots grow in. Along x on a top / bottom bar, along y on a side bar.
            // numbers: the slots are digits and an inverted chip travels instead of the orb; both: rings with
            // their digit, the orb carries the active one.
            Component {
                id: wsC
                Item {
                    id: wsBox
                    readonly property bool v: root.vert
                    readonly property string st: root.wsStyle
                    readonly property real cell: Theme.s(18)
                    implicitWidth: v ? cell : wsGrid.width
                    implicitHeight: v ? wsGrid.height : cell
                    // what follows slides when slots come and go, instead of jumping
                    Behavior on implicitWidth { enabled: !wsBox.v; NumberAnimation { duration: 360; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
                    Behavior on implicitHeight { enabled: wsBox.v; NumberAnimation { duration: 360; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
                    readonly property real step: cell + wsGrid.spacing
                    readonly property int activeIdx: bar.ws && bar.ws.id > 0 ? bar.ws.id - 1 : -1
                    // the head and the tail of the travelling light (slot centres along the bar, px)
                    property real head: Math.max(0, activeIdx) * step + cell / 2
                    property real tail: head
                    Behavior on head { NumberAnimation { duration: 320; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
                    Behavior on tail { NumberAnimation { duration: 560; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
                    onActiveIdxChanged: land.restart()
                    // slots that already existed: the Repeater rebuilds every slot when the count changes, and
                    // only the ones past the old count should grow in
                    property int settled: 0

                    Grid {
                        id: wsGrid
                        columns: wsBox.v ? 1 : 64
                        spacing: Theme.s(9)
                        readonly property var mine: Hyprland.workspaces.values.filter(w => w.id > 0 && (!w.monitor || !bar.mon || w.monitor === bar.mon))
                        readonly property int count: Math.max(Sys.wsShown, ...mine.map(w => w.id))
                        // what is drawn: grows at once, shrinks only after the orb has landed (else the row would
                        // pull in under the orb still travelling back from a far slot)
                        property int shown: count
                        onCountChanged: if (count > shown) shown = count; else shrink.restart()
                        Timer { id: shrink; interval: 620; onTriggered: wsGrid.shown = wsGrid.count }
                        onShownChanged: Qt.callLater(() => wsBox.settled = shown)
                        Component.onCompleted: Qt.callLater(() => wsBox.settled = shown)
                        Repeater {
                            model: wsGrid.shown
                            Item {
                                id: wsItem
                                required property int index
                                readonly property int wid: index + 1
                                readonly property bool active: bar.ws !== null && bar.ws.id === wid
                                readonly property bool used: wsGrid.mine.some(w => w.id === wid && w.toplevels.values.length > 0)
                                readonly property bool leaving: wid > wsGrid.count
                                width: wsBox.cell; height: wsBox.cell
                                // a new slot grows in
                                Component.onCompleted: if (index >= wsBox.settled) grow.start()
                                ParallelAnimation {
                                    id: grow
                                    NumberAnimation { target: wsItem; property: "scale"; from: 0.4; to: 1; duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeIsland }
                                    NumberAnimation { target: wsItem; property: "opacity"; from: 0; to: 1; duration: 300 }
                                }
                                RingBubble {
                                    visible: wsBox.st !== "numbers"
                                    anchors.centerIn: parent
                                    // the ring under the orb shrinks away as the orb arrives
                                    size: Theme.s(wsItem.active || wsItem.leaving ? 4 : wsBox.st === "both" ? 18 : wsItem.used ? 14 : 10)
                                    strokeAlpha: wsItem.active || wsItem.leaving ? 0 : wsItem.used ? 0.75 : 0.4
                                    Behavior on size { NumberAnimation { duration: 380; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeIsland } }
                                    Behavior on strokeAlpha { NumberAnimation { duration: 260 } }
                                }
                                Mono {
                                    visible: wsBox.st !== "orbs"
                                    anchors.centerIn: parent
                                    text: String(wsItem.wid % 10)
                                    size: wsBox.st === "both" ? 9 : 11
                                    font.weight: wsItem.used ? Font.Bold : Font.Normal
                                    // the active one is drawn by the travelling chip / orb
                                    opacity: wsItem.active ? 0 : 1
                                    color: wsItem.used ? Theme.glow : Theme.muted
                                }
                                MouseArea {
                                    anchors.fill: parent; anchors.margins: -Theme.s(4)
                                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: (e) => e.button === Qt.RightButton ? Sys.script("setups-menu.sh", "left")
                                                                                   : Hyprland.dispatch(`hl.dsp.focus({workspace=${wsItem.wid}})`)
                                }
                            }
                        }
                    }

                    // the trail: a capsule of soft light from the tail to the head, only while they differ
                    Rectangle {
                        readonly property real a: Math.min(wsBox.head, wsBox.tail)
                        readonly property real b: Math.max(wsBox.head, wsBox.tail)
                        readonly property real gap: b - a
                        readonly property real thin: Theme.s(10)
                        visible: wsBox.activeIdx >= 0 && gap > 1
                        x: wsBox.v ? (wsBox.cell - thin) / 2 : a - thin / 2
                        y: wsBox.v ? a - thin / 2 : (wsBox.cell - thin) / 2
                        width: wsBox.v ? thin : gap + thin
                        height: wsBox.v ? gap + thin : thin
                        radius: thin / 2
                        opacity: Math.min(1, gap / wsBox.step) * 0.55
                        gradient: Gradient {
                            orientation: wsBox.v ? Gradient.Vertical : Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.alpha(Theme.peri2, wsBox.head < wsBox.tail ? 0.9 : 0) }
                            GradientStop { position: 1; color: Qt.alpha(Theme.peri2, wsBox.head < wsBox.tail ? 0 : 0.9) }
                        }
                    }
                    Orb {
                        id: wsOrb
                        visible: wsBox.activeIdx >= 0 && wsBox.st !== "numbers"
                        size: wsBox.cell; mid: 0.35
                        x: wsBox.v ? 0 : wsBox.head - width / 2
                        y: wsBox.v ? wsBox.head - height / 2 : 0
                        // squashed along the motion while it travels, round again when it lands
                        readonly property real stretch: Math.min(0.35, Math.abs(wsBox.head - wsBox.tail) / wsBox.step * 0.25)
                        readonly property real squash: Math.min(0.18, Math.abs(wsBox.head - wsBox.tail) / wsBox.step * 0.12)
                        transform: Scale {
                            origin.x: wsOrb.width / 2; origin.y: wsOrb.height / 2
                            xScale: wsBox.v ? 1 - wsOrb.squash : 1 + wsOrb.stretch
                            yScale: wsBox.v ? 1 + wsOrb.stretch : 1 - wsOrb.squash
                        }
                        Mono {
                            visible: wsBox.st === "both"
                            anchors.centerIn: parent
                            text: String((wsBox.activeIdx + 1) % 10); size: 9; font.weight: Font.Bold; color: Theme.ink
                        }
                    }
                    // numbers: an inverted chip travels with the active digit in it
                    Rectangle {
                        id: wsChip
                        visible: wsBox.activeIdx >= 0 && wsBox.st === "numbers"
                        width: wsBox.cell; height: wsBox.cell
                        x: wsBox.v ? 0 : wsBox.head - width / 2
                        y: wsBox.v ? wsBox.head - height / 2 : 0
                        color: Theme.glow
                        Mono { anchors.centerIn: parent; text: String((wsBox.activeIdx + 1) % 10); size: 11; font.weight: Font.Bold; color: Theme.night }
                    }
                    // the landing: one swell of the orb's glow
                    SequentialAnimation {
                        id: land
                        PauseAnimation { duration: 200 }
                        NumberAnimation { target: wsOrb; property: "pulse"; to: 1; duration: 160; easing.type: Easing.OutQuad }
                        NumberAnimation { target: wsOrb; property: "pulse"; to: 0; duration: 520; easing.type: Easing.InOutQuad }
                    }
                }
            }
            Component {
                id: windowC
                // "01 / kitty"; on a side bar the number stands upright in glow (it is short) over a hairline,
                // and only the app name runs turned. A named workspace keeps its name in the turned text.
                Item {
                    id: wnd
                    // Hyprland.activeToplevel is empty until the first focus change: use the Wayland one (as before)
                    readonly property var tl: ToplevelManager.activeToplevel
                    readonly property bool empty: !bar.ws || bar.ws.toplevels.values.length === 0
                    readonly property string app: !empty && tl && tl.activated ? String(tl.appId).replace(/^.*\./, "").toLowerCase() : "desktop"
                    readonly property int wid: bar.ws ? bar.ws.id : 1
                    readonly property bool named: Sys.wsName(wid) !== String(wid)
                    readonly property string wsLabel: named ? Sys.wsName(wid) : String(wid).padStart(2, "0")
                    implicitWidth: root.vert ? vcolW.implicitWidth : hW.width
                    implicitHeight: root.vert ? vcolW.implicitHeight : hW.height
                    Mono {
                        id: hW
                        visible: !root.vert
                        text: wnd.wsLabel + " / " + wnd.app
                        width: Math.min(implicitWidth, Theme.s(240)); elide: Text.ElideRight
                    }
                    Column {
                        id: vcolW
                        visible: root.vert
                        spacing: Theme.s(6)
                        Mono {
                            visible: !wnd.named
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: wnd.wsLabel; color: Theme.glow; font.weight: Font.Bold; size: 11
                        }
                        Rectangle { visible: !wnd.named; anchors.horizontalCenter: parent.horizontalCenter; width: Theme.s(12); height: 1; color: Qt.alpha(Theme.glow, 0.3) }
                        Turn {
                            anchors.horizontalCenter: parent.horizontalCenter
                            Mono {
                                text: wnd.named ? wnd.wsLabel + " / " + wnd.app : wnd.app
                                width: Math.min(implicitWidth, Theme.s(150)); elide: Text.ElideRight
                            }
                        }
                    }
                }
            }
            // cava (2026-11-25, redrawn — the user asked for "a gradient and nicer bars"): 12 round-capped bars
            // that grow from the midline both ways, each a vertical gradient of the accent — bright core (orbMid,
            // the orb's colour) → lilac → peri at the tips — over a faint glow that breathes with the level.
            // Heights follow cava's 30 fps frames directly. Silent: a row of dim dots. Click → the music menu.
            Component {
                id: cavaC
                Turn {
                    Item {
                        id: cavaBox
                        width: cavaRow.width; height: Theme.s(20)
                        readonly property color core: Theme.light ? Theme.peri : Theme.orbMid
                        readonly property color mid: Theme.light ? Theme.peri2 : Theme.lilac
                        readonly property color tip: Qt.alpha(Theme.light ? Theme.lilac : Theme.peri, 0.55)
                        Glow {
                            anchors.centerIn: parent
                            width: parent.width * 1.8; height: Theme.s(40)
                            color: Theme.peri
                            strength: root.cavaWanted ? 0.03 + 0.14 * root.cavaLevel : 0
                            falloff: 1
                        }
                        Row {
                            id: cavaRow
                            spacing: Theme.s(2)
                            height: parent.height
                            Repeater {
                                model: root.cavaBars
                                Item {
                                    id: cb
                                    required property int index
                                    width: Theme.s(2.5); height: cavaRow.height
                                    // a little taller in the middle of the row, so even flat music has a shape
                                    readonly property real shape: 0.78 + 0.22 * Math.sin(Math.PI * (index + 0.5) / root.cavaBars)
                                    // no Behavior on h / on the glow's strength (2026-11-26): cava sends a new frame
                                    // every 33 ms, so a 90 ms animation never ended and Qt redrew the bar at the
                                    // monitor's 240 Hz while music played (~11 % CPU). cava's noise_reduction smooths.
                                    property real h: Math.max(width, cavaRow.height * shape * (root.cava[index] || 0) / 16)
                                    Rectangle {
                                        anchors.centerIn: parent
                                        width: parent.width; height: cb.h
                                        radius: width / 2
                                        opacity: root.cavaWanted ? 1 : 0.45
                                        Behavior on opacity { NumberAnimation { duration: 400 } }
                                        gradient: Gradient {
                                            GradientStop { position: 0.0; color: cavaBox.tip }
                                            GradientStop { position: 0.28; color: cavaBox.mid }
                                            GradientStop { position: 0.5; color: cavaBox.core }
                                            GradientStop { position: 0.72; color: cavaBox.mid }
                                            GradientStop { position: 1.0; color: cavaBox.tip }
                                        }
                                    }
                                }
                            }
                        }
                        MouseArea {
                            anchors.fill: parent; anchors.margins: -Theme.s(6)
                            cursorShape: Qt.PointingHandCursor
                            onClicked: Sys.script("music-menu.sh")   // a11y:ok the island / SUPER binds open it too
                        }
                    }
                }
            }
            Component {
                id: modesC
                Zone {
                    spacing: Theme.s(6)
                    ModeChip { text: "REC"; alarm: true; visible: root.recStart > 0; onClicked: Sys.script("record.sh") }
                    ModeChip { text: "PANIC"; alarm: true; visible: root.panicOn; onClicked: Sys.script("privacy-menu.sh") }
                    ModeChip { text: "LOFI"; visible: root.lofiOn; onClicked: Sys.script("lofi-mode.sh") }
                    ModeChip { text: "GAME"; visible: root.gameOn; onClicked: Sys.script("game-mode.sh") }
                    ModeChip { text: "FOCUS"; visible: root.focusOn && !root.lofiOn; onClicked: Sys.script("focus-mode.sh") }
                    ModeChip { text: "AWAKE"; visible: root.awakeOn; onClicked: Sys.script("awake-mode.sh") }
                    ModeChip { text: "GHOST"; visible: root.ghostOn; onClicked: Sys.script("privacy-menu.sh") }
                    // the PRIV slot is gone (2026-11-25): a red chip only while something listens / watches
                    ModeChip { text: root.privWord; alarm: true; visible: root.privWord !== ""; onClicked: Sys.script("privacy-menu.sh") }
                }
            }
            Component {
                id: volumeC
                Slot {
                    letter: "A"; label: "VOL"; value: root.muted ? "mute" : String(root.vol)
                    level: root.muted ? 0 : root.vol / 100
                    onScrolled: (dir) => Sys.sh("pactl set-sink-volume @DEFAULT_SINK@ " + (dir > 0 ? "+5%" : "-5%"))
                    onLeftClicked: Sys.script("audio-menu.sh")
                    onMiddleClicked: Sys.sh("pactl set-sink-mute @DEFAULT_SINK@ toggle")
                }
            }
            Component {
                id: batteryC
                Slot {
                    visible: root.hasBattery
                    letter: "B"; label: "BAT"; value: root.battPct + "%" + (root.plugged ? "+" : "")
                    alarm: !root.plugged && root.battPct <= 10
                    level: root.battPct / 100
                    onLeftClicked: Sys.script("battery-menu.sh")
                }
            }
            Component {
                id: notifC
                Item {
                    implicitWidth: root.vert ? root.thick : nTxt.implicitWidth + Theme.s(4)
                    implicitHeight: root.vert ? nTxt.implicitHeight + Theme.s(8) : root.thick
                    Mono {
                        id: nTxt
                        anchors.centerIn: parent
                        text: Shared.dnd ? "N.DND" : Shared.autoQuiet !== "" ? (root.vert ? "N.QT" : "N.QUIET") : "N." + Shared.notifCount
                        color: Theme.glow; font.weight: Font.Bold
                    }
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: (e) => Shared.notifRequest(e.button === Qt.RightButton ? "toggleDnd" : "toggleCenter")
                    }
                }
            }

            Item {
                id: frame
                anchors.fill: parent
                anchors.margins: root.ov

                // edge / compact: rgba(4,4,6,.9) at the screen edge → .4 inside + a 1 px hairline on the inner side
                // (blur: Hyprland rule "bar"); floating: a Panel with its overshoot lines
                Rectangle {
                    id: edgeBg
                    visible: !root.floating
                    anchors.fill: parent
                    readonly property bool flip: root.pos === "bottom" || root.pos === "right"
                    gradient: Gradient {
                        orientation: root.vert ? Gradient.Horizontal : Gradient.Vertical
                        GradientStop { position: 0; color: Qt.alpha(Theme.ink, edgeBg.flip ? 0.4 : 0.9) }
                        GradientStop { position: 1; color: Qt.alpha(Theme.ink, edgeBg.flip ? 0.9 : 0.4) }
                    }
                }
                Rectangle {
                    visible: !root.floating
                    x: root.pos === "left" ? parent.width - 1 : 0
                    y: root.pos === "top" ? parent.height - 1 : 0
                    width: root.vert ? 1 : parent.width
                    height: root.vert ? parent.height : 1
                    color: Qt.alpha(Theme.glow, 0.14)
                }
                Panel { visible: root.floating; anchors.fill: parent; padding: 0; fill: Qt.alpha(Theme.ink, 0.8) }

                // everything but the panel's overshoot lines is cut at the bar's edge: the island's glow and cava's
                // spilled past a floating / compact bar (2026-11-30)
                Item {
                    id: clipBox
                    anchors.fill: parent
                    clip: true

                // ---------- start (left / top) ----------
                // placed by x / y, not by anchors that switch with the position: Qt doesn't re-apply an anchor
                // when another one is removed in the same change, and the zones stayed off screen (y -559)
                // after left → top (2026-11-30)
                Zone {
                    id: startZone
                    x: root.vert ? (parent.width - width) / 2 : root.pad
                    y: root.vert ? root.pad : (parent.height - height) / 2
                    Repeater {
                        model: root.startMods
                        Loader { id: ld; required property string modelData; visible: root.present(ld.modelData)
                                 sourceComponent: root.isPlug(modelData) ? null : bar.comp(modelData)
                                 source: root.isPlug(modelData) ? Plugins.url(modelData.slice(7)) : ""
                                 onLoaded: if (root.isPlug(modelData) && item) item.halo = root.plugCtx }
                    }
                }

                // ---------- island ----------
                // safe mode (2026-11-24, mockup 14c): the island gives its place to an inverted SAFE MODE chip
                Island {
                    visible: !root.vert && !safeFile.loaded && root.shown("island")
                    anchors.centerIn: parent
                }
                VIsland {
                    visible: root.vert && !safeFile.loaded && root.shown("island")
                    anchors.centerIn: parent
                }
                Turn {
                    visible: safeFile.loaded
                    anchors.centerIn: parent
                    Rectangle {
                        width: safeT.width + Theme.s(16); height: Theme.s(18)
                        color: Theme.glow
                        Text { id: safeT; anchors.centerIn: parent; text: "SAFE MODE"; font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: Theme.s(Theme.fsMeta); color: Theme.ink }
                    }
                }

                // ---------- end (right / bottom) ----------
                Zone {
                    id: endZone
                    x: root.vert ? (parent.width - width) / 2 : parent.width - width - root.pad
                    y: root.vert ? parent.height - height - root.pad : (parent.height - height) / 2
                    Repeater {
                        model: root.endMods
                        Loader { id: ld2; required property string modelData; visible: root.present(ld2.modelData)
                                 sourceComponent: root.isPlug(modelData) ? null : bar.comp(modelData)
                                 source: root.isPlug(modelData) ? Plugins.url(modelData.slice(7)) : ""
                                 onLoaded: if (root.isPlug(modelData) && item) item.halo = root.plugCtx }
                    }
                }
                }
            }
        }
    }

    // ================= island =================
    component Island: Item {
        id: isl
        readonly property string mode: root.islandMode
        readonly property Item face: mode === "music" ? musicF : mode === "level" ? levelF : mode === "charge" ? chargeF
                                   : mode === "mode" ? modeF : mode === "rec" ? recF : mode === "timer" ? timerF
                                   : mode === "lofi" ? lofiF : clockF
        height: root.islandH
        width: Math.max(Theme.s(160), face.implicitWidth + Theme.s(36))
        Behavior on width { NumberAnimation { duration: Theme.durIsland; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeIsland } }

        // entrance of a new face: from +4 px and transparent (isl-in .45 s)
        onFaceChanged: { content.opacity = 0; content.y = Theme.s(4); enter.restart() }
        ParallelAnimation {
            id: enter
            NumberAnimation { target: content; property: "opacity"; to: 1; duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
            NumberAnimation { target: content; property: "y"; to: 0; duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
        }

        RectangularShadow {
            anchors.fill: pill
            radius: pill.radius
            blur: Theme.s(22)
            color: Qt.alpha(Theme.peri, isl.mode === "rec" || (isl.mode === "mode" && root.flashData.alarm) ? 0 : 0.3)
        }
        // the outline as a vector path (2026-11-25): Rectangle's border at the 1.25 output scale fell between
        // device pixels on the straight runs (dimmer, spread over two rows) but not on the round ends, which
        // looked brighter. The curve renderer antialiases the whole stroke the same way.
        Shape {
            z: 1
            anchors.fill: pill
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeWidth: 1
                strokeColor: isl.mode === "rec" || (isl.mode === "mode" && root.flashData.alarm) ? Qt.alpha(Theme.alarm, 0.7) : Qt.alpha(Theme.darkGlow, 0.3)
                PathRectangle { x: 0.5; y: 0.5; width: pill.width - 1; height: pill.height - 1; radius: (pill.height - 1) / 2 }
            }
        }
        Rectangle {
            id: pill
            anchors.fill: parent
            radius: height / 2
            color: "#000000"     // the island is always black, also on paper (mockup 06)
            clip: true
            Item {
                id: content
                width: parent.width; height: parent.height
                Face {
                    id: clockF
                    visible: isl.face === clockF
                    // time, am/pm and date on ONE baseline (2026-11-25: centring each box left the mono date
                    // lower than the display-face time)
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s(4)
                        Text {
                            id: hmT
                            anchors.verticalCenter: parent.verticalCenter
                            text: Sys.hm(clock.date)
                            font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: Theme.s(15)
                            font.letterSpacing: Theme.tracking(-0.02, Theme.s(15))
                            color: Theme.darkGlow
                        }
                        IT { anchors.verticalCenter: undefined; anchors.baseline: hmT.baseline; text: Sys.ampm(clock.date); size: 10; bright: true; font.weight: Font.Medium; visible: text !== "" }
                        Item { width: Theme.s(6); height: 1 }
                        IT { anchors.verticalCenter: undefined; anchors.baseline: hmT.baseline; text: Sys.isoDate(clock.date) }
                    }
                }
                Face {
                    id: musicF
                    visible: isl.face === musicF
                    Orb { size: Theme.s(16); anchors.verticalCenter: parent.verticalCenter; glowReach: 0.5; variant: "peri" }
                    IT {
                        bright: true
                        text: root.player ? (root.player.isPlaying ? "" : "❚❚  ") + (root.player.trackTitle || "") : ""
                        width: Math.min(implicitWidth, Theme.s(200))
                    }
                    IT { text: root.player ? root.player.trackArtist || "" : ""; width: Math.min(implicitWidth, Theme.s(120)) }
                }
                Face {
                    id: levelF
                    visible: isl.face === levelF
                    readonly property var d: root.flashData
                    IT { bright: true; text: ({ volume: "VOL", mic: "MIC", brightness: "BRI" })[levelF.d.kind] || "" }
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.s(120); height: Theme.s(4)
                        color: Qt.alpha(Theme.darkGlow, 0.18)
                        Rectangle {
                            height: parent.height
                            width: parent.width * Math.max(0, Math.min(1, (levelF.d.value || 0) / 100))
                            Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: "#6b6ef5" }
                                GradientStop { position: 1; color: "#f4f2ff" }
                            }
                        }
                    }
                    IT { text: levelF.d.label || ""; color: levelF.d.muted ? Theme.alarmSoft : "#d6d3f0" }
                }
                Face {
                    id: chargeF
                    visible: isl.face === chargeF
                    readonly property var mon: Hyprland.focusedMonitor
                    Shape {   // bolt (mockup svg 10×14)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.s(10); height: Theme.s(14)
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            scale: Qt.size(Theme.scale, Theme.scale)
                            strokeWidth: -1; strokeColor: "transparent"
                            fillColor: root.plugged ? "#c9c4ff" : "#a9a6c8"
                            PathSvg { path: "M6 0L0 8h4l-1 6l7-9H6z" }
                        }
                    }
                    IT { bright: true; text: root.battPct + "%" }
                    IT {
                        readonly property var hz: chargeF.mon && chargeF.mon.lastIpcObject ? Math.round(chargeF.mon.lastIpcObject.refreshRate || 0) : 0
                        text: (root.plugged ? "AC" : "battery") + (hz ? " · " + hz + " Hz" : "")
                              + " · " + (["power-saver", "balanced", "performance"][PowerProfiles.profile] || "")
                    }
                }
                Face {
                    id: modeF
                    visible: isl.face === modeF
                    Rectangle {
                        visible: !!root.flashData.alarm
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.s(8); height: width; radius: width / 2
                        color: Theme.alarm
                    }
                    IT { bright: true; text: root.flashData.title || ""; font.weight: Font.Bold }
                    IT { text: root.flashData.sub || ""; width: Math.min(implicitWidth, Theme.s(260)) }
                }
                Face {
                    id: recF
                    visible: isl.face === recF
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.s(9); height: width; radius: width / 2
                        color: Theme.alarm
                        opacity: pulse.on ? 1 : 0.25
                        Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutSine } }
                    }
                    IT { bright: true; text: "REC" }
                    IT { text: Sys.mmss(root.recStart > 0 ? root.nowS - root.recStart : 12) + (root.recRegion ? " · region" : " · screen") }
                }
                Face {
                    id: timerF
                    visible: isl.face === timerF
                    readonly property real total: root.timerState ? root.timerState.total || 1 : 1500
                    readonly property real remain: root.timerState ? root.timerLeft : 1453
                    Shape {   // ring that drains
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.s(16); height: width
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: Qt.alpha(Theme.darkGlow, 0.25); strokeWidth: Theme.stroke(1.5); fillColor: "transparent"
                            PathAngleArc { centerX: Theme.s(8); centerY: Theme.s(8); radiusX: Theme.s(6.5); radiusY: Theme.s(6.5); startAngle: 0; sweepAngle: 360 }
                        }
                        ShapePath {
                            strokeColor: "#c9c4ff"; strokeWidth: Theme.stroke(1.5); fillColor: "transparent"; capStyle: ShapePath.FlatCap
                            PathAngleArc {
                                centerX: Theme.s(8); centerY: Theme.s(8); radiusX: Theme.s(6.5); radiusY: Theme.s(6.5)
                                startAngle: -90; sweepAngle: 360 * Math.max(0, Math.min(1, timerF.remain / timerF.total))
                            }
                        }
                    }
                    IT { bright: true; text: (root.timerState && root.timerState.label ? root.timerState.label : "TIMER").toUpperCase() }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Sys.mmss(timerF.remain) + (root.timerState && root.timerState.paused !== null && root.timerState.paused !== undefined ? " ❚❚" : "")
                        font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: Theme.s(14)
                        color: Theme.darkGlow
                    }
                }
                Face {
                    id: lofiF
                    visible: isl.face === lofiF
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.s(8); height: width; radius: width / 2
                        color: Theme.warm
                    }
                    IT { bright: true; text: root.lofiRadio ? "LOFI RADIO" : "LOFI" }
                    IT { text: "focus · warm light" }
                }
            }
        }
        HoverHandler { onHoveredChanged: root.islandHovered = hovered }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: Sys.script(isl.mode === "music" ? "music-menu.sh" : "calendar-menu.sh")
            onWheel: (w) => Sys.sh("pactl set-sink-volume @DEFAULT_SINK@ " + (w.angleDelta.y > 0 ? "+5%" : "-5%"))
        }
    }

    // ================= vertical island (2026-11-30) =================
    // On a side bar the island stands up instead of lying turned: the same black capsule, its faces stacked —
    // the time as hours over minutes (display face), then the day over the month; volume / mic / brightness as
    // an upright level filling from the bottom; REC and the timer with their time; the charger with its bolt.
    // Only long words (a track, a mode's title) run turned inside the capsule. Same state, hover and clicks as
    // the island.
    component VT: Text {   // a line of the upright island, centred
        property real size: 9
        property bool big: false
        property bool bright: false
        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
        horizontalAlignment: Text.AlignHCenter
        font.family: big ? Theme.display : Theme.mono
        font.weight: big ? Font.ExtraBold : Font.Normal
        font.pixelSize: Theme.s(big ? 15 : size)
        font.letterSpacing: big ? Theme.tracking(-0.02, Theme.s(15)) : 0
        color: big || bright ? Theme.darkGlow : "#d6d3f0"
    }
    component VFace: Column {
        anchors.centerIn: parent
        spacing: Theme.s(4)
    }
    component VWords: Turn {   // long words, turned, inside the capsule
        id: vw
        property string text: ""
        property bool bright: false
        property bool bold: false
        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
        Text {
            text: vw.text
            width: Math.min(implicitWidth, Theme.s(170)); elide: Text.ElideRight
            font.family: Theme.mono; font.pixelSize: Theme.s(Theme.fsMeta)
            font.weight: vw.bold ? Font.Bold : Font.Normal
            color: vw.bright ? Theme.darkGlow : "#d6d3f0"
        }
    }
    component VIsland: Item {
        id: vis
        readonly property string mode: root.islandMode
        readonly property Item face: mode === "music" ? vMusic : mode === "level" ? vLevel : mode === "charge" ? vCharge
                                   : mode === "mode" ? vMode : mode === "rec" ? vRec : mode === "timer" ? vTimer
                                   : mode === "lofi" ? vLofi : vClock
        readonly property bool alarm: mode === "rec" || (mode === "mode" && !!root.flashData.alarm)
        readonly property var months: ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
        width: root.islandH
        height: Math.max(Theme.s(90), face.implicitHeight + Theme.s(30))
        Behavior on height { NumberAnimation { duration: Theme.durIsland; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeIsland } }
        onFaceChanged: { vcontent.opacity = 0; venter.restart() }
        NumberAnimation { id: venter; target: vcontent; property: "opacity"; to: 1; duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }

        RectangularShadow { anchors.fill: vpill; radius: vpill.radius; blur: Theme.s(22); color: Qt.alpha(Theme.peri, vis.alarm ? 0 : 0.3) }
        Shape {   // the outline as a path, as the island's (even stroke at fractional scales)
            z: 1
            anchors.fill: vpill
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"; strokeWidth: 1
                strokeColor: vis.alarm ? Qt.alpha(Theme.alarm, 0.7) : Qt.alpha(Theme.darkGlow, 0.3)
                PathRectangle { x: 0.5; y: 0.5; width: vpill.width - 1; height: vpill.height - 1; radius: (vpill.width - 1) / 2 }
            }
        }
        Rectangle {
            id: vpill
            anchors.fill: parent
            radius: width / 2
            color: "#000000"     // always black, also on paper (mockup 06)
            clip: true
            Item {
                id: vcontent
                anchors.fill: parent
                VFace {
                    id: vClock
                    visible: vis.face === vClock
                    readonly property var hm: Sys.hm(clock.date).split(":")
                    VT { big: true; text: vClock.hm[0] || "" }
                    VT { big: true; text: vClock.hm[1] || ""; topPadding: -Theme.s(5) }
                    VT { text: Sys.ampm(clock.date); size: 8; bright: true; visible: text !== "" }
                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: Theme.s(10); height: 1; color: Qt.alpha(Theme.darkGlow, 0.3) }
                    VT { text: String(clock.date.getDate()).padStart(2, "0"); size: 10; bright: true }
                    VT { text: vis.months[clock.date.getMonth()]; size: 8 }
                }
                VFace {
                    id: vMusic
                    visible: vis.face === vMusic
                    spacing: Theme.s(8)
                    Orb { anchors.horizontalCenter: parent.horizontalCenter; size: Theme.s(14); glowReach: 0.5; variant: "peri" }
                    VWords { bright: true; text: root.player ? (root.player.isPlaying ? "" : "❚❚  ") + (root.player.trackTitle || "") : "" }
                }
                VFace {
                    id: vLevel
                    visible: vis.face === vLevel
                    spacing: Theme.s(6)
                    readonly property var d: root.flashData
                    VT { bright: true; size: 8; text: ({ volume: "VOL", mic: "MIC", brightness: "BRI" })[vLevel.d.kind] || "" }
                    Rectangle {   // fills from the bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Theme.s(4); height: Theme.s(64)
                        color: Qt.alpha(Theme.darkGlow, 0.18)
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width
                            height: parent.height * Math.max(0, Math.min(1, (vLevel.d.value || 0) / 100))
                            Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                            gradient: Gradient {
                                GradientStop { position: 0; color: "#f4f2ff" }
                                GradientStop { position: 1; color: "#6b6ef5" }
                            }
                        }
                    }
                    VT { size: 9; text: vLevel.d.label || ""; color: vLevel.d.muted ? Theme.alarmSoft : "#d6d3f0" }
                }
                VFace {
                    id: vCharge
                    visible: vis.face === vCharge
                    Shape {   // bolt (mockup svg 10×14)
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Theme.s(10); height: Theme.s(14)
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            scale: Qt.size(Theme.scale, Theme.scale)
                            strokeWidth: -1; strokeColor: "transparent"
                            fillColor: root.plugged ? "#c9c4ff" : "#a9a6c8"
                            PathSvg { path: "M6 0L0 8h4l-1 6l7-9H6z" }
                        }
                    }
                    VT { bright: true; size: 10; text: root.battPct + "%" }
                    VT { size: 8; text: root.plugged ? "AC" : "BAT" }
                }
                VFace {
                    id: vMode
                    visible: vis.face === vMode
                    spacing: Theme.s(8)
                    Rectangle {
                        visible: !!root.flashData.alarm
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Theme.s(8); height: width; radius: width / 2
                        color: Theme.alarm
                    }
                    VWords { bright: true; bold: true; text: root.flashData.title || "" }
                }
                VFace {
                    id: vRec
                    visible: vis.face === vRec
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Theme.s(9); height: width; radius: width / 2
                        color: Theme.alarm
                        opacity: pulse.on ? 1 : 0.25
                        Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutSine } }
                    }
                    VT { bright: true; size: 9; text: "REC" }
                    VT { size: 8.5; text: Sys.mmss(root.recStart > 0 ? root.nowS - root.recStart : 12) }
                }
                VFace {
                    id: vTimer
                    visible: vis.face === vTimer
                    readonly property real total: root.timerState ? root.timerState.total || 1 : 1500
                    readonly property real remain: root.timerState ? root.timerLeft : 1453
                    Shape {   // ring that drains
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Theme.s(16); height: width
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: Qt.alpha(Theme.darkGlow, 0.25); strokeWidth: Theme.stroke(1.5); fillColor: "transparent"
                            PathAngleArc { centerX: Theme.s(8); centerY: Theme.s(8); radiusX: Theme.s(6.5); radiusY: Theme.s(6.5); startAngle: 0; sweepAngle: 360 }
                        }
                        ShapePath {
                            strokeColor: "#c9c4ff"; strokeWidth: Theme.stroke(1.5); fillColor: "transparent"; capStyle: ShapePath.FlatCap
                            PathAngleArc {
                                centerX: Theme.s(8); centerY: Theme.s(8); radiusX: Theme.s(6.5); radiusY: Theme.s(6.5)
                                startAngle: -90; sweepAngle: 360 * Math.max(0, Math.min(1, vTimer.remain / vTimer.total))
                            }
                        }
                    }
                    VT { bright: true; size: 8.5; font.weight: Font.Bold; text: Sys.mmss(vTimer.remain) }
                    VT { size: 8; visible: !!root.timerState && root.timerState.paused !== null && root.timerState.paused !== undefined; text: "❚❚" }
                }
                VFace {
                    id: vLofi
                    visible: vis.face === vLofi
                    spacing: Theme.s(8)
                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: Theme.s(8); height: width; radius: width / 2; color: Theme.warm }
                    VWords { bright: true; text: root.lofiRadio ? "LOFI RADIO" : "LOFI" }
                }
            }
        }
        HoverHandler { onHoveredChanged: root.islandHovered = hovered }
        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: Sys.script(vis.mode === "music" ? "music-menu.sh" : "calendar-menu.sh")
            onWheel: (w) => Sys.sh("pactl set-sink-volume @DEFAULT_SINK@ " + (w.angleDelta.y > 0 ? "+5%" : "-5%"))
        }
    }
}
