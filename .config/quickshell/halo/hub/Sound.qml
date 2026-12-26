// Sound (2026-11-24): hub tab 06 (not mocked: the hub's language). Ported from the old audio-menu/View.qml;
// logic in halo/backends/audio-backend.sh (pactl), refreshed live by `pactl subscribe` while shown:
//   output and input volume + mute, choose the default output (moves what is playing) and input, and per
//   app: volume, mute, which output. The equaliser stays in the music screen (phase 7).
// Keys: ↑/↓ choose an output / input, ⏎ make it the default, M mute the output, N mute the mic,
// [ / ] output volume −/+5. Tab walks to the sliders and the app controls.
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
    readonly property string backend: Sys.backends + "/audio-backend.sh"

    property var st: ({})
    readonly property var sinks: st.sinks || []
    readonly property var sources: st.sources || []
    readonly property var apps: st.apps || []
    readonly property var out: sinks.find(s => s.name === st.sink) || null
    readonly property var mic: sources.find(s => s.name === st.source) || null
    readonly property var rows: sinks.map(s => ({ dir: "out", d: s })).concat(sources.map(s => ({ dir: "in", d: s })))
    property int sel: 0

    function refresh() { if (!stateProc.running) stateProc.running = true; else again.restart() }
    function act(args) { Quickshell.execDetached(["bash", backend].concat(args.map(String))); again.restart() }
    // sliders: only the last value of a drag reaches pactl (80 ms)
    property var pend: null
    function actSoon(args) { pend = args; actT.restart() }
    Timer { id: actT; interval: 80; onTriggered: if (v.pend) v.act(v.pend) }
    function makeDefault(r) { if (r) act([r.dir === "out" ? "sink" : "source", r.d.name]) }
    function glyph(k) { return ({ speaker: "S", headphones: "H", bluetooth: "B", hdmi: "D", mic: "M", usb: "U" })[k] || "·" }

    Proc { part: "hub";
        id: stateProc
        command: ["bash", v.backend, "state"]
        stdout: StdioCollector { onStreamFinished: { try { v.st = JSON.parse(text) } catch (e) { stateProc.bad(e, text) } } }
    }
    Timer { id: again; interval: 250; onTriggered: v.refresh() }
    Process {   // live: any sink / source / stream change → refresh (debounced)
        running: v.visible && !!v.hub && v.hub.open
        command: ["pactl", "subscribe"]
        stdout: SplitParser { onRead: (l) => { if (!/client|module/.test(l)) again.restart() } }
    }

    function opened() { refresh() }
    function key(e) {
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return false
        if (e.key === Qt.Key_Down || e.key === Qt.Key_J) sel = Math.min(rows.length - 1, sel + 1)
        else if (e.key === Qt.Key_Up || e.key === Qt.Key_K) sel = Math.max(0, sel - 1)
        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && v.activeFocus) makeDefault(rows[sel])
        else if (e.key === Qt.Key_M) act(["mute", "out"])
        else if (e.key === Qt.Key_N) act(["mute", "in"])
        else if (e.key === Qt.Key_BracketLeft && out) act(["vol", "out", Math.max(0, out.vol - 5)])
        else if (e.key === Qt.Key_BracketRight && out) act(["vol", "out", Math.min(150, out.vol + 5)])
        else return false
        return true
    }

    component Head: Item {
        id: hd
        property string label
        property string value
        width: parent ? parent.width : 0; height: Theme.s(16)
        Label { text: hd.label; caps: false; anchors.verticalCenter: parent.verticalCenter }
        Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: hd.value; font.family: Theme.mono; font.pixelSize: Theme.t(12); color: Theme.glow }
    }

    // ================= left: outputs + inputs =================
    Column {
        id: left
        x: v.px(26); y: v.px(24)
        width: parent.width - x - v.px(26) - v.px(360) - v.px(30)
        spacing: v.px(4)

        Head { label: "OUTPUT · " + (v.out ? v.out.label.toLowerCase() : "none") + (v.out && v.out.mute ? " · muted" : ""); value: v.out ? v.out.vol : "" }
        Row {
            width: parent.width; spacing: v.px(10)
            Range { width: parent.width - muteO.width - v.px(10); to: 150; step: 5; value: v.out ? v.out.vol : 0; onMoved: (n) => v.actSoon(["vol", "out", n]) }
            Btn { id: muteO; anchors.verticalCenter: parent.verticalCenter; text: v.out && v.out.mute ? "muted" : "mute"; active: !!v.out && v.out.mute; onClicked: v.act(["mute", "out"]) }
        }
        Head { label: "INPUT · " + (v.mic ? v.mic.label.toLowerCase() : "none") + (v.mic && v.mic.mute ? " · muted" : ""); value: v.mic ? v.mic.vol : "" }
        Row {
            width: parent.width; spacing: v.px(10)
            Range { width: parent.width - muteI.width - v.px(10); to: 150; step: 5; value: v.mic ? v.mic.vol : 0; onMoved: (n) => v.actSoon(["vol", "in", n]) }
            Btn { id: muteI; anchors.verticalCenter: parent.verticalCenter; text: v.mic && v.mic.mute ? "muted" : "mute"; active: !!v.mic && v.mic.mute; onClicked: v.act(["mute", "in"]) }
        }
        Item { width: 1; height: v.px(12) }
        Label { text: "DEVICES · ⏎ MAKES IT THE DEFAULT" }
        Item { width: 1; height: v.px(6) }
        Item {
            width: parent.width; height: col.height
            Rectangle {   // gliding highlight
                readonly property var it: { rep.gen; return rep.itemAt(v.sel) }
                visible: !!it
                width: parent.width; height: v.px(48)
                y: it ? it.y : 0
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
                width: parent.width
                Repeater {
                    id: rep
                    property int gen: 0   // delegates are rebuilt on every poll: re-find the chosen one
                    onItemAdded: gen++
                    model: v.rows
                    ListRow {
                        required property var modelData
                        required property int index
                        readonly property bool isDef: modelData.d.name === (modelData.dir === "out" ? v.st.sink : v.st.source)
                        on: v.sel === index
                        round: modelData.dir === "out"
                        glyph: v.glyph(modelData.d.kind)
                        title: modelData.d.label
                        meta: (modelData.dir === "out" ? "output" : "input") + " · " + modelData.d.vol + "%" + (modelData.d.mute ? " · muted" : "")
                        tag: isDef ? "DEFAULT" : modelData.dir === "out" ? "OUT" : "IN"
                        lit: isDef
                        onClicked: { v.sel = index; v.makeDefault(modelData) }
                    }
                }
            }
        }
    }

    // ================= right: apps =================
    Column {
        id: appsCol
        x: parent.width - v.px(26) - width; y: v.px(24)
        width: v.px(360)
        spacing: v.px(6)
        Label { text: "APPS · " + v.apps.length }
        Serif { visible: v.apps.length === 0; topPadding: v.px(10); italic: true; size: 26; color: Theme.soft2; text: "nothing is making sound." }
        Label { visible: v.apps.length === 0; caps: false; width: parent.width; wrapMode: Text.WordWrap; text: "apps show here while they play, each with its own volume." }   // 2026-12-16
        Repeater {
            model: v.apps
            Column {
                id: app
                required property var modelData
                readonly property var sinkObj: v.sinks.find(s => s.index === modelData.sink) || null
                width: appsCol.width
                topPadding: v.px(8)
                Item {
                    width: parent.width; height: v.px(30)
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - btns.width - v.px(10); elide: Text.ElideRight
                        text: app.modelData.app
                        font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: v.px(16); color: Theme.glow
                    }
                    Row {
                        id: btns
                        anchors.right: parent.right
                        spacing: v.px(6)
                        Btn {   // cycle the output
                            visible: v.sinks.length > 1
                            text: "→ " + (app.sinkObj ? app.sinkObj.label.toLowerCase().slice(0, 14) : "?")
                            onClicked: {
                                const i = v.sinks.findIndex(s => s.index === app.modelData.sink)
                                v.act(["app-move", app.modelData.ids, v.sinks[(i + 1) % v.sinks.length].name])
                            }
                        }
                        Btn { text: app.modelData.mute ? "muted" : "mute"; active: app.modelData.mute; onClicked: v.act(["app-mute", app.modelData.ids, app.modelData.mute ? 0 : 1]) }
                    }
                }
                Range { width: parent.width; to: 150; step: 5; value: app.modelData.vol; onMoved: (n) => v.actSoon(["app-vol", app.modelData.ids, n]) }
            }
        }
    }

    Text {
        x: v.px(26); anchors.bottom: parent.bottom; anchors.bottomMargin: v.px(22)
        text: "↑↓ choose · ⏎ default · M mute output · N mute mic · [ ] volume · tab the sliders"
        font.family: Theme.mono; font.pixelSize: v.px(10.5); color: Theme.muted
    }
}
