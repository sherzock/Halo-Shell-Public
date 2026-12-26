// Bar (2026-11-24): HALO top bar + dynamic island (mockup 02). Part of the HALO shell; bar/shell.qml runs
// it alone. Behaviour ported from the old bar/Bar.qml; the look is new (DESIGN.md "Bar" / "Island").
//
//   [go] ●○○·  01 / app  ılıl        ( island )        LOFI GAME… MIC  A.VOL 64  B.BAT 84%  N.3
// (2026-12-11: status pieces restyled — small quiet labels, bright values, a level hairline under VOL / BAT,
//  "84% AC" / FULL / "VOL —", N. lit only when there is something, 1 px dividers between pieces)
// (2026-11-25: no NET / PRIV slots — the user's call; Wi-Fi lives in the hub, privacy opens from the hub)
//
// Left: [go] = power menu (the old POWER slot; right-click = launcher). Workspace orbs: one 18 px orb travels
// between the slots with a light trail (2026-11-25), active 18 px orb,
// occupied 14 px ring, empty 10 px ring; click focuses, right-click opens setups (as before). Then the
// workspace number / focused app (cava: the visualizer plugin since 2026-12-03, see below).
// Right: active modes as inverted chips (REC and PANIC red), then A.–D. and N.:
//   A. network (click: wifi menu)  B. volume (scroll ±5, middle mute, click audio menu)
//   C. battery (click battery menu) D. privacy: mic / cam / screen in use, red (middle: mute mic)
//   N. notifications count or DND (click centre, right-click DND)
// The old menus are still the old rice's scripts (halo/backends/*-menu.sh) until the hub (phase 4).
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
// Files (2026-12-03: this one was 1256 lines): BarState.qml holds the state (audio, battery, modes, privacy,
// timer, rec, player) and the island's logic (`st` here); Island.qml / IslandV.qml draw the island on a top / bottom
// bar and on a side bar; this file is the layout, the modules and IPC `bar`.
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
import "../common"

Scope {
    id: root
    Component.onCompleted: Shared.barLoaded = true
    Component.onDestruction: { Shared.barLoaded = false; Shared.barReach = 0 }
    Binding { target: Shared; property: "barEdge"; value: root.pos }
    Binding { target: Shared; property: "barReach"; value: root.gapOut + root.ov + root.thick }

    // ================= state (BarState.qml) =================
    BarState { id: st }
    FileView { id: safeFile; path: Theme.stateDir + "/safe-mode"; printErrors: false; blockLoading: true }

    IpcHandler {
        target: "bar"
        function setHidden(h: bool): void { st.ipcHidden = h }
        function refresh(): void { st.refresh() }
        function caps(): void { st.caps() }
        // what each bar holds right now (2026-11-30, for debugging the layout): zones, their size, each module
        function layout(): string {
            return JSON.stringify({ pos: root.pos, style: root.barStyle, start: root.startMods, end: root.endMods,
                bars: barsV.instances.map(b => b.describe()) })
        }
    }

    // ================= layout (2026-11-30, settings bar.* / workspaces.style) =================
    // Position: top (default) | bottom | left | right. On the sides the bar is a column: the orbs stack, and the
    // island and the window name turn a quarter (they read bottom-up on the left, top-down on the right,
    // like a book's spine); A.VOL 62 becomes two lines. Style: edge (along the screen edge, as before) |
    // floating (a Panel off the edge, with the blueprint overshoot lines like every HALO panel) | compact
    // (thinner, smaller island). Modules: two zones (start = left / top, end = right / bottom), each in the order
    // of bar.start / bar.end (unknown ids dropped, missing ones appended); bar.hidden hides any of them or the
    // island. Workspaces: orbs | numbers | both.
    // Plugins (2026-12-03, common/Plugins.qml): every installed + enabled plugin with a bar module is "plugin:ID"
    // in these zones — where bar.start / bar.end put it, else at the end of the zone its plugin.json asks for.
    // Its QML loads by URL in the slot with `halo` (BarCtx); off / uninstalled = not loaded, nothing left here.
    // The cava module was built in until then; it is the visualizer plugin now (with the music panel).
    readonly property var barCfg: Sys.cfg("bar")
    readonly property string pos: ["top", "bottom", "left", "right"].indexOf(barCfg.position) >= 0 ? barCfg.position : "top"
    readonly property bool vert: pos === "left" || pos === "right"
    readonly property string barStyle: ["edge", "floating", "compact"].indexOf(barCfg.style) >= 0 ? barCfg.style : "edge"
    readonly property bool floating: barStyle === "floating"
    readonly property bool compact: barStyle === "compact"
    // auto-hide (2026-12-13, the user: the bar felt like too much over open windows; bar.autohide, off by
    // default): while the screen's workspace has a tiled window the bar slides off its edge and gives its room
    // back, so windows take the whole height. The pointer at that edge (a 3 px strip stays mapped and takes the
    // hover) brings it back, and its room with it: the windows move down out of its way (2026-12-13, the user:
    // not over them); it leaves half a second after the pointer does. No peeks on a workspace switch or a flash
    // (each would push the windows around): while it is away on the focused screen Shared.barHidden is set, as
    // in fullscreen, so the OSD shows levels and cava stops. An empty workspace or floating windows only: always there.
    readonly property bool autohide: barCfg.autohide === true
    // ...and it stays while a panel that drops from it is open (2026-12-13, the user): the hub, the notification
    // centre, the old menus, plugin panels. Hyprland announces each layer surface (openlayer / closelayer >> its
    // namespace), so no part has to report it; a menu opened from a key brings the bar (and its room) back.
    property var menusUp: ({})
    readonly property bool menuOpen: Object.keys(menusUp).length > 0
    Connections {
        target: Hyprland
        function onRawEvent(e) {
            if (e.name !== "openlayer" && e.name !== "closelayer") return
            const ns = String(e.data || "").trim()
            if (!/^(hub|notifications-menu|[a-z]+-menu|plugin-[a-z0-9-]+)$/.test(ns)) return
            const m = Object.assign({}, root.menusUp)
            if (e.name === "openlayer") m[ns] = true; else delete m[ns]
            root.menusUp = m
        }
    }
    readonly property real thick: Theme.s(vert ? (compact ? 50 : 60) : (compact ? 34 : Theme.barHeight))   // across the bar
    readonly property real islandH: Theme.s(compact ? 24 : Theme.islandHeight)
    readonly property real ov: floating ? Theme.s(Theme.overshootLen) : 0   // room for the overshoot lines
    readonly property real gapOut: floating ? Theme.s(4) : 0                // + ov = the floating panel's distance from the edge
    readonly property real pad: Theme.s(vert ? 16 : floating ? 18 : Theme.barPad)
    readonly property real turn: pos === "left" ? -90 : 90
    readonly property string wsStyle: ["orbs", "numbers", "both"].indexOf(Sys.cfg("workspaces").style) >= 0 ? Sys.cfg("workspaces").style : "orbs"
    readonly property var hiddenMods: Array.isArray(barCfg.hidden) ? barCfg.hidden : []
    function shown(id) { return hiddenMods.indexOf(id) < 0 }
    readonly property var known: ({ start: ["go", "workspaces", "window"], end: ["modes", "volume", "battery", "notifications"] })
    function isPlug(id) { return typeof id === "string" && id.startsWith("plugin:") }
    readonly property var plugMods: Plugins.on("bar").map(p => ({ id: "plugin:" + p.id, zone: p.bar.zone }))
    function zone(z) {
        const ok = id => known[z].indexOf(id) >= 0 || plugMods.some(m => m.id === id)
        const want = Array.isArray(barCfg[z]) ? barCfg[z].filter((id, i, a) => ok(id) && a.indexOf(id) === i) : []
        const placed = id => ["start", "end"].some(zz => Array.isArray(barCfg[zz]) && barCfg[zz].indexOf(id) >= 0)
        // a plugin's module nobody placed yet goes at the end of the zone its plugin.json asks for
        const fresh = plugMods.filter(m => m.zone === z && !placed(m.id)).map(m => m.id)
        return want.concat(known[z].filter(id => want.indexOf(id) < 0)).concat(fresh).filter(id => shown(id))
    }
    // a module with nothing to show right now takes no room (no battery on a desktop, no mode on)
    readonly property bool anyMode: st.recStart > 0 || st.panicOn || st.lofiOn || st.gameOn || st.focusOn || st.awakeOn || st.ghostOn || st.privWord !== ""
    function present(id) { return id === "battery" ? !!st.hasBattery : id === "modes" ? anyMode : true }
    // what a plugin sees of the bar (live: it follows the position / style), on top of PluginCtx (cfg, theme, sys)
    component BarCtx: PluginCtx {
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
        font.pixelSize: Theme.t(size)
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
        // where the last shown module ends (2026-12-14): the Grid's own size keeps one spacing too many at its
        // end (its Repeater counts as a cell), so the end zone sat a gap further in than the start one
        readonly property real used: {
            let m = 0
            for (const c of children)
                if (c.visible && c.width > 0 && c.height > 0) m = Math.max(m, root.vert ? c.y + c.height : c.x + c.width)
            return m
        }
    }
    component Dot: Item {
        width: Theme.s(13); height: Theme.s(14)
        Rectangle {
            anchors.centerIn: parent
            width: Theme.s(7); height: width; radius: width / 2
            color: Theme.alarm
            opacity: st.pulse.on ? 1 : 0.25
            Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutSine } }
        }
    }
    // a 1 px divider in the middle of the gap before every module (2026-12-11, the reference's thin column rules):
    // a child of the module's Loader, hidden on the zone's first one (it sits at 0) and on an empty one
    component Sep: Rectangle {
        readonly property Item ld: parent
        readonly property real gap: Theme.s(root.vert ? 14 : 16)
        visible: ld !== null && ld.width > 0 && ld.height > 0 && (root.vert ? ld.y > 0 : ld.x > 0)
        x: root.vert ? (ld.width - width) / 2 : -gap / 2
        y: root.vert ? -gap / 2 : (ld.height - height) / 2
        width: root.vert ? Theme.s(12) : 1
        height: root.vert ? 1 : Theme.s(12)
        color: Theme.hairline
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
        property string note: ""         // a small word after the value (battery: AC)
        property bool dim: false         // the value is "off" (muted)
        property string widest: ""       // the value's room is kept at least this wide: 9 → 10 doesn't push the row
        implicitWidth: root.vert ? root.thick : hrow.implicitWidth
        implicitHeight: root.vert ? vcol.implicitHeight + Theme.s(6) : root.thick
        // horizontal (2026-12-11): the label small and quiet, the value bright and a step bigger, the level as a
        // hairline under the row — the eye reads the numbers, not the letters
        Row {
            id: hrow
            visible: !root.vert
            y: (parent.height - height) / 2 - Theme.s(2)
            spacing: Theme.s(5)
            Mono {
                anchors.baseline: valT.baseline
                text: sl.letter + "." + sl.label; color: Theme.muted; size: Theme.fsLabel
                font.letterSpacing: Theme.s(0.6)
            }
            Dot { visible: sl.dot; anchors.verticalCenter: valT.verticalCenter }
            Mono {
                id: valT
                text: sl.value; size: Theme.fsMeta + 1; font.weight: Font.Medium
                width: Math.max(implicitWidth, wideM.advanceWidth)
                color: sl.alarm ? Theme.alarmSoft : sl.dim ? Theme.muted : Theme.glow
                TextMetrics { id: wideM; font: valT.font; text: sl.widest }
            }
            Mono {
                visible: sl.note !== ""
                anchors.baseline: valT.baseline
                text: sl.note; color: Theme.muted; size: Theme.fsLabel - 1
            }
        }
        Rectangle {
            visible: !root.vert && sl.level >= 0
            x: hrow.x; y: hrow.y + hrow.height + Theme.s(3)
            width: hrow.width; height: 1
            color: Qt.alpha(Theme.glow, 0.12)
            Rectangle {
                height: 1
                width: parent.width * Math.max(0, Math.min(1, sl.level))
                Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: sl.alarm ? Theme.alarm : Theme.peri }
                    GradientStop { position: 1; color: sl.alarm ? Theme.alarmSoft : Theme.glow }
                }
            }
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
        model: Quickshell.screens.filter(s => Sys.barOn(s))   // 2026-12-24: display.ext_bar (Settings → Screens)
        PanelWindow {
            id: bar
            required property var modelData
            screen: modelData
            readonly property var mon: Hyprland.monitorFor(modelData)
            readonly property var ws: mon ? mon.activeWorkspace : null
            visible: !st.ipcHidden && !(ws && ws.hasFullscreen)

            WlrLayershell.namespace: "bar"
            WlrLayershell.layer: WlrLayer.Top
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            anchors { top: root.pos !== "bottom"; bottom: root.pos !== "top"; left: root.pos !== "right"; right: root.pos !== "left" }
            // auto-hide: no layer margin (a floating bar's gap is drawn inside the window instead), so the edge
            // strip always touches the screen edge. Changing the margin as it tucked made a loop: the pointer at
            // the edge brought it back, the margin moved it off the pointer, it tucked again… (2026-12-13)
            readonly property real gapNow: root.autohide ? 0 : root.gapOut
            readonly property real edgePad: root.autohide ? root.gapOut : 0
            margins { top: bar.gapNow; bottom: bar.gapNow; left: bar.gapNow; right: bar.gapNow }
            implicitHeight: root.vert ? 0 : root.thick + 2 * root.ov + edgePad
            implicitWidth: root.vert ? root.thick + 2 * root.ov + edgePad : 0
            // Hyprland adds the margin on the bar's edge; the overshoot room past the panel is not reserved
            exclusiveZone: tucked ? 0 : root.thick + root.ov + edgePad

            // ---------- auto-hide ----------
            readonly property bool busy: ws !== null && Sys.hasTiled(ws)
            property bool hold: false            // the pointer left a moment ago
            readonly property bool tucked: root.autohide && busy && !hold && !barHov.hovered && !root.menuOpen
            // the focused screen's bar away = hidden for the other parts (OSD levels, cava), like fullscreen
            Binding { target: st; property: "tucked"; value: bar.tucked; when: bar.mon !== null && bar.mon === Hyprland.focusedMonitor }
            HoverHandler { id: barHov; onHoveredChanged: if (!hovered) { bar.hold = true; holdT.restart() } }
            Timer { id: holdT; interval: 450; onTriggered: bar.hold = false }
            // tucked: only the edge strip takes input (the pointer reaching the edge brings the bar back)
            Item {
                id: edgeStrip
                x: root.pos === "right" ? parent.width - width : 0
                y: root.pos === "bottom" ? parent.height - height : 0
                width: root.vert ? Math.max(1, Theme.s(3)) : parent.width
                height: root.vert ? parent.height : Math.max(1, Theme.s(3))
            }
            property Region stripRegion: Region { item: edgeStrip }
            mask: tucked ? stripRegion : null
            color: "transparent"

            function describe() {
                const z = g => ({ w: Math.round(g.width), h: Math.round(g.height), x: Math.round(g.x), y: Math.round(g.y),
                    kids: Array.from(g.children).map(c => (c.modelData || "?") + ":" + (c.visible ? "v" : "h") + ":" + (c.item ? Math.round(c.item.width) + "x" + Math.round(c.item.height) : "none")) })
                return { screen: bar.modelData.name, w: Math.round(bar.width), h: Math.round(bar.height), start: z(startZone), end: z(endZone) }
            }
            // ---------- the modules ----------
            function comp(id) {
                return ({ go: goC, workspaces: wsC, window: windowC, modes: modesC,
                          volume: volumeC, battery: batteryC, notifications: notifC })[id] || null
            }
            Component {
                id: goC
                Text {
                    text: "[go]"
                    font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: Theme.t(15)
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
                    Behavior on head { NumberAnimation { duration: Theme.durGlide; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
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
            Component {
                id: modesC
                Zone {
                    spacing: Theme.s(6)
                    ModeChip { text: "REC"; alarm: true; visible: st.recStart > 0; onClicked: Sys.script("record.sh") }
                    ModeChip { text: "PANIC"; alarm: true; visible: st.panicOn; onClicked: Sys.script("privacy-menu.sh") }
                    ModeChip { text: "LOFI"; visible: st.lofiOn; onClicked: Sys.script("lofi-mode.sh") }
                    ModeChip { text: "GAME"; visible: st.gameOn; onClicked: Sys.script("game-mode.sh") }
                    ModeChip { text: "FOCUS"; visible: st.focusOn && !st.lofiOn; onClicked: Sys.script("focus-mode.sh") }
                    ModeChip { text: "AWAKE"; visible: st.awakeOn; onClicked: Sys.script("awake-mode.sh") }
                    ModeChip { text: "GHOST"; visible: st.ghostOn; onClicked: Sys.script("privacy-menu.sh") }
                    // the PRIV slot is gone (2026-11-25): a red chip only while something listens / watches
                    ModeChip { text: st.privWord; alarm: true; visible: st.privWord !== ""; onClicked: Sys.script("privacy-menu.sh") }
                }
            }
            Component {
                id: volumeC
                Slot {
                    letter: "A"; label: "VOL"; value: st.muted ? (root.vert ? "mute" : "—") : String(st.vol)
                    dim: st.muted; widest: "100"
                    level: st.muted ? 0 : st.vol / 100
                    onScrolled: (dir) => Sys.sh("pactl set-sink-volume @DEFAULT_SINK@ " + (dir > 0 ? "+5%" : "-5%"))
                    onLeftClicked: Sys.script("audio-menu.sh")
                    onMiddleClicked: Sys.sh("pactl set-sink-mute @DEFAULT_SINK@ toggle")
                }
            }
            Component {
                id: batteryC
                Slot {
                    visible: st.hasBattery
                    letter: "B"; label: "BAT"
                    // plugged: "84% AC", or FULL once it's there (was "100%+")
                    readonly property bool full: st.plugged && st.battPct >= 99
                    value: full ? "FULL" : st.battPct + "%" + (root.vert && st.plugged ? "+" : "")
                    note: !root.vert && st.plugged && !full ? "AC" : ""
                    widest: "100%"
                    alarm: !st.plugged && st.battPct <= 10
                    level: st.battPct / 100
                    onLeftClicked: Sys.script("battery-menu.sh")
                }
            }
            Component {
                id: notifC
                Item {
                    id: nItem
                    readonly property bool quiet: Shared.dnd || Shared.autoQuiet !== ""
                    readonly property bool some: Shared.notifCount > 0
                    implicitWidth: root.vert ? root.thick : nRow.implicitWidth
                    implicitHeight: root.vert ? nTxt.implicitHeight + Theme.s(8) : root.thick
                    // horizontal (2026-12-11): "N." quiet; the count lights up with a dot only when there is
                    // something — N.0 used to shine as bright as N.5
                    Row {
                        id: nRow
                        visible: !root.vert
                        anchors.centerIn: parent   // centred: no level line under it (2026-12-14, was 2 px up like VOL / BAT)
                        spacing: Theme.s(3)
                        Mono { anchors.baseline: nVal.baseline; text: "N."; color: Theme.muted; size: Theme.fsLabel }
                        Rectangle {
                            visible: nItem.some && !nItem.quiet
                            anchors.verticalCenter: nVal.verticalCenter
                            width: Theme.s(5); height: width; radius: width / 2
                            color: Theme.peri
                        }
                        Mono {
                            id: nVal
                            size: Theme.fsMeta + 1
                            text: Shared.dnd ? "DND" : Shared.autoQuiet !== "" ? "QUIET" : String(Shared.notifCount)
                            color: nItem.quiet || nItem.some ? Theme.glow : Theme.muted
                            font.weight: nItem.some || nItem.quiet ? Font.Bold : Font.Normal
                        }
                    }
                    Mono {
                        id: nTxt
                        visible: root.vert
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
                // auto-hide: the floating gap, drawn here on every side but the inner one
                anchors.topMargin: root.ov + (root.pos === "bottom" ? 0 : bar.edgePad)
                anchors.bottomMargin: root.ov + (root.pos === "top" ? 0 : bar.edgePad)
                anchors.leftMargin: root.ov + (root.pos === "right" ? 0 : bar.edgePad)
                anchors.rightMargin: root.ov + (root.pos === "left" ? 0 : bar.edgePad)
                // auto-hide: the whole bar slides off its edge (and fades, so nothing lingers at the edge)
                readonly property real away: (root.vert ? bar.width : bar.height) + root.gapOut
                opacity: bar.tucked ? 0 : 1
                transform: Translate {
                    x: !bar.tucked ? 0 : root.pos === "left" ? -frame.away : root.pos === "right" ? frame.away : 0
                    y: !bar.tucked ? 0 : root.pos === "top" ? -frame.away : root.pos === "bottom" ? frame.away : 0
                    Behavior on x { NumberAnimation { duration: Sys.still ? 0 : 260; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
                    Behavior on y { NumberAnimation { duration: Sys.still ? 0 : 260; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
                }
                Behavior on opacity { NumberAnimation { duration: Sys.still ? 0 : 220 } }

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
                // (now a plugin's) spilled past a floating / compact bar (2026-11-30)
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
                        Loader { id: ld; required property string modelData
                                 // a plugin's item may set `away` (nothing to show now): the zone gives it no room
                                 visible: root.present(ld.modelData) && !(item && item.away === true)
                                 sourceComponent: root.isPlug(modelData) ? null : bar.comp(modelData)
                                 source: root.isPlug(modelData) ? Plugins.url(modelData.slice(7)) : ""
                                 BarCtx { id: ldc; pid: ld.modelData.slice(7) }
                                 Sep {}
                                 onLoaded: if (root.isPlug(modelData) && item) item.halo = ldc }
                    }
                }

                // ---------- island ----------
                // safe mode (2026-11-24, mockup 14c): the island gives its place to an inverted SAFE MODE chip
                Island {
                    st: st; islandH: root.islandH
                    visible: !root.vert && !safeFile.loaded && root.shown("island")
                    anchors.centerIn: parent
                }
                IslandV {
                    st: st; islandH: root.islandH; turn: root.turn
                    visible: root.vert && !safeFile.loaded && root.shown("island")
                    anchors.centerIn: parent
                }
                Turn {
                    visible: safeFile.loaded
                    anchors.centerIn: parent
                    Rectangle {
                        width: safeT.width + Theme.s(16); height: Theme.s(18)
                        color: Theme.glow
                        Text { id: safeT; anchors.centerIn: parent; text: "SAFE MODE"; font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: Theme.t(Theme.fsMeta); color: Theme.ink }
                    }
                }

                // ---------- end (right / bottom) ----------
                Zone {
                    id: endZone
                    x: root.vert ? (parent.width - width) / 2 : parent.width - used - root.pad
                    y: root.vert ? parent.height - used - root.pad : (parent.height - height) / 2
                    Repeater {
                        model: root.endMods
                        Loader { id: ld2; required property string modelData
                                 // a plugin's item may set `away` (nothing to show now): the zone gives it no room
                                 visible: root.present(ld2.modelData) && !(item && item.away === true)
                                 sourceComponent: root.isPlug(modelData) ? null : bar.comp(modelData)
                                 source: root.isPlug(modelData) ? Plugins.url(modelData.slice(7)) : ""
                                 BarCtx { id: ld2c; pid: ld2.modelData.slice(7) }
                                 Sep {}
                                 onLoaded: if (root.isPlug(modelData) && item) item.halo = ld2c }
                    }
                }
                }
            }
        }
    }

}