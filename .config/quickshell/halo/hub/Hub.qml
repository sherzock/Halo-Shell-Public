// Hub (2026-11-24): one panel with tabs under the bar (mockups 04 / 04b / 04c). Part of the HALO shell;
// hub/shell.qml runs it alone. Behaviour ported from the old hub (quickshell/hub/Hub.qml) and its views:
//   Today   — calendar-menu (agenda-backend.py, weather-backend.py, timer.sh, quick toggles, usage)
//   Control — control-menu + battery-menu (control-backend.sh, the mode scripts, PipeWire, UPower)
//   System  — sysmon-menu (sysmon-backend.py streams while the tab is shown)
//   Activity — screen time per app and day, games (activity/Activity.qml counts it; 2026-12-20)
//   Wi-Fi, Bluetooth, Sound — wifi-menu / bt-menu / audio-menu (their backends), designed in this language
// The old "battery" tab lives in Control now (the mockup puts charge + power profile there); "privacy"
// becomes its own screen in phase 7 and "settings" stays the old panel until then (see docs/PLAN.md).
//
// Look: a Panel (overshoot corners) 1040 × 652 mockup px, 12 px under the bar, drops in (.5 s).
// It comes out of the island wherever the bar is (2026-11-30, Shared.barEdge): top → under it, dropping;
// bottom → over it, rising; left / right → beside the bar, centred on the island, sliding out sideways. It
// grows a touch from that side too, and goes back the same way. Tabs
// "01 Today" with a gliding underline (.35 s overshoot); a tab's content fades up 8 px (.4 s).
// Keys: Ctrl+Tab / Ctrl+⇧Tab or Ctrl+PgDn/PgUp next/prev tab, Alt+1…N go to a tab, Ctrl+P the Privacy
// screen, Ctrl+, Settings (tiles in Control, 2026-11-25), Esc closes (or
// leaves a field first). Each view handles its own keys (see their headers); Tab walks the controls.
// Tab order: settings.json hub.order (2026-12-02).
// Data: shared sources live here and run only while the hub is open (and the tab that needs them shows).
// IPC target "hub" keeps the old name: goto TAB (closed → open there; open elsewhere → switch; open there
// → close), tab, close. Click outside the panel closes it.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../common"
import "../common/Logic.js" as Logic

Scope {
    id: hub

    readonly property var allTabs: [
        { id: "today",   label: "Today" },
        { id: "control", label: "Control" },
        { id: "system",  label: "System" },
        { id: "activity", label: "Activity" },   // screen time (2026-12-20)
        { id: "wifi",    label: "Wi-Fi" },
        { id: "bt",      label: "Bluetooth" },
        { id: "sound",   label: "Sound" }
    ]
    // in the order of settings.json hub.order (Settings → Bar & desktop → HUB, 2026-12-02): the ids it names,
    // then any it leaves out, in the order above
    readonly property var tabs: {
        return Logic.tabOrder((Sys.cfg("hub") || {}).order, allTabs)   // common/Logic.js (tested)
    }
    readonly property var aliases: ({ battery: "control", calendar: "today", sysmon: "system", audio: "sound" })
    property bool open: false
    // opens on the monitor with focus (2026-11-26), and stays there while open
    property var scr: Quickshell.screens[0]
    Connections { target: hub; function onOpenChanged() { if (hub.open) hub.scr = Sys.focusedScreen } }
    property string tab: "today"
    property var visited: ({ today: true })
    readonly property int idx: Math.max(0, tabs.findIndex(t => t.id === tab))

    function select(id) {
        id = aliases[id] || id
        if (!tabs.some(t => t.id === id)) id = "today"
        if (!visited[id]) visited = Object.assign({}, visited, { [id]: true })
        tab = id
    }
    function go(id) { select(id); Qt.callLater(() => { const v = hub.view(); if (v) v.opened() }) }
    function step(d) { go(tabs[(idx + d + tabs.length) % tabs.length].id) }
    function show(id) {
        select(id || "today")
        if (!open) Sys.sound("open")
        open = true
        refreshCtl()
        Qt.callLater(() => { const v = hub.view(); if (v) v.opened() })
    }
    function hide() { barClose.stop(); if (open) Sys.sound("close"); open = false }
    // a click on the bar (hyprland.lua, close_menus_on_outside_click) asks for barClose: it closes only if
    // the clicked module doesn't send a goto meanwhile — VOL / BAT / the clock switch the tab instead of
    // closing the hub (2026-11-25, the user). Order-proof: the goto may land before or after the request.
    property real lastGoto: 0
    Timer { id: barClose; interval: 450; onTriggered: hub.hide() }
    // the hub's way out to the two full screens (2026-11-25, the user asked for a place to open them)
    function openPrivacy() { hide(); Shared.privacyRequest() }
    // by IPC (2026-11-26): Settings loads on demand in shell.qml, which can't hear Shared's signals
    function openSettings() { hide(); Quickshell.execDetached(["quickshell", "ipc", "-c", "halo", "call", "settings", "toggle", ""]) }
    function view() { const l = viewRep.itemAt(idx); return l && l.item ? l.item : null }

    IpcHandler {
        target: "hub"
        function goto(t: string): string {
            barClose.stop(); hub.lastGoto = Date.now()
            t = (t || "").split("@")[0]                    // old callers append @x,w (grow origin)
            const id = hub.aliases[t] || t
            if (id === "privacy") { hub.hide(); Shared.privacyRequest(); return "opened" }   // its own screen now
            if (hub.open) {
                if (id === "" || id === hub.tab) { hub.hide(); return "closed" }
                hub.go(id); return "switched"
            }
            hub.show(id); return "opened"
        }
        function tab(): string { return hub.tab }
        function close(): void { hub.hide() }
        function barClose(): void { if (hub.open && Date.now() - hub.lastGoto > 500) barClose.restart() }
    }

    // ---------- shared: running things ----------
    function q(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'" }
    function run(cmd) { Hyprland.dispatch("hl.dsp.exec_cmd([==[" + cmd + "]==])") }   // apps, menus: outside our cgroup
    function sh(cmd) { Quickshell.execDetached(["sh", "-c", cmd]) }                    // quick backend actions

    // ---------- shared: modes + connectivity (control-backend.sh state) ----------
    property var ctl: ({})
    function refreshCtl() { if (!ctlProc.running) ctlProc.running = true }
    // optimistic flip: the tile changes now, the next poll confirms
    function flip(path) {
        const s = JSON.parse(JSON.stringify(ctl))
        let o = s
        for (let i = 0; i < path.length - 1; i++) o = o[path[i]] = o[path[i]] || {}
        o[path[path.length - 1]] = !o[path[path.length - 1]]
        ctl = s
        refreshLater.restart()
    }
    Proc { part: "hub";
        id: ctlProc
        command: ["bash", Sys.backends + "/control-backend.sh", "state"]
        stdout: StdioCollector { onStreamFinished: { try { hub.ctl = JSON.parse(text) } catch (e) { ctlProc.bad(e, text) } } }
    }
    Timer { interval: 4000; repeat: true; running: hub.open && (hub.tab === "today" || hub.tab === "control"); onTriggered: hub.refreshCtl() }
    Timer { id: refreshLater; interval: 1200; onTriggered: hub.refreshCtl() }

    // ---------- shared: system usage (sysmon-backend.py, one JSON line every 1.5 s) ----------
    property var sm: null
    property var hist: ({ cpu: [], mem: [], gpu: [], net: [] })
    readonly property int histLen: 60
    Proc { part: "hub";
        id: smProc
        running: hub.open && (hub.tab === "today" || hub.tab === "system")
        command: ["python3", Sys.backends + "/sysmon-backend.py"]
        stdout: SplitParser {
            onRead: (line) => {
                let d
                try { d = JSON.parse(line) } catch (e) { return }
                hub.sm = d
                const h = hub.hist, push = (a, v) => a.concat([v]).slice(-hub.histLen)
                hub.hist = { cpu: push(h.cpu, d.cpu), mem: push(h.mem, 100 * d.memUsed / Math.max(1, d.memTotal)),
                             gpu: push(h.gpu, d.gpu && d.gpu.awake ? (d.gpu.util || 0) : 0), net: push(h.net, d.netRx + d.netTx) }
            }
        }
    }
    property var disk: null      // {pct, used, size} of /
    Proc { part: "hub";
        id: diskProc
        running: false
        command: ["df", "-B1", "--output=pcent,used,size", "/"]
        stdout: StdioCollector {
            onStreamFinished: {
                const f = text.trim().split("\n").pop().trim().split(/\s+/)
                hub.disk = { pct: parseInt(f[0]), used: Number(f[1]), size: Number(f[2]) }
            }
        }
    }
    onOpenChanged: if (open) diskProc.running = true
    function bytes(b) {   // 12.7 G · 212 M
        if (b >= 1e12) return (b / 1e12).toFixed(1) + " T"
        if (b >= 1e9) return (b / 1e9).toFixed(1) + " G"
        if (b >= 1e6) return Math.round(b / 1e6) + " M"
        return Math.round(b / 1e3) + " K"
    }
    function rate(b) { return b >= 1e6 ? (b / 1e6).toFixed(1) + " MB/s" : b >= 1e3 ? Math.round(b / 1e3) + " KB/s" : Math.round(b) + " B/s" }

    // ---------- shared: timer / pomodoro (timer.sh writes this file while one runs) ----------
    property var timerState: null
    property int timerSecs: 600   // the TIMER length Today picked (2026-12-14), kept while the shell runs
    FileView {
        id: timerFile
        path: Sys.run + "/hypr-timer.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { hub.timerState = JSON.parse(text()) } catch (e) { hub.timerState = null } }
        onLoadFailed: hub.timerState = null
    }
    property real nowS: Date.now() / 1000
    Timer {
        interval: 1000; repeat: true; triggeredOnStart: true
        running: hub.open
        onTriggered: { hub.nowS = Date.now() / 1000; if (hub.timerState) timerFile.reload() }
    }
    readonly property bool timerPaused: !!timerState && timerState.paused !== null && timerState.paused !== undefined
    readonly property real timerLeft: !timerState ? 0 : timerPaused ? timerState.paused : Math.max(0, timerState.end - nowS)

    // ---------- the window ----------
    PanelWindow {
        id: win
        FitProbe { name: "hub"; window: win }   // halo fit (tools/test-screens.sh)
        screen: hub.scr
        // stays up while it lifts away (2026-11-25: closing used to drop it in one frame). `shown` is set
        // by hand, not bound to lift.running: the binding saw open=false before lift started, hid the
        // window for a frame and the re-show replayed the entrance over the exit (the close flickered)
        property bool shown: false
        visible: shown
        WlrLayershell.namespace: "hub"
        Cover { name: "hub"; on: hub.open }   // the desktop steps back meanwhile (2026-12-16)
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: hub.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        // the whole screen (2026-12-13, was Normal = under the bar): the veil's blur now also covers the bar's
        // band — a floating bar's margins showed the wallpaper sharp while everything else was blurred. The bar
        // stays on top (layer order); the panel keeps clear of it by `reach` (keys' margin below).
        exclusionMode: ExclusionMode.Ignore
        // how far the bar reaches in from its edge; an auto-hidden bar counts (it comes back with the hub)
        readonly property real reach: Shared.barLoaded && (!Shared.barHidden || Shared.barTucked) ? Shared.barReach : 0
        readonly property string barEdge: Shared.barLoaded ? Shared.barEdge : "top"
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        // open → (re)enter, also when it reopens mid-exit; close → the view leaves, the panel lifts
        function enter() {
            lift.stop(); shown = true
            keys.forceActiveFocus(); drop.restart(); Qt.callLater(viewIn.play)
        }
        Connections {
            target: hub
            function onOpenChanged() {
                if (hub.open) win.enter()
                else if (win.shown) { drop.stop(); viewIn.leave(); lift.restart() }
            }
        }
        Component.onCompleted: if (hub.open) enter()

        // backdrop (2026-11-27): a light veil of the background colour over the whole screen. Hyprland only
        // blurs a layer where it isn't fully transparent (blur-panels: ignore_alpha 0), so this is also what
        // blurs the windows behind the hub; it follows the panel in and out.
        Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.ink, 0.25); opacity: panel.opacity }
        Ambient { id: amb; running: win.visible }
        MouseArea { anchors.fill: parent; enabled: hub.open; onClicked: hub.hide() }

        FocusScope {
            id: keys
            anchors.fill: parent
            anchors.topMargin: win.barEdge === "top" ? win.reach : 0
            anchors.bottomMargin: win.barEdge === "bottom" ? win.reach : 0
            anchors.leftMargin: win.barEdge === "left" ? win.reach : 0
            anchors.rightMargin: win.barEdge === "right" ? win.reach : 0
            focus: true
            Keys.onPressed: (e) => {
                const ctrl = e.modifiers & Qt.ControlModifier, alt = e.modifiers & Qt.AltModifier
                if (ctrl && e.key === Qt.Key_P) hub.openPrivacy()
                else if (ctrl && e.key === Qt.Key_Comma) hub.openSettings()
                else if (ctrl && (e.key === Qt.Key_Tab || e.key === Qt.Key_PageDown)) hub.step(1)
                else if (ctrl && (e.key === Qt.Key_Backtab || e.key === Qt.Key_PageUp)) hub.step(-1)
                else if (alt && e.key >= Qt.Key_1 && e.key < Qt.Key_1 + hub.tabs.length) hub.go(hub.tabs[e.key - Qt.Key_1].id)
                else {
                    const v = hub.view()
                    if (v && v.key(e)) { e.accepted = true; return }
                    if (e.key === Qt.Key_Escape) hub.hide()
                    else return
                }
                e.accepted = true
            }

            Panel {
                id: panel
                padding: 0
                width: Theme.s(1040); height: Theme.s(652)
                // the bar's edge: where the island is, so where the panel comes from (dx / dy point at it)
                readonly property string edge: Shared.barLoaded ? Shared.barEdge : "top"
                readonly property int dx: edge === "left" ? -1 : edge === "right" ? 1 : 0
                readonly property int dy: edge === "top" ? -1 : edge === "bottom" ? 1 : 0
                // 22, not 12 (2026-11-27): s(12) ≈ Hyprland's gaps_out + border, so the panel's top edge lined up
                // with the windows' and read as one of them; a clear step away reads as floating over them.
                // The window already leaves the bar's room (exclusionMode Normal).
                // 2026-12-13 (ui.size): measured from the windows' real edge (Sys.winEdge, logical px) + a step as
                // long as the entrance's slide, so it starts on that edge and never crosses it as it opens
                readonly property real gap: Sys.winEdge + Theme.s(14)
                x: dx < 0 ? gap : dx > 0 ? parent.width - width - gap : (parent.width - width) / 2
                y: dy < 0 ? gap : dy > 0 ? parent.height - height - gap : (parent.height - height) / 2
                fill: Theme.light ? Theme.panelFill : Qt.rgba(8 / 255, 7 / 255, 16 / 255, 0.86)
                // 2026-12-26 (tools/test-screens.sh): laid out in Theme.s px it is 1248×782 at 120 %, wider than a
                // portrait 1080 and taller than a 768 screen. Where it doesn't fit it is drawn smaller, from the side it
                // grows from (so x / y above still put it on its edge), never larger
                readonly property real fitK: Math.min(1, (parent.width - 2 * gap) / width, (parent.height - 2 * gap) / height)
                transform: [
                    Scale {
                        origin.x: panel.dx < 0 ? 0 : panel.dx > 0 ? panel.width : panel.width / 2
                        origin.y: panel.dy < 0 ? 0 : panel.dy > 0 ? panel.height : panel.height / 2
                        xScale: Math.max(0.4, panel.fitK); yScale: xScale
                    },
                    Translate { id: dropShift },
                    Scale {   // grows from the island's side
                        id: grow
                        origin.x: panel.dx < 0 ? 0 : panel.dx > 0 ? panel.width : panel.width / 2
                        origin.y: panel.dy < 0 ? 0 : panel.dy > 0 ? panel.height : panel.height / 2
                        yScale: xScale
                    }
                ]
                // closing: the view leaves first (bottom up, Enter's exit), the panel goes back towards the island
                // 10 px and fades
                ParallelAnimation {
                    id: lift
                    NumberAnimation { target: panel; property: "opacity"; to: 0; duration: 340; easing.type: Easing.InQuad }
                    NumberAnimation { target: dropShift; property: "x"; to: Sys.still ? 0 : panel.dx * Theme.s(10); duration: 340; easing.type: Easing.InCubic }
                    NumberAnimation { target: dropShift; property: "y"; to: Sys.still ? 0 : panel.dy * Theme.s(10); duration: 340; easing.type: Easing.InCubic }
                    NumberAnimation { target: grow; property: "xScale"; to: Sys.still ? 1 : 0.985; duration: 340; easing.type: Easing.InCubic }
                    onFinished: if (!hub.open) win.shown = false
                }
                // reduce motion (2026-12-16): only the fade, no drift or growth
                ParallelAnimation {
                    id: drop
                    NumberAnimation { target: panel; property: "opacity"; from: 0; to: 1; duration: Theme.durEnter; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                    NumberAnimation { target: dropShift; property: "x"; from: Sys.still ? 0 : panel.dx * Theme.s(14); to: 0; duration: Theme.durEnter; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                    NumberAnimation { target: dropShift; property: "y"; from: Sys.still ? 0 : panel.dy * Theme.s(14); to: 0; duration: Theme.durEnter; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                    NumberAnimation { target: grow; property: "xScale"; from: Sys.still ? 1 : 0.97; to: 1; duration: Theme.durEnter; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                }
                MouseArea { anchors.fill: parent }   // clicks inside stay inside

                // ---------- tabs ----------
                Item {
                    id: head
                    width: parent.width; height: Theme.s(54)
                    Row {
                        id: tabRow
                        x: Theme.s(22); height: parent.height
                        spacing: Theme.s(30)   // the gap between tabs: the same for every label (2026-11-25)
                        Repeater {
                            id: tabRep
                            model: hub.tabs
                            delegate: Item {
                                id: tb
                                required property var modelData
                                required property int index
                                readonly property bool cur: hub.idx === index
                                // as wide as its label: a 112 px minimum left short labels (Wi-Fi, Sound)
                                // with a wide gap after them and Bluetooth with a narrow one (2026-11-25)
                                readonly property real labelW: tbRow.implicitWidth
                                width: labelW; height: parent.height
                                Row {
                                    id: tbRow
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: Theme.s(6)
                                    Text {
                                        anchors.baseline: tbLabel.baseline
                                        text: String(tb.index + 1).padStart(2, "0")
                                        font.family: Theme.mono; font.pixelSize: Theme.t(10)
                                        color: Theme.muted
                                    }
                                    Text {
                                        id: tbLabel
                                        text: tb.modelData.label
                                        font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: Theme.t(17)
                                        font.letterSpacing: Theme.tracking(-0.02, Theme.s(17))
                                        color: tb.cur || tma.containsMouse ? Theme.glow : Theme.muted
                                        Behavior on color { ColorAnimation { duration: 200 } }
                                    }
                                }
                                MouseArea { id: tma; anchors.fill: parent; anchors.margins: -tabRow.spacing / 2; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hub.go(tb.modelData.id) }
                            }
                        }
                    }
                    // the gliding underline (.35 s, overshoot)
                    Rectangle {
                        readonly property var t: { tabRep.count; return tabRep.itemAt(hub.idx) }
                        x: tabRow.x + (t ? t.x : 0)
                        width: t ? t.labelW : Theme.s(96); height: Theme.stroke(2)
                        y: parent.height - height + 1
                        color: Theme.glow
                        Behavior on x { NumberAnimation { duration: Theme.durGlideTab; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
                        Behavior on width { NumberAnimation { duration: Theme.durGlideTab; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
                        Glow { anchors.centerIn: parent; width: parent.width * 1.15; height: Theme.s(8); color: Theme.lilac; strength: 0.3; falloff: 1 }
                    }
                    Label {
                        anchors { right: parent.right; rightMargin: Theme.s(22); verticalCenter: parent.verticalCenter }
                        text: "CTRL+TAB · ESC"
                    }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hairline }
                }

                // ---------- views (each created on its first visit; they poll only while shown) ----------
                Item {
                    id: stage
                    anchors { top: head.bottom; left: parent.left; right: parent.right; bottom: parent.bottom }
                    anchors.margins: Theme.s(1)
                    clip: true
                    Repeater {
                        id: viewRep
                        model: hub.tabs
                        delegate: Loader {
                            id: vl
                            required property var modelData
                            required property int index
                            readonly property bool cur: hub.idx === index
                            anchors.fill: parent
                            active: !!hub.visited[modelData.id]
                            visible: cur
                            source: ({ today: "Today.qml", control: "Control.qml", system: "System.qml", activity: "Activity.qml",
                                       wifi: "Wifi.qml", bt: "Bluetooth.qml", sound: "Sound.qml" })[modelData.id]
                            focus: cur
                            onLoaded: { item.hub = hub; item.amb = amb }
                            onCurChanged: if (cur && hub.open) Qt.callLater(viewIn.play)
                        }
                    }
                }
                // the view's entrance (2026-11-25): on open (after the panel's drop starts) and on every tab
                // change, the view cascades in from the top — rise + blur, staggered (common/Enter.qml);
                // it used to slide in as one block
                // slower than the menus (2026-11-25, the user: "entra demasiado rápido"): .9 s, a wider stagger
                Enter { id: viewIn; target: stage; duration: 900; spread: 0.42; rise: Theme.s(16); blur: Theme.s(10) }
            }
        }
    }
}
