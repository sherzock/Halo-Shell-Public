// Wi-Fi (2026-11-24): hub tab 04 (not mocked: drawn in the hub's language — launcher rows, ghost buttons,
// one huge word). Ported from the old wifi-menu/View.qml; logic in halo/backends/wifi-backend.sh (nmcli)
// and vpn-backend.sh (proton-vpn-cli):
//   radio on/off, visible networks (in use and saved first), a password asked inline (and again if it was
//   wrong), details of the current one (IP, gateway, DNS, channel, rate), disconnect / copy password /
//   forget / edit, hidden network, the NM editor; Proton VPN: fastest, a country or server, recents.
// Keys: ↑/↓ choose, ⏎ connect (or ask the password), → details / a saved network's options, Esc folds what is
// open, R rescan, H hidden network, D disconnect, F forget the chosen saved network (F opens its options, F again
// forgets). Rescans when the tab opens; polls every 5 s while shown.
// Saved networks (2026-11-30): forget used to exist only for the connected one, so a saved network out of range
// or not in use could never be forgotten here. Now → / right-click / F on any saved row opens its options:
// connect, forget, new password, edit. A failed forget says why.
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
    readonly property string backend: Sys.backends + "/wifi-backend.sh"
    readonly property string vpnBackend: Sys.backends + "/vpn-backend.sh"

    property var st: ({})
    readonly property bool radio: !!st.radio
    readonly property var nets: st.networks || []
    readonly property var current: nets.find(n => n.inuse) || null
    property int sel: 0
    property string expanded: ""        // ssid, or "\nhidden"
    property string mode: ""            // password | hidden | saved (a saved network's options)
    property string error: ""
    property string busy: ""
    property bool scanning: false
    property var details: null

    function refresh() { if (!stateProc.running && !scanning) stateProc.running = true }
    function rescan() { if (!scanProc.running) { scanning = true; scanProc.running = true } }
    function run(key, args) {
        if (actProc.running) return
        busy = key; error = ""
        actProc.command = ["bash", backend].concat(args)
        actProc.running = true
    }
    function collapse() { expanded = ""; mode = ""; error = "" }
    function expand(ssid, m) {
        expanded = ssid; mode = m; error = ""
        if (m === "hidden") Qt.callLater(() => hidSsid.input.forceActiveFocus())
    }
    // a text field has the keys (then only Esc is ours)
    function forget(n) { if (n && n.saved) run("forget", ["forget", n.ssid]) }
    // → / right-click: a saved network shows its options, any other asks the password
    function options(n) { if (n) expand(n.ssid, n.saved ? "saved" : "password") }
    function typing() { const f = v.Window.activeFocusItem; return !!f && f["cursorPosition"] !== undefined }
    function pick(n) {
        if (!n) return
        if (n.inuse) { detProc.running = true; return }
        if (n.enterprise && !n.saved) { hub.run("bash " + hub.q(backend) + " editor new-enterprise"); hub.hide() }
        else if (n.saved || n.open) { collapse(); run("connect:" + n.ssid, ["connect", n.ssid]) }
        else expand(n.ssid, "password")
    }

    Proc { part: "hub";
        id: stateProc
        command: ["bash", v.backend, "state"]
        stdout: StdioCollector { onStreamFinished: { try { v.st = JSON.parse(text) } catch (e) { stateProc.bad(e, text) } } }
    }
    Proc { part: "hub"; id: scanProc; command: ["bash", v.backend, "rescan"]; onExited: { v.scanning = false; v.refresh() } }
    Proc { part: "hub";
        id: detProc
        command: ["bash", v.backend, "details"]
        stdout: StdioCollector { onStreamFinished: { try { v.details = JSON.parse(text) } catch (e) { v.details = null } } }
    }
    Proc { part: "hub";
        id: actProc
        stderr: StdioCollector { id: actErr }
        onExited: (code) => {
            const key = v.busy
            v.busy = ""
            if (code !== 0 && key.startsWith("connect:")) {      // wrong or changed password: ask here
                v.expand(key.slice(8), "password")
                v.error = (actErr.text.trim() || "couldn't connect") + ". the password again?"
            } else if (code === 0 && (key.startsWith("connect:") || key === "hidden" || key === "forget")) v.collapse()
            else if (code !== 0 && !key.startsWith("connect:")) v.error = actErr.text.trim().split("\n").pop() || key + " failed"
            v.refresh(); detProc.running = true; v.hub.refreshCtl()
        }
    }
    Timer { interval: 5000; repeat: true; running: v.visible && !!v.hub && v.hub.open; onTriggered: v.refresh() }

    // ---------- Proton VPN ----------
    property var pv: ({})
    property string pvBusy: ""
    property string pvError: ""
    function pvRun(key, args) {
        if (pvProc.running) return
        pvBusy = key; pvError = ""
        pvProc.command = ["bash", vpnBackend].concat(args)
        pvProc.running = true
    }
    Proc { part: "hub";
        id: pvState
        command: ["bash", v.vpnBackend, "state"]
        stdout: StdioCollector { onStreamFinished: { try { v.pv = JSON.parse(text) } catch (e) { pvState.bad(e, text) } } }
    }
    Process {
        id: pvProc
        stderr: StdioCollector { id: pvErr }
        onExited: (code) => {
            if (code !== 0) v.pvError = pvErr.text.trim().split("\n").pop() || "something went wrong"
            v.pvBusy = ""; pvState.running = true; v.hub.refreshCtl()
        }
    }

    function opened() { refresh(); rescan(); detProc.running = true; pvState.running = true }
    function key(e) {
        if (typing()) {
            if (e.key === Qt.Key_Escape) { collapse(); pvField.text = ""; v.forceActiveFocus(); return true }
            return false
        }
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return false
        if (e.key === Qt.Key_Down || e.key === Qt.Key_J) sel = Math.min(nets.length - 1, sel + 1)
        else if (e.key === Qt.Key_Up || e.key === Qt.Key_K) sel = Math.max(0, sel - 1)
        else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && v.activeFocus) pick(nets[sel])
        else if (e.key === Qt.Key_Right && nets[sel]) { if (nets[sel].inuse) detProc.running = true; else options(nets[sel]) }
        else if (e.key === Qt.Key_F && nets[sel] && nets[sel].saved) {
            if (expanded === nets[sel].ssid && mode === "saved") forget(nets[sel]); else expand(nets[sel].ssid, "saved")
        }
        else if (e.key === Qt.Key_Escape && expanded) collapse()
        else if (e.key === Qt.Key_R) rescan()
        else if (e.key === Qt.Key_H) expand("\nhidden", "hidden")
        else if (e.key === Qt.Key_D && current) run("disconnect", ["disconnect"])
        else return false
        return true
    }

    // ================= left: networks =================
    Item {
        id: left
        x: v.px(26); y: v.px(24)
        width: parent.width - x - v.px(26) - v.px(360) - v.px(30)
        height: parent.height - y - v.px(52)

        Label { id: hd; text: "NETWORKS · " + (v.scanning ? "SCANNING…" : v.nets.length + " VISIBLE") }
        Row {
            anchors { right: parent.right; verticalCenter: hd.verticalCenter }
            spacing: v.px(6)
            Btn { text: v.busy === "radio" ? "…" : v.radio ? "radio on" : "radio off"; active: v.radio; onClicked: v.run("radio", ["radio", v.radio ? "off" : "on"]) }
            Btn { text: v.scanning ? "scanning…" : "rescan"; enabled: v.radio; onClicked: v.rescan() }
            Btn { text: "hidden…"; enabled: v.radio; active: v.expanded === "\nhidden"; onClicked: v.expanded === "\nhidden" ? v.collapse() : v.expand("\nhidden", "hidden") }
            Btn { text: "advanced…"; onClicked: { v.hub.run("bash " + v.hub.q(v.backend) + " editor"); v.hub.hide() } }
        }

        // hidden network: name + password
        Column {
            id: hidden
            visible: v.expanded === "\nhidden"
            anchors { top: hd.bottom; topMargin: v.px(22) }
            width: parent.width; spacing: v.px(6)
            Row {
                spacing: v.px(6)
                Field { id: hidSsid; width: v.px(220); placeholder: "network name"; onAccepted: hidPw.input.forceActiveFocus() }
                Field { id: hidPw; width: v.px(220); placeholder: "password + Enter"; input.echoMode: TextInput.Password
                        onAccepted: (t) => { if (hidSsid.text) v.run("hidden", ["hidden", hidSsid.text, t]) } }
            }
        }

        Flickable {
            id: flick
            anchors { top: hidden.visible ? hidden.bottom : hd.bottom; topMargin: v.px(18); left: parent.left; right: parent.right; bottom: parent.bottom }
            contentHeight: col.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            // keep the chosen row in view
            readonly property var selItem: { rep.gen; return rep.itemAt(v.sel) }
            onSelItemChanged: follow()
            function follow() {
                if (!selItem) return
                if (selItem.y < contentY) contentY = selItem.y
                else if (selItem.y + selItem.height > contentY + height) contentY = selItem.y + selItem.height - height
            }
            Rectangle {   // the gliding highlight
                visible: !!flick.selItem && v.nets.length > 0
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
                    model: v.nets
                    Column {
                        id: net
                        required property var modelData
                        required property int index
                        readonly property bool open: v.expanded === modelData.ssid
                        onOpenChanged: if (open && v.mode === "password") Qt.callLater(() => pwField.input.forceActiveFocus())
                        width: col.width
                        ListRow {
                            on: v.sel === net.index
                            round: true
                            signalLevel: net.modelData.signal   // the Wi-Fi fan (SignalMark, 2026-11-25)
                            title: net.modelData.ssid
                            meta: net.modelData.signal + "% · " + (net.modelData.open ? "open" : net.modelData.security || "secured")
                                  + (net.modelData.saved && !net.modelData.inuse ? " · saved" : "")
                                  + (net.modelData.inuse && v.details ? " · " + v.details.ip : "")
                            tag: net.modelData.inuse ? "CONNECTED" : net.modelData.saved ? "SAVED" : net.modelData.open ? "OPEN" : "LOCKED"
                            lit: net.modelData.inuse
                            busy: v.busy === "connect:" + net.modelData.ssid
                            onClicked: { v.sel = net.index; v.pick(net.modelData) }
                            onAltClicked: { v.sel = net.index; v.options(net.modelData) }
                        }
                        // a saved network's options (F again forgets)
                        Column {
                            visible: net.open && v.mode === "saved"
                            width: parent.width
                            leftPadding: v.px(52); topPadding: v.px(4); bottomPadding: v.px(10); spacing: v.px(6)
                            Serif { visible: v.error !== ""; italic: true; size: 16; color: Theme.soft; text: v.error; width: parent.width - v.px(52); wrapMode: Text.Wrap }
                            Flow {
                                width: parent.width - v.px(52); spacing: v.px(6)
                                Btn { visible: !net.modelData.inuse; text: "connect"; onClicked: v.pick(net.modelData) }
                                Btn { text: v.busy === "forget" ? "forgetting…" : "forget"; active: true; onClicked: v.forget(net.modelData) }
                                Btn { text: "new password"; onClicked: v.expand(net.modelData.ssid, "password") }
                                Btn { text: "edit…"; onClicked: { v.hub.run("bash " + v.hub.q(v.backend) + " editor " + v.hub.q(net.modelData.ssid)); v.hub.hide() } }
                            }
                        }
                        // password, inline
                        Column {
                            visible: net.open && v.mode === "password"
                            width: parent.width
                            leftPadding: v.px(52); topPadding: v.px(4); bottomPadding: v.px(10); spacing: v.px(6)
                            Serif { visible: v.error !== ""; italic: true; size: 16; color: Theme.soft; text: v.error; width: parent.width - v.px(52); wrapMode: Text.Wrap }
                            Field {
                                id: pwField
                                width: v.px(300)
                                placeholder: "password + Enter"
                                input.echoMode: TextInput.Password
                                onAccepted: (t) => { if (t) v.run("connect:" + net.modelData.ssid, ["connect", net.modelData.ssid, t]) }
                                onCancelled: v.collapse()
                            }
                        }
                    }
                }
            }
        }
        // empty (2026-12-16, the design review): what is going on, and the one thing to do about it — a sentence alone
        // in a corner left two thirds of the tab black
        Column {
            visible: !v.radio || (v.nets.length === 0 && !v.scanning)
            anchors { top: hd.bottom; topMargin: v.px(30) }
            spacing: v.px(12)
            Serif { italic: true; size: 30; color: Theme.soft2; text: !v.radio ? "the radio is off." : "no networks around." }
            Label { caps: false; text: !v.radio ? "Wi-Fi is switched off on this computer." : "nothing answered the last scan." }
            Btn {
                text: !v.radio ? (v.busy === "radio" ? "…" : "turn the radio on") : "scan again  R"
                onClicked: !v.radio ? v.run("radio", ["radio", "on"]) : v.rescan()
            }
        }
    }

    // ================= right: current + VPN =================
    Column {
        id: rightCol
        x: parent.width - v.px(26) - width; y: v.px(24)
        width: v.px(360)
        spacing: v.px(10)

        Label { text: "CONNECTED" }
        Display {
            width: parent.width; elide: Text.ElideRight
            size: 34; trackingEm: -0.04; lineHeight: 1
            text: v.current ? v.current.ssid : "nothing."
        }
        Text {
            visible: !!v.current && !!v.details
            width: parent.width; wrapMode: Text.Wrap
            text: v.details ? [v.details.ip, "gateway " + v.details.gateway, "dns " + v.details.dns,
                               "channel " + v.details.channel + " · " + v.details.rate + " · " + v.details.signal + "%"].join("\n") : ""
            font.family: Theme.mono; font.pixelSize: v.px(11); lineHeight: 1.5; color: Theme.muted
        }
        Flow {
            visible: !!v.current
            width: parent.width; spacing: v.px(6)
            Btn { text: "disconnect"; onClicked: v.run("disconnect", ["disconnect"]) }
            Btn { visible: !!v.current && v.current.saved; text: "copy password"; onClicked: v.run("copy", ["copy-password", v.current.ssid]) }
            Btn { visible: !!v.current && v.current.saved; text: "forget"; onClicked: v.forget(v.current) }
            Btn { text: "edit…"; onClicked: { v.hub.run("bash " + v.hub.q(v.backend) + " editor " + v.hub.q(v.current.ssid)); v.hub.hide() } }
        }

        Serif { visible: v.error !== "" && v.expanded === ""; italic: true; size: 16; color: Theme.soft; text: v.error; width: parent.width; wrapMode: Text.Wrap }

        Item { width: 1; height: v.px(14) }
        Rectangle { width: parent.width; height: 1; color: Theme.hairline }
        Item { width: 1; height: v.px(4) }
        Label { text: "C.VPN · PROTON" }
        Row {
            spacing: v.px(12)
            Display { id: vpnW; size: 34; trackingEm: -0.04; lineHeight: 1; text: v.pv.connected ? "on" : "off" }
            Serif {
                anchors.baseline: vpnW.baseline
                italic: true; size: 20
                text: v.pvBusy === "connect" ? "connecting…" : v.pvBusy === "disconnect" ? "disconnecting…"
                    : v.pv.connected ? Sys.demo ? "connected." : [v.pv.city, v.pv.server].filter(x => x).join(" · ").toLowerCase() : "not connected."
            }
        }
        Text {
            visible: !!v.pv.connected
            text: [v.pv.ip, v.pv.load !== undefined ? "load " + v.pv.load + "%" : ""].filter(x => x).join(" · ")
            font.family: Theme.mono; font.pixelSize: v.px(11); color: Theme.muted
        }
        Flow {
            width: parent.width; spacing: v.px(6)
            Btn { visible: !v.pv.connected; text: "fastest"; onClicked: v.pvRun("connect", ["connect"]) }
            Btn { visible: !!v.pv.connected; text: "disconnect"; onClicked: v.pvRun("disconnect", ["disconnect"]) }
            Btn { visible: !!v.pv.gui; text: "close the app"; onClicked: v.pvRun("close-gui", ["close-gui"]) }
            Repeater {
                model: (v.pv.recents || []).slice(0, 4)
                Btn {
                    required property var modelData
                    text: (modelData.code || modelData.name || String(modelData)).toLowerCase()
                    onClicked: v.pvRun("connect", ["connect", modelData.code || String(modelData)])
                }
            }
        }
        Field {
            id: pvField
            width: parent.width
            placeholder: "a country or server (ES, ES#229) + Enter"
            onAccepted: (t) => { if (t.trim()) { v.pvRun("connect", ["connect", t.trim()]); text = "" } }
        }
        Serif { visible: v.pvError !== ""; width: parent.width; wrapMode: Text.Wrap; italic: true; size: 16; color: Theme.soft; text: v.pvError.toLowerCase() }
        Repeater {   // other VPNs NetworkManager knows
            model: v.st.vpns || []
            Btn {
                required property var modelData
                text: modelData.name + (modelData.active ? " · on" : "")
                active: !!modelData.active
                onClicked: v.run("vpn:" + modelData.uuid, ["vpn", modelData.uuid, modelData.active ? "down" : "up"])
            }
        }
    }

    Text {
        x: v.px(26); anchors.bottom: parent.bottom; anchors.bottomMargin: v.px(22)
        text: "↑↓ choose · ⏎ connect · → options · F forget · R rescan · H hidden · D disconnect · esc fold"
        font.family: Theme.mono; font.pixelSize: v.px(10.5); color: Theme.muted
    }
}
