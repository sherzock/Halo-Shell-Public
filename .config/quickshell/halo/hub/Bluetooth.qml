// Bluetooth (2026-11-24): hub tab 05 (not mocked: the hub's language, like Wi-Fi). Ported from the old
// bt-menu/View.qml; logic in halo/backends/bt-backend.sh (bluetoothctl / pactl):
//   power, scan, devices (connected, paired, new). ⏎ = connect / disconnect / pair; → or right click =
//   options: audio mode (a2dp ↔ headset), use as output, trust, forget. Disconnect all, the manager.
// Keys: ↑/↓ choose, ⏎ the main action, → options, ← / Esc fold, S scan, O power.
// Polls every 4 s while shown (1.5 s while scanning).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../common"

FocusScope {
    id: v
    property var hub
    property var amb
    function px(n) { return Theme.s(n) }
    readonly property string backend: Sys.backends + "/bt-backend.sh"

    property var st: ({})
    readonly property bool powered: !!st.powered
    readonly property var devs: {
        const d = (st.devices || []).slice()
        const rank = x => x.connected ? 0 : x.paired ? 1 : 2
        d.sort((a, b) => rank(a) - rank(b) || a.name.localeCompare(b.name))
        return d
    }
    readonly property var connected: devs.filter(d => d.connected)
    property int sel: 0
    property string expanded: ""
    property string busy: ""
    property string error: ""

    function refresh() { if (!stateProc.running) stateProc.running = true }
    function run(key, args) {
        if (actProc.running) return
        busy = key; error = ""
        actProc.command = ["bash", backend].concat(args)
        actProc.running = true
    }
    function primary(d) {
        if (!d) return
        expanded = ""
        if (d.connected) run(d.mac, ["disconnect", d.mac])
        else if (d.paired) run(d.mac, ["connect", d.mac])
        else run(d.mac, ["pair", d.mac])
    }
    function glyph(i) {
        return ({ "audio-headset": "H", "audio-headphones": "H", "audio-card": "S", "input-mouse": "M", "input-keyboard": "K",
                  "input-gaming": "G", "input-tablet": "T", "phone": "P", "computer": "C" })[i] || "B"
    }

    // blueman is optional since 2026-11-27 (pairing: hypr/scripts/bt-agent.py): the button only when it's installed
    property bool hasManager: false
    Process { running: true; command: ["sh", "-c", "command -v blueman-manager"]; onExited: (code) => v.hasManager = code === 0 }
    Proc { part: "hub";
        id: stateProc
        command: ["bash", v.backend, "state"]
        stdout: StdioCollector { onStreamFinished: { try { v.st = JSON.parse(text) } catch (e) { stateProc.bad(e, text) } } }
    }
    Proc { part: "hub";
        id: actProc
        stderr: StdioCollector { id: actErr }
        onExited: (code) => {
            if (code !== 0) v.error = (actErr.text.trim().split("\n").pop() || "that didn't work").toLowerCase()
            v.busy = ""; v.refresh(); v.hub.refreshCtl()
        }
    }
    Timer { interval: v.st.scanning ? 1500 : 4000; repeat: true; running: v.visible && !!v.hub && v.hub.open; onTriggered: v.refresh() }

    function opened() { refresh() }
    function key(e) {
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return false
        const d = devs[sel]
        if (e.key === Qt.Key_Down || e.key === Qt.Key_J) sel = Math.min(devs.length - 1, sel + 1)
        else if (e.key === Qt.Key_Up || e.key === Qt.Key_K) sel = Math.max(0, sel - 1)
        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && v.activeFocus) primary(d)
        else if (e.key === Qt.Key_Right && d) expanded = expanded === d.mac ? "" : d.mac
        else if ((e.key === Qt.Key_Left || e.key === Qt.Key_Escape) && expanded) expanded = ""
        else if (e.key === Qt.Key_S) run("scan", ["scan"])
        else if (e.key === Qt.Key_O) run("power", ["power", powered ? "off" : "on"])
        else return false
        return true
    }

    // ================= left: devices =================
    Item {
        id: left
        x: v.px(26); y: v.px(24)
        width: parent.width - x - v.px(26) - v.px(360) - v.px(30)
        height: parent.height - y - v.px(52)

        Label { id: hd; text: "DEVICES · " + (v.st.scanning ? "SEARCHING…" : v.devs.length) }
        Flickable {
            id: flick
            anchors { top: hd.bottom; topMargin: v.px(18); left: parent.left; right: parent.right; bottom: parent.bottom }
            contentHeight: col.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            readonly property var selItem: { rep.gen; return rep.itemAt(v.sel) }
            onSelItemChanged: if (selItem) {
                if (selItem.y < contentY) contentY = selItem.y
                else if (selItem.y + selItem.height > contentY + height) contentY = selItem.y + selItem.height - height
            }
            Rectangle {
                visible: !!flick.selItem && v.devs.length > 0
                width: col.width; height: v.px(48)
                y: flick.selItem ? flick.selItem.y : 0
                Behavior on y { NumberAnimation { duration: Theme.durGlide; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
                border.width: 1; border.color: Qt.alpha(Theme.lilac, 0.85)
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: Qt.alpha(Theme.peri, 0.22) }
                    GradientStop { position: 1; color: Qt.alpha(Theme.peri, 0.04) }
                }
            }
            Column {
                id: col
                width: flick.width
                Repeater {
                    id: rep
                    property int gen: 0   // delegates are rebuilt on every poll: re-find the chosen one
                    onItemAdded: gen++
                    model: v.devs
                    Column {
                        id: dev
                        required property var modelData
                        required property int index
                        readonly property var d: modelData
                        width: col.width
                        ListRow {
                            on: v.sel === dev.index
                            round: true
                            glyph: v.glyph(dev.d.icon)
                            title: dev.d.name
                            meta: [dev.d.connected ? "connected" : dev.d.paired ? "paired" : "new · ⏎ pairs it",
                                   dev.d.battery !== null && dev.d.battery !== undefined ? "battery " + dev.d.battery + "%" : "",
                                   dev.d.profiles && dev.d.profiles.active ? (dev.d.profiles.active.startsWith("headset") ? "headset mode" : "hi-fi mode") : "",
                                   dev.d.trusted ? "trusted" : ""].filter(x => x).join(" · ")
                            tag: dev.d.connected ? "CONNECTED" : dev.d.paired ? "PAIRED" : "NEW"
                            lit: dev.d.connected
                            busy: v.busy === dev.d.mac
                            onClicked: { v.sel = dev.index; v.primary(dev.d) }
                            onAltClicked: { v.sel = dev.index; v.expanded = v.expanded === dev.d.mac ? "" : dev.d.mac }
                        }
                        Flow {
                            visible: v.expanded === dev.d.mac
                            width: parent.width
                            leftPadding: v.px(52); topPadding: v.px(4); bottomPadding: v.px(10); spacing: v.px(6)
                            Btn {
                                visible: !!dev.d.profiles
                                text: dev.d.profiles && dev.d.profiles.active && dev.d.profiles.active.startsWith("headset") ? "hi-fi mode" : "headset mode (mic)"
                                onClicked: { const p = dev.d.profiles; v.run(dev.d.mac, ["profile", dev.d.mac, p.active.startsWith("headset") ? p.a2dp : p.hsp]) }
                            }
                            Btn { visible: !!dev.d.profiles; text: "use as output"; onClicked: v.run(dev.d.mac, ["sink", dev.d.mac]) }
                            Btn { visible: dev.d.paired; text: dev.d.trusted ? "untrust" : "trust"; onClicked: v.run(dev.d.mac, [dev.d.trusted ? "untrust" : "trust", dev.d.mac]) }
                            Btn { visible: dev.d.paired; text: "forget"; onClicked: { v.expanded = ""; v.run(dev.d.mac, ["forget", dev.d.mac]) } }
                        }
                    }
                }
            }
        }
        // empty (2026-12-16, the design review): the state, a line on it, and the action
        Column {
            visible: !v.powered || v.devs.length === 0
            anchors { top: hd.bottom; topMargin: v.px(30) }
            spacing: v.px(12)
            Serif { italic: true; size: 30; color: Theme.soft2; text: !v.powered ? "bluetooth is off." : v.st.scanning ? "searching…" : "no devices yet." }
            Label {
                caps: false
                text: !v.powered ? "the radio is switched off." : v.st.scanning ? "put the device in pairing mode." : "pair one: scan, then pick it."
            }
            Btn {
                visible: !v.st.scanning
                text: !v.powered ? (v.busy === "power" ? "…" : "turn on") : "scan  S"
                onClicked: !v.powered ? v.run("power", ["power", "on"]) : v.run("scan", ["scan"])
            }
        }
    }

    // ================= right =================
    Column {
        x: parent.width - v.px(26) - width; y: v.px(24)
        width: v.px(360)
        spacing: v.px(10)
        Label { text: "B.BT" }
        Row {
            spacing: v.px(12)
            Display { id: pw; size: 56; trackingEm: -0.05; lineHeight: 1; text: v.powered ? "on" : "off" }
            Serif {
                anchors.baseline: pw.baseline
                italic: true; size: 22
                text: !v.powered ? "radio off." : v.connected.length ? v.connected.length + " connected" : "nothing connected."
            }
        }
        Repeater {
            model: v.connected
            Text {
                required property var modelData
                width: parent.width; elide: Text.ElideRight
                text: modelData.name.toLowerCase() + (modelData.battery !== null && modelData.battery !== undefined ? " · " + modelData.battery + "%" : "")
                font.family: Theme.mono; font.pixelSize: v.px(11); color: Theme.soft
            }
        }
        Flow {
            width: parent.width; spacing: v.px(6)
            Btn { text: v.busy === "power" ? "…" : v.powered ? "turn off" : "turn on"; active: v.powered; onClicked: v.run("power", ["power", v.powered ? "off" : "on"]) }
            Btn { text: v.st.scanning ? "scanning…" : "scan"; enabled: v.powered; active: !!v.st.scanning; onClicked: v.run("scan", ["scan"]) }
            Btn { visible: v.connected.length > 0; text: "disconnect all"; onClicked: v.run("all", ["disconnect-all"]) }
            Btn { visible: v.hasManager; text: "manager…"; onClicked: { v.hub.run("bash " + v.hub.q(v.backend) + " manager"); v.hub.hide() } }
        }
        Serif { visible: v.error !== ""; width: parent.width; wrapMode: Text.Wrap; italic: true; size: 16; color: Theme.soft; text: v.error }
    }

    Text {
        x: v.px(26); anchors.bottom: parent.bottom; anchors.bottomMargin: v.px(22)
        text: "↑↓ choose · ⏎ connect / disconnect / pair · → options · S scan · O power"
        font.family: Theme.mono; font.pixelSize: v.px(10.5); color: Theme.muted
    }
}
