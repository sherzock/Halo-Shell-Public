// Overview (2026-11-24): SUPER+Tab and SUPER+U on one screen, mockup 08 (Overview.dc.html; mockup px 1440×900,
// Light mode (2026-11-25): text and lines use Theme.glow (ink on paper), not the fixed darkGlow — they were white on paper.
// y from the screen top — the window starts under the real 44 px bar).
// Overview (behaviour ported from the old overview/Overview.qml): workspaces 1..max(4, highest used, current),
// one empty "NEW" after them and the scratchpad (PAD · SUPER X), each with live thumbnails of its windows
// laid out as on screen. Click a window → go to it · click a workspace → go · drag a window onto another
// workspace (NEW too) → move it there without following · middle-click a window → close it.
// Setups (ported from the old setups-menu): the cards of ~/.config/hypr/setups.json; choosing one runs
// hypr/scripts/setup.py ID (1st group = main workspace, the rest go to the next free ones; windows already
// open are moved, not opened twice). Modes shown as the mockup: GAME, TIMER + FOCUS (pomodoro), FOCUS.
// Keys: ↑/↓ switch row · ←/→ (Tab) pick · ⏎ go / run · 1–9 direct (workspace or setup, by row) · X the
// scratchpad · Esc close. Middle-click a window closes it.
// IPC "overview" and "setups": toggle(ARG) → opened | closed (qs-menu.sh contract), close(). SUPER+Tab opens
// on the overview row, SUPER+U on the setups row; the same key again closes.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../common"

Scope {
    id: root
    property bool open: false
    // opens on the monitor with focus (2026-11-26), and stays there while open
    property var scr: Quickshell.screens[0]
    Connections { target: root; function onOpenChanged() { if (root.open) root.scr = Sys.focusedScreen } }
    property string row: "ws"              // ws | setups
    property int selected: 1                // workspace id (-99 = the scratchpad)
    property int setupSel: 0

    function show(r) {
        row = r
        selected = Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : 1
        setupSel = 0
        refresh(); monP.running = true; if (!listP.running) listP.running = true
        open = true
        Sys.sound("open")
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function hide() { if (!open) return; open = false; Sys.sound("close") }
    function toggle(r) { if (open && row === r) { hide(); return "closed" } if (open) { row = r; return "switched" } show(r); return "opened" }
    // IPC (2026-12-03, memory): the handlers live in shell.qml, which loads this part on its first call; these are
    // the functions it forwards to (the part is on demand: ~18 MB until first opened)
    readonly property QtObject ipc: QtObject {
        function toggle(arg: string): string { return root.toggle("ws") }
        function setups(arg: string): string { return root.toggle("setups") }
        function close(): void { root.hide() }
    }

    // ---------- data ----------
    property var clients: []
    property var monitor: ({ width: 1920, height: 1080, scale: 1 })
    Proc { part: "overview";
        id: clientsP
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector { onStreamFinished: { try { root.clients = JSON.parse(text).filter(c => c.mapped && !c.hidden) } catch (e) { clientsP.bad(e, text) } } }
    }
    function refresh() { clientsP.running = false; clientsP.running = true }
    Proc { part: "overview";
        id: monP
        command: ["hyprctl", "monitors", "-j"]
        stdout: StdioCollector { onStreamFinished: { try { const ms = JSON.parse(text); root.monitor = ms.find(m => m.focused) || ms[0] || root.monitor } catch (e) { monP.bad(e, text) } } }
    }
    Connections {   // windows that open / close / move while it is up
        target: Hyprland
        enabled: root.open
        function onRawEvent(ev) { if (/^(openwindow|closewindow|movewindow|windowtitle)/.test(ev.name)) refreshT.restart() }
    }
    Timer { id: refreshT; interval: 150; onTriggered: root.refresh() }
    readonly property real monW: monitor.width / (monitor.scale || 1)
    readonly property real monH: monitor.height / (monitor.scale || 1)

    readonly property var workspaces: {
        let top = 4
        for (const c of clients) if (c.workspace.id > 0) top = Math.max(top, c.workspace.id)
        if (Hyprland.focusedWorkspace) top = Math.max(top, Hyprland.focusedWorkspace.id)
        const list = []
        for (let i = 1; i <= Math.min(top, 10); i++) list.push(i)
        const used = new Set(clients.map(c => c.workspace.id))
        if (used.has(list[list.length - 1]) && top < 10) list.push(top + 1)
        return list.concat([-99])
    }
    function wins(id) { return clients.filter(c => id === -99 ? c.workspace.name === "special:magic" : c.workspace.id === id) }
    function bare(a) { return String(a).replace(/^0x/, "") }
    function toplevel(addr) { for (const t of Hyprland.toplevels.values) if (bare(t.address) === bare(addr)) return t; return null }
    function goWorkspace(id) {
        if (id === -99) Hyprland.dispatch(`hl.dsp.workspace.toggle_special("magic")`)
        else Hyprland.dispatch(`hl.dsp.focus({workspace=${id}})`)
        hide()
    }
    function goWindow(addr) { Hyprland.dispatch(`hl.dsp.focus({window="address:${addr}"})`); hide() }
    function moveWindow(addr, ws) {
        const target = ws === -99 ? `"special:magic"` : ws
        Hyprland.dispatch(`hl.dsp.window.move({workspace=${target}, follow=false, window="address:${addr}"})`)
        refreshT.restart()
    }
    function closeWindow(addr) { Hyprland.dispatch(`hl.dsp.window.close({window="address:${addr}"})`); refreshT.restart() }

    // setups
    readonly property string setupScript: Sys.hyprScripts + "/setup.py"
    property var setups: []
    Proc { part: "overview"; id: listP; command: [root.setupScript, "list"]; stdout: StdioCollector { onStreamFinished: { try { root.setups = JSON.parse(text) } catch (e) { root.setups = [] } } } }
    function launch(i) { const s = setups[i]; if (!s) return; Quickshell.execDetached([setupScript, s.id]); hide() }
    function modesText(m) {
        m = m || []
        const out = []
        if (m.includes("game")) out.push("GAME")
        if (m.includes("pomodoro")) out.push("TIMER + FOCUS")
        else if (m.includes("focus")) out.push("FOCUS")
        return out.length ? out.join(" · ") : "no modes"
    }

    Ambient { id: amb; running: root.open }

    PanelWindow {
        id: win
        FitProbe { name: "overview"; window: win }   // halo fit (tools/test-screens.sh)
        visible: root.open || stage.opacity > 0
        screen: root.scr
        WlrLayershell.namespace: "overview"
        Cover { name: "overview"; on: root.open }   // the desktop steps back meanwhile (2026-12-16)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore   // full screen, over the bar (2026-11-25, the user's call)
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        // 2026-12-24: the mockup (1440×900) fits whichever side is tighter (a 21:9 screen). Landscape keeps the whole
        // width (a wide screen gets wide workspace tiles); 2026-12-26: portrait turns the frame to 900×1440, the
        // workspaces in rows of 4, the setups in 2 columns, the hints under the titles
        readonly property bool portrait: Sys.portrait(width, height)
        readonly property real u: Sys.mockU(width, height)
        function at(land, port) { return portrait ? port : land }
        function px(v) { return v * u }
        function py(v) { return v * u }   // mockup y (the bar strip is empty backdrop now)

        Item {
            id: stage
            anchors.fill: parent
            opacity: root.open ? 1 : 0
            // closing: the content leaves first (Enter's exit, .3 s), the veil follows a beat later (2026-11-25)
            Behavior on opacity { NumberAnimation { duration: root.open ? 250 : 380; easing.type: root.open ? Easing.Linear : Easing.InQuad } }
            Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.ink, 0.84) }
            Glow { x: parent.width / 2 - width / 2; y: win.py(330) - height / 2; width: win.px(1300); color: Theme.peri; strength: 0.2; falloff: 1 }
            Grain { anchors.fill: parent; t: amb.t; strength: 0.14 }
            MouseArea { anchors.fill: parent; onClicked: root.hide() }
            // the content, revealed by Enter on every open (2026-11-25); the veil, glow and grain above just fade
            Item {
                id: content
                width: win.portrait ? win.px(900) : parent.width; height: win.portrait ? win.px(1440) : parent.height
                anchors.centerIn: parent
                // the setups start under the workspaces, however many rows those take (mockup px)
                readonly property real setTop: win.portrait ? (wsRow.y + wsRow.height) / win.u + 96 : 412

                // ================= overview =================
                Text { x: win.px(64); y: win.py(68); text: Sys.key("Workspaces: Overview", "SUPER + TAB"); font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: root.row === "ws" ? Theme.glow : Theme.soft2 }
                Text { x: win.px(62); y: win.py(80); text: "Overview"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(52); font.letterSpacing: -win.px(52) * 0.05; color: Theme.glow; opacity: root.row === "ws" ? 1 : 0.55 }
                Column {
                    // placed, not anchored: an anchor turned off for portrait kept the column where it was (tools/test-screens.sh)
                    x: win.portrait ? win.px(64) : parent.width - width - win.px(64); y: win.py(win.at(102, 148))
                    Repeater {
                        model: ["click a window → go · click a workspace → go · drag a window to another workspace",
                                "← → pick · ⏎ go · 1-9 direct · X pad · middle-click closes · live thumbnails"]
                        Text { required property string modelData; anchors.right: parent.right; text: modelData; font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.3; color: Theme.soft2
                               wrapMode: win.portrait ? Text.WordWrap : Text.NoWrap
                               // portrait only: full width, wrapped. Bound always (to implicitWidth in landscape), the width
                               // and the right anchor in a Column made a binding loop (2026-12-26, the CI)
                               Binding on width { when: win.portrait; value: content.width - 2 * win.px(64) } }
                    }
                }
                Grid {
                    id: wsRow
                    x: win.px(64); y: win.py(win.at(160, 206))
                    columnSpacing: win.px(14); rowSpacing: win.px(24)
                    columns: win.portrait ? 4 : Math.max(1, root.workspaces.length)
                    readonly property real tileW: (content.width - 2 * win.px(64) - columnSpacing * (columns - 1)) / columns
                    Repeater {
                        model: root.workspaces
                        Item {
                            id: wsCol
                            required property int modelData
                            readonly property int wsId: modelData
                            readonly property bool pad: wsId === -99
                            readonly property var ws: root.wins(wsId)
                            readonly property bool isNew: !pad && ws.length === 0 && wsId === root.workspaces[root.workspaces.length - 2] && wsId > 4
                            readonly property bool chosen: root.row === "ws" && root.selected === wsId
                            readonly property bool here: Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.id === wsId
                            width: wsRow.tileW; height: win.px(160)
                            // the chosen frame (header + tile)
                            Rectangle {
                                visible: wsCol.chosen
                                x: -win.px(6); y: -win.px(8); width: parent.width + win.px(12); height: parent.height + win.px(8)
                                color: "transparent"; border.width: 1; border.color: Theme.glow
                                Glow { anchors.centerIn: parent; width: parent.width * 1.3; color: Theme.peri; strength: 0.18; falloff: 1; z: -1 }
                            }
                            Row {
                                spacing: win.px(8)
                                Rectangle {
                                    width: win.px(18); height: width; radius: width / 2
                                    color: wsCol.here ? Theme.lilac : "transparent"; border.width: 1; border.color: Theme.glow
                                    Text { anchors.centerIn: parent; text: wsCol.pad ? "X" : wsCol.wsId; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: wsCol.here ? Theme.ink : Theme.glow }
                                }
                                Text { anchors.verticalCenter: parent.verticalCenter; visible: wsCol.pad || wsCol.isNew || Sys.wsName(wsCol.wsId) !== String(wsCol.wsId); text: wsCol.pad ? "PAD · SUPER X" : wsCol.isNew ? "NEW" : Sys.wsName(wsCol.wsId).toUpperCase();   // workspaces.names (2026-11-26)
                                     elide: Text.ElideRight; width: Math.min(implicitWidth, win.px(90)); font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.glow }
                            }
                            Text { anchors.right: parent.right; y: win.px(2); visible: wsCol.ws.length > 0; text: wsCol.ws.length + (wsCol.ws.length === 1 ? " window" : " windows"); font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft2 }
                            Rectangle {
                                id: tile
                                y: win.px(26); width: parent.width; height: win.px(134)
                                color: drop.containsDrag ? Qt.alpha(Theme.peri, 0.25) : tileMa.containsMouse ? Qt.alpha(Theme.peri, 0.12) : Qt.alpha(Theme.ink, 0.6)
                                border.width: 1; border.color: drop.containsDrag ? Theme.lilac : Qt.alpha(Theme.glow, 0.3)
                                clip: true
                                // the scratchpad: hatched
                                Repeater {
                                    model: { const n = Math.ceil((tile.width + tile.height) / win.px(10)); return wsCol.pad && isFinite(n) ? Math.max(0, Math.min(400, n)) : 0 }   // 2026-11-28: px(10) is 0 for a frame while the window has no height → Infinity, which Qt read as -1 ("Model size of -1")   // tile size is briefly negative while laying out
                                    Rectangle {
                                        required property int index
                                        x: index * win.px(10) - tile.height; y: tile.height / 2; width: Math.hypot(tile.height, tile.height); height: 1
                                        rotation: -45; transformOrigin: Item.Left; color: Qt.alpha(Theme.glow, 0.08)
                                    }
                                }
                                Text {
                                    anchors.centerIn: parent; visible: wsCol.ws.length === 0
                                    text: wsCol.pad ? "empty scratchpad" : wsCol.isNew ? "drop here → new workspace" : "empty"
                                    font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.muted
                                }
                                MouseArea { id: tileMa; anchors.fill: parent; hoverEnabled: true; onClicked: root.goWorkspace(wsCol.wsId) }
                                DropArea {
                                    id: drop
                                    anchors.fill: parent
                                    keys: ["window"]
                                    onDropped: (d) => { if (d.source && d.source["ws"] !== wsCol.wsId) { d.source["landed"] = true; root.moveWindow(d.source["addr"], wsCol.wsId) } }
                                }
                                // windows, laid out as on screen
                                Repeater {
                                    model: wsCol.ws
                                    Item {
                                        id: w
                                        required property var modelData
                                        readonly property string addr: modelData.address
                                        readonly property int ws: wsCol.wsId
                                        readonly property real k: Math.min((tile.width - win.px(8)) / root.monW, (tile.height - win.px(8)) / root.monH)
                                        readonly property real ox: (tile.width - root.monW * k) / 2
                                        readonly property real oy: (tile.height - root.monH * k) / 2
                                        x: wsCol.pad ? win.px(6) : ox + (modelData.at[0] - root.monitor.x) * k
                                        y: wsCol.pad ? win.px(6) : oy + (modelData.at[1] - root.monitor.y) * k
                                        width: wsCol.pad ? tile.width - win.px(12) : Math.max(win.px(12), modelData.size[0] * k)
                                        height: wsCol.pad ? tile.height - win.px(12) : Math.max(win.px(12), modelData.size[1] * k)
                                        Drag.active: wma.drag.active
                                        Drag.keys: ["window"]
                                        Drag.source: w
                                        Drag.hotSpot.x: width / 2; Drag.hotSpot.y: height / 2
                                        z: wma.drag.active ? 10 : 0
                                        // dropped on another workspace (2026-11-25): the item snaps home at once, but its
                                        // picture stays where it was dropped and fades there until the window list
                                        // refreshes and this delegate goes — it used to flash back in the old tile first
                                        property bool landed: false
                                        property real lx: 0
                                        property real ly: 0
                                        Timer { running: w.landed; interval: 1500; onTriggered: w.landed = false }   // the move failed: show it again
                                        // while dragged it is drawn in dragLayer, above every tile (2026-11-25: it was
                                        // clipped by its own tile and slid under the next workspaces). The item itself
                                        // still moves and carries the Drag; only its picture is lifted out.
                                        ShaderEffectSource {
                                            parent: dragLayer
                                            visible: wma.drag.active || w.landed
                                            sourceItem: wma.drag.active || w.landed ? w : null
                                            hideSource: true
                                            live: true
                                            width: w.width; height: w.height
                                            x: w.landed ? w.lx : (w.x, w.y, wsCol.x, w.mapToItem(dragLayer, 0, 0).x)
                                            y: w.landed ? w.ly : (w.x, w.y, wsCol.y, w.mapToItem(dragLayer, 0, 0).y)
                                            opacity: w.landed ? 0 : 1
                                            Behavior on opacity { enabled: w.landed; NumberAnimation { duration: 260; easing.type: Easing.OutQuad } }
                                            scale: w.landed ? 0.9 : 1.06
                                            Behavior on scale { enabled: w.landed; NumberAnimation { duration: 260; easing.type: Easing.OutQuad } }
                                            Glow { anchors.centerIn: parent; width: parent.width * 1.6; height: parent.height * 1.6; color: Theme.peri; strength: 0.22; falloff: 1; z: -1 }
                                        }
                                        Rectangle {
                                            anchors.fill: parent; clip: true
                                            color: Qt.alpha(Theme.peri, 0.14)
                                            border.width: 1; border.color: wma.containsMouse ? Theme.lilac : Qt.alpha(Theme.glow, 0.55)
                                            ScreencopyView {
                                                anchors.fill: parent; anchors.margins: 1
                                                live: root.open
                                                // only while open (2026-11-26): with live off it still held every window's
                                                // last full-size frame between uses
                                                captureSource: { const t = root.open ? root.toplevel(w.addr) : null; return t ? t.wayland : null }
                                                opacity: 0.85
                                            }
                                            Rectangle { anchors.fill: parent; gradient: Gradient { GradientStop { position: 0.5; color: "transparent" } GradientStop { position: 1; color: Qt.alpha(Theme.ink, 0.85) } } }
                                            Text { x: win.px(6); y: win.px(5); text: w.modelData.class; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft; width: parent.width - win.px(10); elide: Text.ElideRight }
                                            Text { x: win.px(6); anchors.bottom: parent.bottom; anchors.bottomMargin: win.px(5); width: parent.width - win.px(10); elide: Text.ElideRight
                                                   text: (w.modelData.class || "").replace(/^.*\./, "").replace(/^./, ch => ch.toUpperCase())
                                                   font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(13); color: Theme.glow }
                                        }
                                        MouseArea {
                                            id: wma
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                                            drag.target: w
                                            onReleased: (m) => { if (drag.active || w.Drag.active) { const p = w.mapToItem(dragLayer, 0, 0); w.lx = p.x; w.ly = p.y; w.Drag.drop(); w.x = Qt.binding(() => wsCol.pad ? win.px(6) : w.ox + (w.modelData.at[0] - root.monitor.x) * w.k); w.y = Qt.binding(() => wsCol.pad ? win.px(6) : w.oy + (w.modelData.at[1] - root.monitor.y) * w.k) } }
                                            onClicked: (m) => { if (m.button === Qt.MiddleButton) root.closeWindow(w.addr); else root.goWindow(w.addr) }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Text {
                    x: win.px(64); y: win.portrait ? wsRow.y + wsRow.height + win.px(26) : win.py(352)
                    readonly property var ws: root.wins(root.selected)
                    text: root.row === "ws" ? (root.selected === -99 ? "the scratchpad" : "workspace " + Sys.wsName(root.selected)) + " selected · " + ws.length + (ws.length === 1 ? " window" : " windows") + " · ⏎ to go"
                                            : "↑ back to the workspaces"
                    font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft
                }

                // ================= setups =================
                Text { x: win.px(64); y: win.py(content.setTop); text: Sys.key("Apps: Setups (open a set of apps across workspaces)", "SUPER + U") + " · OR RIGHT-CLICK THE WORKSPACE NUMBERS"; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: root.row === "setups" ? Theme.glow : Theme.soft2 }
                Text { x: win.px(62); y: win.py(content.setTop + 12); text: "Setups"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(52); font.letterSpacing: -win.px(52) * 0.05; color: Theme.glow; opacity: root.row === "setups" ? 1 : 0.55 }
                Column {
                    // placed, not anchored: an anchor turned off for portrait kept the column where it was (tools/test-screens.sh)
                    x: win.portrait ? win.px(64) : parent.width - width - win.px(64); y: win.py(content.setTop + win.at(34, 80))
                    Repeater {
                        model: ["setups.json → setup.py · 1st group = main workspace, the rest go to the next free ones",
                                "windows already open are moved, not opened twice · 1-" + Math.max(1, root.setups.length) + ", ← → + ⏎, esc"]
                        Text { required property string modelData; anchors.right: parent.right; text: modelData; font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.3; color: Theme.soft2
                               wrapMode: win.portrait ? Text.WordWrap : Text.NoWrap
                               // portrait only: full width, wrapped. Bound always (to implicitWidth in landscape), the width
                               // and the right anchor in a Column made a binding loop (2026-12-26, the CI)
                               Binding on width { when: win.portrait; value: content.width - 2 * win.px(64) } }
                    }
                }
                Grid {
                    id: setRow
                    x: win.px(64); y: win.py(content.setTop + win.at(88, 132))
                    columnSpacing: win.px(15); rowSpacing: win.px(15)
                    columns: win.portrait ? 2 : Math.max(1, root.setups.length)
                    readonly property real cardW: (content.width - 2 * win.px(64) - columnSpacing * (columns - 1)) / columns
                    Repeater {
                        model: root.setups
                        Rectangle {
                            id: card
                            required property var modelData
                            required property int index
                            readonly property bool chosen: root.row === "setups" && root.setupSel === index
                            readonly property var groups: modelData.groups || []
                            width: setRow.cardW; height: win.px(win.at(330, 290))
                            color: cma.containsMouse ? Qt.alpha(Theme.peri, 0.1) : Qt.alpha(Theme.ink, 0.55)
                            border.width: 1; border.color: card.chosen ? Theme.glow : Qt.alpha(Theme.glow, 0.45)
                            Glow { visible: card.chosen; anchors.centerIn: parent; width: parent.width * 1.25; color: Theme.peri; strength: 0.14; falloff: 1; z: -1 }
                            MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.launch(card.index) }
                            Rectangle {
                                x: win.px(18); y: win.px(19); width: win.px(28); height: width
                                color: card.chosen ? Theme.glow : "transparent"; border.width: 1; border.color: Theme.glow
                                Text { anchors.centerIn: parent; text: card.index + 1; font.family: Theme.mono; font.pixelSize: win.px(11); color: card.chosen ? Theme.ink : Theme.glow }
                            }
                            Text { anchors.right: parent.right; anchors.rightMargin: win.px(18); y: win.px(27); text: root.modesText(card.modelData.modes); font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(1.4); color: Theme.soft }
                            Text { x: win.px(18); y: win.px(62); text: card.modelData.name; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(50); font.letterSpacing: -win.px(50) * 0.05; color: Theme.glow }
                            Text { x: win.px(18); y: win.px(124); width: parent.width - win.px(36); elide: Text.ElideRight; text: card.modelData.desc || ""; font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(22); color: Theme.soft }
                            Column {
                                x: win.px(18); width: parent.width - win.px(36)
                                anchors.bottom: parent.bottom; anchors.bottomMargin: win.px(12)
                                Repeater {
                                    model: card.groups.slice(0, 3)
                                    Item {
                                        id: gr
                                        required property var modelData
                                        required property int index
                                        width: parent.width; height: win.px(27)
                                        Rectangle { width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.18) }
                                        Text { anchors.verticalCenter: parent.verticalCenter; text: gr.modelData.special ? "PAD" : ["MAIN", "2ND", "3RD"][gr.index]; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted }
                                        Text { x: win.px(48); anchors.verticalCenter: parent.verticalCenter; width: parent.width - x; elide: Text.ElideRight
                                               text: (gr.modelData.apps || []).map(a => a.name).join(", "); font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.glow }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // the window being dragged between workspaces is drawn here, over everything in content
            Item { id: dragLayer; parent: content; anchors.fill: parent; z: 100 }
            Enter { target: content; when: root.open }
        }

        FocusScope {
            id: keys
            anchors.fill: parent
            Keys.onPressed: (e) => {
                const k = e.key, ws = root.workspaces, i = ws.indexOf(root.selected), n = root.setups.length
                if (k === Qt.Key_Escape) root.hide()
                else if (k === Qt.Key_Up) root.row = "ws"
                else if (k === Qt.Key_Down) root.row = "setups"
                else if (root.row === "ws") {
                    if (k === Qt.Key_Right || k === Qt.Key_Tab) root.selected = ws[(i + 1) % ws.length]
                    else if (k === Qt.Key_Left || k === Qt.Key_Backtab) root.selected = ws[(i - 1 + ws.length) % ws.length]
                    else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) root.goWorkspace(root.selected)
                    else if (k >= Qt.Key_1 && k <= Qt.Key_9) root.goWorkspace(k - Qt.Key_0)
                    else if (k === Qt.Key_0) root.goWorkspace(10)
                    else if (k === Qt.Key_X) root.goWorkspace(-99)
                    else return
                } else {
                    if (n === 0) return
                    if (k === Qt.Key_Right || k === Qt.Key_Tab) root.setupSel = (root.setupSel + 1) % n
                    else if (k === Qt.Key_Left || k === Qt.Key_Backtab) root.setupSel = (root.setupSel + n - 1) % n
                    else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) root.launch(root.setupSel)
                    else if (k >= Qt.Key_1 && k < Qt.Key_1 + n) root.launch(k - Qt.Key_1)
                    else return
                }
                e.accepted = true
            }
        }
    }
}
