// Desktop (2026-11-24): the desktop layer (mockups 02 / 02b) — only while the primary monitor's workspace is
// empty. Part of the HALO shell; desktop/shell.qml runs it alone. Behaviour ported from the old
// desktop/Desktop.qml + Commits.qml (+ Notes.qml, in Notes.qml here):
//   [01] TIME     the clock (12 h + AM/PM, or 24 h from settings bar.clock24), long date + iso date
//   [02] PLAYING  the player (music players before browsers; browsers only for YouTube Music) and its
//                 synced lyrics (waybar/scripts/lyrics-backend.py: .lrc, cache, LRCLIB); lofi radio title
//   [03] COMMITS  12 months of your commits in every local repo (git-backend.py contrib, 10 min cache),
//                 levels by quartiles of your own busy days; today framed; weeks light up left → right
//   key hints (clickable: lofi, shelf, reply; the test notification went 2026-11-25) and the uptime
//   lofi (waybar/scripts/lofi-mode.sh writes $XDG_RUNTIME_DIR/lofi-mode): warm light + slow light dust
//   (mockup 02b, drawn by the wallpaper's horizon shader) instead of the old pixel rain; the clock and
//   the commits step back here.
// Dropped on purpose (CLAUDE.md): the live spinning X and the radar.
// Layers: "desktop-widget" (Bottom, no input) for all this; Notes.qml adds "desktop-notes" (input).
// Motion: lyrics glide .7 s; widgets rise 10 px when the desktop shows; commit weeks light up.
// IPC "desktop" keeps the old names: hideNotes BOOL (privacy-watch.py, panic.sh), setHidden BOOL, newNote.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Mpris
import "../common"

Scope {
    id: root
    readonly property var cfg: Sys.cfg("desktop") || {}
    readonly property bool enabled: cfg.enabled !== false
    readonly property bool clock24: (Sys.cfg("bar") || {}).clock24 === true

    // ---------- when ----------
    readonly property var scr: Quickshell.screens[0]
    readonly property var mon: scr ? Hyprland.monitorFor(scr) : null
    readonly property var ws: mon ? mon.activeWorkspace : null
    // HALO_FORCE_DESKTOP=1 (2026-12-03): shown without Hyprland too (the CI's headless display, the VM's screenshots)
    readonly property bool empty: Quickshell.env("HALO_FORCE_DESKTOP") === "1" || (ws !== null && ws.toplevels.values.length === 0)
    property bool forceHidden: false
    property bool notesHidden: false
    readonly property bool shown: enabled && empty && !forceHidden

    IpcHandler {
        target: "desktop"
        function hideNotes(h: bool): void { root.notesHidden = h }
        function setHidden(h: bool): void { root.forceHidden = h }
        function newNote(): void { notes.newNoteByKey() }
    }

    // ---------- clock ----------
    property date now: new Date()
    Timer { interval: 1000; repeat: true; running: root.shown; triggeredOnStart: true; onTriggered: root.now = new Date() }
    readonly property var dayNames: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    readonly property var monthNames: ["January", "February", "March", "April", "May", "June", "July", "August",
                                       "September", "October", "November", "December"]
    property real upSecs: 0
    FileView { id: upFile; path: "/proc/uptime"; printErrors: false }
    onNowChanged: { upFile.reload(); upSecs = parseFloat(upFile.text()) || upSecs }
    function hms(s) { s = Math.floor(s); return [Math.floor(s / 3600), Math.floor(s / 60) % 60, s % 60].map(n => String(n).padStart(2, "0")).join(":") }

    // ---------- player + lyrics ----------
    readonly property var browserRe: /firefox|zen|chrom|brave|vivaldi|opera|plasma-browser|edge/i
    function isBrowser(p) { return browserRe.test(p.identity + " " + p.dbusName + " " + p.desktopEntry) }
    function rank(p) { return (isBrowser(p) ? 0 : 2) + (p.isPlaying ? 1 : 0) }
    readonly property var player: {
        let best = null
        for (const p of Mpris.players.values) if (!best || rank(p) > rank(best)) best = p
        return best
    }
    readonly property bool playing: player !== null && player.isPlaying
    // a browser counts only on YouTube Music: a video is not a song
    readonly property bool lyricsAllowed: cfg.playing !== false && player !== null && player.trackTitle !== ""
        && (!isBrowser(player) || /music\.youtube\.com/.test(String(player.metadata["xesam:url"] || "")))
    readonly property bool music: playing && lyricsAllowed
    property var lyrics: []
    readonly property string trackKey: player ? player.trackArtist + "\n" + player.trackTitle : ""
    onTrackKeyChanged: { lyrics = []; lyricsWait.restart() }
    Component.onCompleted: lyricsWait.restart()
    Timer { id: lyricsWait; interval: 400; onTriggered: root.fetchLyrics() }
    function fetchLyrics() {
        if (!lyricsAllowed) return
        if (lyricsProc.running) { lyricsProc.again = true; return }
        lyricsProc.key = trackKey
        lyricsProc.command = ["python3", Sys.scripts + "/lyrics-backend.py", player.trackTitle, player.trackArtist,
                              player.trackAlbum || "", String(player.length > 0 ? player.length : 0),
                              String(player.metadata["xesam:url"] || "")]
        lyricsProc.running = true
    }
    Proc { part: "desktop";
        id: lyricsProc
        property string key
        property bool again: false
        stdout: StdioCollector { onStreamFinished: { try { if (lyricsProc.key === root.trackKey) root.lyrics = JSON.parse(text).lines || [] } catch (e) { lyricsProc.bad(e, text) } } }
        onExited: if (again) { again = false; root.fetchLyrics() }
    }
    property real pos: 0
    Timer {   // 10 Hz position only while lyrics are on screen; the text changes once a line
        running: root.shown && root.music && root.lyrics.length > 0
        interval: 100; repeat: true; triggeredOnStart: true
        onTriggered: { root.player.positionChanged(); root.pos = root.player.position }
    }
    readonly property int line: {
        let i = -1
        for (let k = 0; k < lyrics.length && lyrics[k].t <= pos + 0.15; k++) i = k
        return i
    }

    // ---------- lofi ----------
    FileView { id: lofiFile; path: Sys.run + "/lofi-mode"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    Connections { target: Sys; function onRunFilesChanged() { lofiFile.reload() } }   // created / removed by lofi-mode.sh (2026-11-26: was a 3 s poll)
    readonly property var lofi: { try { return JSON.parse(lofiFile.text()) } catch (e) { return null } }
    readonly property bool lofiOn: lofi !== null && lofi !== undefined
    property string lofiTitle: ""
    Proc { part: "desktop"; id: lofiTitleProc; command: [Sys.scripts + "/lofi-mode.sh", "title"]; stdout: StdioCollector { onStreamFinished: root.lofiTitle = text.trim() } }
    Timer {
        interval: 15000; repeat: true; triggeredOnStart: true
        running: root.shown && root.lofiOn && root.lofi.stream === true
        onTriggered: if (!lofiTitleProc.running) lofiTitleProc.running = true
    }

    // ---------- commits ----------
    property var contrib: ({})
    Proc { part: "desktop";
        id: contribProc
        command: ["python3", Sys.scripts + "/git-backend.py", "contrib"]
        stdout: StdioCollector { onStreamFinished: { try { root.contrib = JSON.parse(text).days || {} } catch (e) { contribProc.bad(e, text) } } }
    }
    Timer { interval: 600000; repeat: true; running: root.shown && root.cfg.commits !== false; triggeredOnStart: true; onTriggered: contribProc.running = true }

    Notes { id: notes; shown: root.empty && root.enabled && root.cfg.notes !== false && !root.notesHidden && !root.forceHidden
            lofiOn: root.lofiOn; screen: root.scr }

    // ================= the widget layer =================
    PanelWindow {
        id: win
        screen: root.scr
        visible: root.enabled
        WlrLayershell.namespace: "desktop-widget"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        mask: Region {}   // never takes input

        // mockup px → this screen: the mockup is 1440 × 900; the scale also fits the width left by a side bar (and
        // a narrower screen), so the right-hand widgets never run off it (2026-11-30)
        readonly property real u: Math.min(height / 900, (width - stage.anchors.leftMargin - stage.anchors.rightMargin) / 1440)
        function px(v) { return v * u }

        Item {
            id: stage
            anchors.fill: parent
            // the mockup's layout already leaves the top bar's strip; a bar on another edge pushes the widgets
            // off that edge by its reach (2026-11-30: a left / right bar sat over the clock / the commit grid)
            readonly property real reach: Shared.barLoaded ? Shared.barReach : 0
            anchors.leftMargin: Shared.barEdge === "left" ? reach : 0
            anchors.rightMargin: Shared.barEdge === "right" ? reach : 0
            anchors.bottomMargin: Shared.barEdge === "bottom" ? reach : 0
            Behavior on anchors.leftMargin { NumberAnimation { duration: 350; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
            Behavior on anchors.rightMargin { NumberAnimation { duration: 350; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
            Behavior on anchors.bottomMargin { NumberAnimation { duration: 350; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
            opacity: root.shown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: 350; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
            // widgets come up 10 px, staggered, each time the desktop shows
            property int gen: 0
            onVisibleChanged: if (visible) gen++

            component Widget: Item {
                id: wd
                property int delay: 0
                property real dim: 1          // lofi steps some widgets back; the entrance animates `enter`
                property real enter: 1
                opacity: enter * dim
                transform: Translate { id: wShift }
                Connections { target: stage; function onGenChanged() { wIn.restart() } }
                SequentialAnimation {
                    id: wIn
                    ScriptAction { script: { wd.enter = 0; wShift.y = win.px(10) } }
                    PauseAnimation { duration: wd.delay }
                    ParallelAnimation {
                        NumberAnimation { target: wd; property: "enter"; to: 1; duration: 600; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                        NumberAnimation { target: wShift; property: "y"; to: 0; duration: 600; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                    }
                }
            }

            // lofi's warm light + dust are drawn by the horizon shader (wallpaper), see horizon.frag

            // ---------- plugins (2026-12-03, common/Plugins.qml) ----------
            // the ids in desktop.plugins, stacked up from the bottom-left corner; each gets `halo` (the theme and
            // the desktop's scale). The desktop takes no input, so these only show.
            Widget {
                id: plugCol
                x: win.px(64); y: parent.height - height - win.px(118)   // above the key hints row
                width: childrenRect.width; height: childrenRect.height
                delay: 300
                readonly property var ids: Array.isArray(root.cfg.plugins) ? root.cfg.plugins.filter(id => {
                    const p = Plugins.find(id); return !!p && p.kind === "desktop" }) : []
                readonly property QtObject ctx: QtObject {
                    readonly property var theme: Theme
                    readonly property var sys: Sys
                    function s(n) { return win.px(n) }
                }
                Column {
                    spacing: win.px(28)
                    Repeater {
                        model: plugCol.ids
                        Loader {
                            required property string modelData
                            source: Plugins.url(modelData)
                            onLoaded: if (item) item.halo = plugCol.ctx
                        }
                    }
                }
            }

            // ---------- [01] TIME ----------   (desktop.clock, 2026-12-03)
            Widget {
                visible: root.cfg.clock !== false
                x: win.px(64); y: win.px(92)
                width: childrenRect.width; height: childrenRect.height
                dim: root.lofiOn ? 0.88 : 1
                Label { id: tl; text: "[01] TIME"; size: 10.5 * win.u / Theme.scale }
                Row {
                    id: clockRow
                    // Inter's line box leaves ~18 px above the digits at 188 px: pull up to the mockup's 14 px gap
                    anchors { top: tl.bottom; topMargin: -win.px(4) }
                    spacing: win.px(16)
                    Text {
                        id: big
                        text: root.clock24 ? Qt.formatTime(root.now, "HH:mm") : ((root.now.getHours() + 11) % 12 + 1) + ":" + String(root.now.getMinutes()).padStart(2, "0")
                        font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(188)
                        font.letterSpacing: Theme.tracking(-0.075, win.px(188))
                        lineHeight: 0.78
                        color: Theme.glow
                    }
                    Text {
                        visible: !root.clock24
                        anchors.baseline: big.baseline
                        text: root.now.getHours() < 12 ? "AM" : "PM"
                        font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft2
                    }
                }
                Row {
                    anchors { top: clockRow.bottom; topMargin: -win.px(22) }
                    spacing: win.px(16)
                    Text {
                        id: longDate
                        text: root.dayNames[root.now.getDay()] + ", " + root.monthNames[root.now.getMonth()] + " " + root.now.getDate()
                        font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(32); color: Theme.glow
                    }
                    Text {
                        anchors.baseline: longDate.baseline
                        text: Sys.isoDate(root.now)
                        font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.muted
                    }
                }
            }

            // ---------- [02] PLAYING ----------
            Widget {
                id: playing
                delay: 150
                visible: root.cfg.playing !== false && (root.music || (root.lofiOn && root.lofiTitle !== ""))
                x: win.px(64); y: win.px(500)
                width: win.px(470); height: win.px(320)
                readonly property bool lofiOnly: !root.music
                Label {
                    id: pl
                    size: 10.5 * win.u / Theme.scale
                    text: playing.lofiOnly ? "[02] LOFI · RADIO" : "[02] PLAYING" + (root.lyrics.length ? " · SYNCED LYRICS" : "")
                }
                Row {
                    id: track
                    anchors { top: pl.bottom; topMargin: win.px(12) }
                    spacing: win.px(14)
                    Orb {
                        anchors.verticalCenter: parent.verticalCenter
                        size: win.px(44); glowReach: 0.5; glowStrength: 0.6
                        variant: root.lofiOn ? "warm" : "peri"
                    }
                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        Text {
                            width: Math.min(implicitWidth, win.px(400)); elide: Text.ElideRight
                            text: playing.lofiOnly ? root.lofiTitle : root.player ? root.player.trackTitle : ""
                            font.family: Theme.serif; font.pixelSize: win.px(28); color: Theme.glow
                        }
                        Text {
                            topPadding: win.px(4)
                            text: playing.lofiOnly ? "lofi mode · stream" : root.player ? [root.player.trackArtist, (root.player.identity || "").toLowerCase()].filter(x => x).join(" · ") : ""
                            font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.muted
                        }
                    }
                }
                // lyrics: 40 px lines, the current one big and white; the column glides (.7 s)
                Item {
                    visible: !playing.lofiOnly && root.lyrics.length > 0
                    anchors { top: track.bottom; topMargin: win.px(18) }
                    width: parent.width; height: win.px(176)
                    clip: true
                    Column {
                        y: win.px(40) - Math.max(0, root.line) * win.px(40)
                        Behavior on y { NumberAnimation { duration: 700; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
                        Repeater {
                            model: root.lyrics
                            Text {
                                required property var modelData
                                required property int index
                                readonly property int d: index - Math.max(0, root.line)
                                width: playing.width; height: win.px(40)
                                // out of the window: opacity 0, never visible:false — a Column gives no slot to
                                // invisible children, so every line passed collapsed and the whole column rose
                                // twice as fast as y moved it (2026-11-27: no lyrics left by mid-song)
                                verticalAlignment: Text.AlignVCenter
                                elide: Text.ElideRight
                                text: modelData.text || "♪"
                                font.family: Theme.display; font.weight: d === 0 ? Font.Bold : Font.Medium
                                // the size as its own property: tracking read font.pixelSize from the same font
                                // group, which Qt counts as a binding loop (2026-11-26, warned on every line change)
                                readonly property real px: win.px(d === 0 ? 26 : 19)
                                font.pixelSize: px
                                font.letterSpacing: Theme.tracking(-0.02, px)
                                color: d === 0 ? (Theme.light ? Theme.glow : Theme.white) : Theme.glow
                                // the mockup's mask: fade at the top and the bottom of the window
                                opacity: d < -2 || d > 5 ? 0 : d === 0 ? 1 : d < 0 ? (d === -1 ? 0.3 : 0.08) : d <= 2 ? 0.55 : Math.max(0, 0.55 - 0.18 * (d - 2))
                                Behavior on opacity { NumberAnimation { duration: 500 } }
                            }
                        }
                    }
                }
            }

            // ---------- [03] COMMITS ----------
            Widget {
                id: commits
                delay: 250
                visible: root.cfg.commits !== false && Object.keys(root.contrib).length > 0
                x: win.px(900); y: win.px(660)
                width: win.px(476); height: win.px(110)
                dim: root.lofiOn ? 0.35 : 1
                readonly property date today: new Date(root.now.getFullYear(), root.now.getMonth(), root.now.getDate())
                readonly property int dow: (today.getDay() + 6) % 7
                readonly property var weeks: {
                    const mon = new Date(today); mon.setDate(today.getDate() - dow)
                    const days = root.contrib
                    const busy = Object.values(days).filter(n => n > 0).sort((a, b) => a - b)
                    const q = f => busy.length ? busy[Math.min(busy.length - 1, Math.floor(busy.length * f))] : 1
                    const q1 = q(0.25), q2 = q(0.5), q3 = q(0.75)
                    const out = []
                    let total = 0, lastM = -1
                    const months = []
                    for (let c = 0; c < 53; c++) {
                        const start = new Date(mon); start.setDate(mon.getDate() - (52 - c) * 7)
                        if (start.getMonth() !== lastM && c < 51) { months.push({ c: c, m: start.getMonth() }); lastM = start.getMonth() }
                        const col = []
                        for (let r = 0; r < 7; r++) {
                            const d = new Date(start); d.setDate(start.getDate() + r)
                            const n = days[Sys.isoDate(d).replace(/\./g, "-")] || 0
                            total += n
                            col.push({ lvl: c === 52 && r > dow ? -1 : n === 0 ? 0 : n <= q1 ? 1 : n <= q2 ? 2 : n <= q3 ? 3 : 4, today: c === 52 && r === dow })
                        }
                        out.push(col)
                    }
                    return { cols: out, total: total, months: months.filter((m, i, a) => i === 0 || m.c - a[i - 1].c > 2) }
                }
                readonly property var colors: [Qt.alpha(Theme.glow, 0.08), "#3a3680", "#5b5ee8", "#a29fff", Theme.darkGlow]
                Label { size: 10.5 * win.u / Theme.scale; trackingEm: 0.1; text: "[03] COMMITS · 12 MONTHS · ALL LOCAL REPOS" }
                Label { anchors.right: parent.right; size: 10.5 * win.u / Theme.scale; caps: false; color: Theme.glow; text: commits.weeks.total.toLocaleString(Qt.locale("en_US"), "f", 0) + " commits" }
                Item {
                    y: win.px(24); width: parent.width; height: win.px(14)
                    Repeater {
                        model: commits.weeks.months
                        Text {
                            required property var modelData
                            x: modelData.c * win.px(9)
                            text: root.monthNames[modelData.m].slice(0, 3)
                            font.family: Theme.mono; font.pixelSize: win.px(9); color: Theme.muted
                        }
                    }
                }
                Row {
                    y: win.px(38)
                    spacing: win.px(2)
                    Repeater {
                        model: commits.weeks.cols
                        Column {
                            id: wcol
                            required property var modelData
                            required property int index
                            spacing: win.px(2)
                            // cellin: the weeks light up left → right (22 ms apart)
                            opacity: 0
                            transform: Translate { id: cShift }
                            Connections { target: stage; function onGenChanged() { cIn.restart() } }
                            Component.onCompleted: cIn.restart()
                            SequentialAnimation {
                                id: cIn
                                ScriptAction { script: { wcol.opacity = 0; cShift.y = -win.px(4) } }
                                PauseAnimation { duration: 250 + wcol.index * 22 }
                                ParallelAnimation {
                                    NumberAnimation { target: wcol; property: "opacity"; to: 1; duration: 500; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                                    NumberAnimation { target: cShift; property: "y"; to: 0; duration: 500; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                                }
                            }
                            Repeater {
                                model: wcol.modelData
                                Rectangle {
                                    required property var modelData
                                    width: win.px(7); height: width
                                    color: modelData.lvl < 0 ? "transparent" : commits.colors[modelData.lvl]
                                    border.width: modelData.today ? Theme.stroke(1) : 0
                                    border.color: modelData.today ? Theme.glow : "transparent"
                                    Rectangle {   // today: a frame 1.5 px out, as the mockup's double box-shadow
                                        visible: parent.modelData.today
                                        anchors.centerIn: parent
                                        width: parent.width + win.px(5); height: width
                                        color: "transparent"; border.width: Theme.stroke(1); border.color: Theme.glow
                                    }
                                    Glow { visible: parent.modelData.lvl === 4; anchors.centerIn: parent; width: parent.width * 2.6; color: Theme.lilac; strength: 0.35; falloff: 1 }
                                }
                            }
                        }
                    }
                }
            }

            // ---------- uptime ----------
            Column {
                anchors { right: parent.right; rightMargin: win.px(64); bottom: parent.bottom; bottomMargin: win.px(28) }
                Text { anchors.right: parent.right; text: "Uptime"; font.family: Theme.display; font.pixelSize: win.px(11); color: Theme.soft }
                Text { anchors.right: parent.right; text: root.hms(root.upSecs); font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(11); color: Theme.glow }
            }
        }
    }
}
