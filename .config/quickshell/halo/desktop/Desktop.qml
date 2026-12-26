// Desktop (2026-11-24): the desktop layer (mockups 02 / 02b) — only while the primary monitor's workspace is
// empty. Part of the HALO shell; desktop/shell.qml runs it alone. Behaviour ported from the old
// desktop/Desktop.qml + Commits.qml (+ Notes.qml, in Notes.qml here):
//   widgets       2026-12-03: the clock [01], now playing + lyrics [02] and the commit grid [03] are plugins now
//                 (halo/plugins/clock, nowplaying, commits): placed where plugin.json says (mockup px), each in
//                 a Widget (the entrance, lofi's dim) with `halo` = PluginCtx + the desktop's scale (s, u),
//                 shown, gen (bumps on each entrance), lofi / lofiStream. Plugins without a place stack up
//                 from the bottom-left corner. Uninstalled or off = not loaded at all.
//   key hints (clickable: lofi, shelf, reply; the test notification went 2026-11-25) and the uptime
//   lofi (halo/backends/lofi-mode.sh writes $XDG_RUNTIME_DIR/lofi-mode): warm light + slow light dust
//   (mockup 02b, drawn by the wallpaper's horizon shader) instead of the old pixel rain; widgets whose
//   plugin.json has lofiDim step back here.
// 2026-12-10: "empty" = no tiled window (Sys.hasTiled); floating windows stay on top of a desktop that keeps going.
// Dropped on purpose (CLAUDE.md): the live spinning X and the radar.
// Layers: "desktop-widget" (Bottom, no input) for all this; Notes.qml adds "desktop-notes" (input).
// Motion: widgets rise 10 px when the desktop shows.
// IPC "desktop" keeps the old names: hideNotes BOOL (privacy-watch.py, panic.sh), setHidden BOOL, newNote.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../common"

Scope {
    id: root
    readonly property var cfg: Sys.cfg("desktop") || {}
    readonly property bool enabled: cfg.enabled !== false

    // ---------- when ----------
    readonly property var scr: Sys.primaryScreen   // 2026-12-24: was screens[0] (it jumped when a screen connected)
    readonly property var mon: scr ? Hyprland.monitorFor(scr) : null
    readonly property var ws: mon ? mon.activeWorkspace : null
    // HALO_FORCE_DESKTOP=1 (2026-12-03): shown without Hyprland too (the CI's headless display, the VM's screenshots)
    readonly property bool empty: Quickshell.env("HALO_FORCE_DESKTOP") === "1" || (ws !== null && !Sys.hasTiled(ws))
    property bool forceHidden: false
    property bool notesHidden: false
    readonly property bool shown: enabled && empty && !forceHidden

    IpcHandler {
        target: "desktop"
        function hideNotes(h: bool): void { root.notesHidden = h }
        function setHidden(h: bool): void { root.forceHidden = h }
        function newNote(): void { notes.newNoteByKey() }
    }

    // ---------- uptime ----------
    property date now: new Date()
    Timer { interval: 1000; repeat: true; running: root.shown; triggeredOnStart: true; onTriggered: root.now = new Date() }
    property real upSecs: 0
    FileView { id: upFile; path: "/proc/uptime"; printErrors: false }
    onNowChanged: { upFile.reload(); upSecs = parseFloat(upFile.text()) || upSecs }
    function hms(s) { s = Math.floor(s); return [Math.floor(s / 3600), Math.floor(s / 60) % 60, s % 60].map(n => String(n).padStart(2, "0")).join(":") }

    // ---------- lofi ----------
    FileView { id: lofiFile; path: Sys.run + "/lofi-mode"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    Connections { target: Sys; function onRunFilesChanged() { lofiFile.reload() } }   // created / removed by lofi-mode.sh (2026-11-26: was a 3 s poll)
    readonly property var lofi: { try { return JSON.parse(lofiFile.text()) } catch (e) { return null } }
    readonly property bool lofiOn: lofi !== null && lofi !== undefined

    Notes { id: notes; shown: root.empty && root.enabled && root.cfg.notes !== false && !root.notesHidden && !root.forceHidden
            lofiOn: root.lofiOn; screen: root.scr }

    // ================= the widget layer =================
    PanelWindow {
        id: win
        FitProbe { name: "desktop"; window: win }   // halo fit (tools/test-screens.sh)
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
            // a panel over the desktop (Shared.covered: the launcher, the hub, keys…) fades the widgets out without
            // hiding the stage, so they don't play their entrance again each time it closes (2026-12-16)
            opacity: root.shown && !Shared.covered ? 1 : 0
            visible: root.shown || opacity > 0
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
                    ScriptAction { script: { wd.enter = 0; wShift.y = Sys.still ? 0 : win.px(10) } }   // reduce motion: fade only (2026-12-16)
                    PauseAnimation { duration: wd.delay }
                    ParallelAnimation {
                        NumberAnimation { target: wd; property: "enter"; to: 1; duration: 600; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                        NumberAnimation { target: wShift; property: "y"; to: 0; duration: 600; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                    }
                }
            }

            // lofi's warm light + dust are drawn by the horizon shader (wallpaper), see horizon.frag

            // ---------- plugins (2026-12-03, common/Plugins.qml) ----------
            component Ctx: PluginCtx {
                readonly property real u: win.u
                function s(n) { return win.px(n) }
                readonly property bool shown: root.shown
                readonly property int gen: stage.gen
                readonly property bool lofi: root.lofiOn
                readonly property bool lofiStream: root.lofiOn && !!root.lofi && root.lofi.stream === true
            }
            // with a place: where plugin.json says (x / y, or right / bottom from those edges)
            Repeater {
                model: Plugins.on("desktop").filter(p => ["x", "y", "right", "bottom"].some(k => p.desktop[k] !== undefined))
                Widget {
                    id: pw
                    required property var modelData
                    readonly property var d: modelData.desktop
                    // 2026-12-24: the mockup is 16:10; on a wider or taller screen what's in its right / lower half
                    // keeps its distance to that edge (the commit grid sat mid-screen on a 21:9 monitor)
                    x: d.right !== undefined ? parent.width - width - win.px(d.right) : Sys.edgeMap(win.px(d.x || 0), width, win.px(1440), parent.width)
                    y: d.bottom !== undefined ? parent.height - height - win.px(d.bottom) : Sys.edgeMap(win.px(d.y || 0), height, win.px(900), parent.height)
                    width: childrenRect.width; height: childrenRect.height
                    delay: d.delay || 0
                    dim: root.lofiOn && d.lofiDim ? d.lofiDim : 1
                    Ctx { id: pctx; pid: pw.modelData.id }
                    Loader { source: pw.d.url; onLoaded: if (item) item.halo = pctx }
                }
            }
            // without one: stacked up from the bottom-left corner, above the key hints row
            Widget {
                id: plugCol
                x: win.px(64); y: parent.height - height - win.px(118)
                width: childrenRect.width; height: childrenRect.height
                delay: 300
                Column {
                    spacing: win.px(28)
                    Repeater {
                        model: Plugins.on("desktop").filter(p => !["x", "y", "right", "bottom"].some(k => p.desktop[k] !== undefined))
                        Item {
                            id: pl
                            required property var modelData
                            width: sld.width; height: sld.height
                            Ctx { id: sctx; pid: pl.modelData.id }
                            Loader { id: sld; source: pl.modelData.desktop.url; onLoaded: if (item) item.halo = sctx }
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
