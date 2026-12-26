// SettingRow (2026-12-03, was component RowItem in Settings.qml): one row of a Settings section — the label and,
// by r.w, a slider, switch, segmented choice, text field, key, info line or button; a bar module / hub tab gets
// ↑ ↓ to move it. What a row means (value, change, press) stays in Settings.qml (`s`); this only draws and clicks.
pragma ComponentBehavior: Bound
import QtQuick
import "../common"

Item {
    id: ri
    required property var s      // the Settings part
    property real u: 1             // mockup px → screen px
    property var r
    readonly property var m: ri.s.meta(r)
    readonly property var v: ri.s.value(r)
    readonly property bool chosen: ri.s.inRows && ri.s.rid(ri.s.flat[ri.s.row]) === ri.s.rid(r)
    height: 41 * u
    onChosenChanged: if (chosen) ri.s.showRow(ri)
    Rectangle { anchors.fill: parent; anchors.leftMargin: -8 * ri.u; anchors.rightMargin: -8 * ri.u; color: ri.chosen ? Qt.alpha(Theme.peri, 0.16) : "transparent"; border.width: 1; border.color: ri.chosen ? Qt.alpha(Theme.lilac, 0.6) : "transparent"
        // the chosen row fades over to the next (2026-12-16, the motion review: it jumped while the nav glided)
        Behavior on color { ColorAnimation { duration: 160 } }
        Behavior on border.color { ColorAnimation { duration: 160 } } }
    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hairline }
    // the label gets what the control leaves (2026-12-16, the design review: a fixed 45 % ran under wide segments,
    // and cut short labels next to small ones — "Text and border contrast: stan…", "Offer to trash… neve")
    readonly property real ctlW: {
        const w = ri.r.w, u = ri.u
        if (w === "slider" || w === "live") return 245 * u
        if (w === "seg" || w === "liveseg") return segRow.width
        if (w === "text") return width * 0.5
        if (w === "key") return keyBox.width + (keyDef.visible ? keyDef.width + 10 * u : 0)
        if (w === "button") return btnBox.width
        if (w === "info") return infoT.width
        let t = tgl.visible ? tgl.width : 0
        if (noteT.visible) t += noteT.width + 14 * u
        if (ordRow.visible) t += ordRow.width + 12 * u
        if (rmT.visible) t += rmT.width + 14 * u
        return t
    }
    Text { anchors.verticalCenter: parent.verticalCenter; width: Math.max(60 * ri.u, parent.width - ri.ctlW - 16 * ri.u); elide: Text.ElideRight; text: ri.m.label; font.family: Theme.display; font.pixelSize: 15 * ri.u; font.letterSpacing: -15 * ri.u * 0.02; color: Theme.glow }
    MouseArea { anchors.fill: parent; onClicked: { ri.s.inRows = true; ri.s.row = ri.s.flat.findIndex(x => ri.s.rid(x) === ri.s.rid(ri.r)); ri.s.focusKeys() } }

    // slider
    Item {
        visible: ri.r.w === "slider" || ri.r.w === "live"
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: 245 * ri.u; height: 20 * ri.u
        readonly property real f: Math.max(0, Math.min(1, ((Number(ri.v) || 0) - ri.m.min) / Math.max(1e-6, ri.m.max - ri.m.min)))
        Rectangle {
            id: track
            width: 170 * ri.u; height: Math.max(1, 2 * ri.u); anchors.verticalCenter: parent.verticalCenter
            gradient: Gradient { orientation: Gradient.Horizontal; GradientStop { position: 0; color: Qt.alpha(Theme.peri, 0.4) } GradientStop { position: 1; color: Theme.glow } }
        }
        Orb { x: track.width * parent.f - width / 2; anchors.verticalCenter: parent.verticalCenter; size: 14 * ri.u; glowReach: 0.5; glowStrength: 0.5 }
        Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: ri.r.fmt ? ri.r.fmt(ri.v) : String(ri.v); font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: Theme.glow }
        MouseArea {
            width: track.width; height: parent.height
            function at(x) {
                const raw = ri.m.min + Math.max(0, Math.min(1, x / track.width)) * (ri.m.max - ri.m.min)
                const nv = Number((Math.round(raw / ri.m.step) * ri.m.step).toFixed(3))
                if (ri.r.w === "live") { ri.s.setBrightness(nv) } else if (nv !== ri.v) ri.s.set(ri.r.k, nv)
            }
            onPressed: (mm) => at(mm.x)
            onPositionChanged: (mm) => { if (pressed) at(mm.x) }
        }
    }
    // toggle
    Text {   // a short note left of the switch (plugin rows: the description)
        id: noteT
        visible: !!ri.r.note
        anchors.right: tgl.left; anchors.rightMargin: 14 * ri.u; anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.42; horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
        text: ri.r.note || ""; font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: Theme.muted
    }
    Rectangle {
        id: tgl
        visible: ri.r.w === "toggle" || ri.r.w === "livetoggle" || ri.r.w === "cal" || ri.r.w === "module"
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: 46 * ri.u; height: 24 * ri.u; radius: height / 2
        color: ri.v ? Theme.glow : "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
        Rectangle {
            x: ri.v ? parent.width - width - 4 * ri.u : 4 * ri.u; anchors.verticalCenter: parent.verticalCenter
            width: 16 * ri.u; height: width; radius: width / 2
            color: ri.v ? Theme.peri2 : Theme.muted
            Behavior on x { NumberAnimation { duration: 200; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
        }
        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ri.s.press(ri.r) }
    }
    // a bar module: move it within its zone
    Row {
        id: ordRow
        visible: (ri.r.w === "module" && !!ri.r.zone) || ri.r.w === "order"
        anchors.right: ri.r.w === "order" ? parent.right : tgl.left; anchors.rightMargin: ri.r.w === "order" ? 0 : 12 * ri.u
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4 * ri.u
        Repeater {
            model: [-1, 1]
            Text {
                id: mvb
                required property int modelData
                text: modelData < 0 ? "↑" : "↓"
                font.family: Theme.mono; font.pixelSize: 12 * ri.u; color: mvm.containsMouse ? Theme.glow : Theme.muted
                MouseArea { id: mvm; anchors.fill: parent; anchors.margins: -5 * ri.u; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                    onClicked: ri.s.moveRow(ri.r, mvb.modelData) }
            }
        }
    }
    // a calendar from a link: remove (asks first)
    Text {
        id: rmT
        visible: ri.r.w === "cal" && ri.r.cid !== "local"
        anchors.right: tgl.left; anchors.rightMargin: 14 * ri.u; anchors.verticalCenter: parent.verticalCenter
        text: "remove"; font.family: Theme.mono; font.pixelSize: 10 * ri.u; color: rmm.containsMouse ? Theme.glow : Theme.muted
        MouseArea { id: rmm; anchors.fill: parent; anchors.margins: -6 * ri.u; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: ri.s.ask("Remove the calendar " + ri.r.label + "?", () => ri.s.calRun(["remove-url", ri.r.cid], "removed")) }
    }
    // segmented
    Row {
        id: segRow
        visible: ri.r.w === "seg" || ri.r.w === "liveseg"
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        spacing: 4 * ri.u
        Repeater {
            model: ri.m.values || []
            Rectangle {
                id: sgb
                required property var modelData
                readonly property bool on: String(modelData) === String(ri.v)
                width: sgt.width + 20 * ri.u; height: 26 * ri.u
                color: on ? Theme.glow : "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.45)
                Text { id: sgt; anchors.centerIn: parent; text: ri.r.labels && ri.r.labels[String(sgb.modelData)] !== undefined ? ri.r.labels[String(sgb.modelData)] : String(sgb.modelData); font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: sgb.on ? Theme.ink : Theme.glow }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: ri.s.pickSeg(ri.r, sgb.modelData) }
            }
        }
    }
    // text
    Item {
        visible: ri.r.w === "text"
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: parent.width * 0.5; height: 26 * ri.u
        readonly property bool edit: ri.chosen && ri.s.editing
        Text { visible: !parent.edit; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: parent.width; horizontalAlignment: Text.AlignRight; elide: Text.ElideLeft; text: ri.v ? String(ri.v) : ri.r.hint ? ri.r.hint + " · ⏎" : "—"; font.family: Theme.mono; font.pixelSize: 11 * ri.u; color: ri.v ? Theme.glow : Theme.muted }
        Rectangle {
            visible: parent.edit
            anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.lilac
            TextInput {
                id: ti
                anchors.fill: parent; anchors.margins: 6 * ri.u
                verticalAlignment: TextInput.AlignVCenter; clip: true
                font.family: Theme.mono; font.pixelSize: 11 * ri.u; color: Theme.glow; selectionColor: Theme.peri
                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                        if (ri.r.submit) ri.r.submit(text.trim()); else ri.s.set(ri.r.k, text.trim())
                        ri.s.editing = false; ri.s.focusKeys()
                    }
                    else if (e.key === Qt.Key_Escape) { ri.s.editing = false; ri.s.focusKeys() }
                    else return
                    e.accepted = true
                }
            }
        }
        onEditChanged: if (edit) { ti.text = String(ri.v || ""); ti.selectAll(); ti.forceActiveFocus() }
    }
    // key (Keys): the current keys; ⏎ / click waits for new ones. Changed ones are lilac with the default after
    Rectangle {
        id: keyBox
        visible: ri.r.w === "key"
        readonly property bool waiting: ri.s.keyCap.capture !== "" && ri.s.keyCap.capture === ri.r.desc
        readonly property bool changed: ri.r.w === "key" && ri.r.keys !== ri.r.def
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: Math.max(kt.width + 22 * ri.u, 120 * ri.u); height: 28 * ri.u
        color: waiting ? Qt.alpha(Theme.peri, 0.22) : kbm.containsMouse ? Theme.hover : "transparent"
        border.width: 1; border.color: waiting ? Theme.lilac : Qt.alpha(Theme.glow, changed ? 0.7 : 0.35)
        Text {
            id: kt
            anchors.centerIn: parent
            text: parent.waiting ? "press keys…" : ri.r.keys === "none" ? "off" : String(ri.v || "").replace(/ \+ /g, " ")
            font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: parent.changed && !parent.waiting ? Theme.lilac : Theme.glow
        }
        Text {
            id: keyDef
            visible: parent.changed && !parent.waiting
            anchors.right: parent.left; anchors.rightMargin: 10 * ri.u; anchors.verticalCenter: parent.verticalCenter
            text: "was " + String(ri.r.def || "").replace(/ \+ /g, " ")
            font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: Theme.muted
        }
        MouseArea { id: kbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
            onClicked: { ri.s.inRows = true; ri.s.row = ri.s.flat.findIndex(x => ri.s.rid(x) === ri.s.rid(ri.r)); ri.s.focusKeys(); ri.s.keyCap.startCapture(ri.r) } }
    }
    // info
    Text {
        id: infoT
        visible: ri.r.w === "info"
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        // a long value (Services: every failed unit) keeps to 60 % of the row and elides, the label keeps its room
        width: Math.min(implicitWidth, parent.width * 0.6); horizontalAlignment: Text.AlignRight; elide: Text.ElideRight
        text: ri.r.value ? ri.r.value() : ""
        font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: Theme.soft
    }
    // button
    Rectangle {
        id: btnBox
        visible: ri.r.w === "button"
        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
        width: bbt.width + 22 * ri.u; height: 28 * ri.u
        color: bbm.containsMouse ? Theme.hover : "transparent"; border.width: 1; border.color: ri.r.danger ? Theme.alarmSoft : Qt.alpha(Theme.glow, 0.5)
        Text { id: bbt; anchors.centerIn: parent; text: ri.r.btnFn ? ri.r.btnFn() : (ri.r.btn || ""); font.family: Theme.mono; font.pixelSize: 10.5 * ri.u; color: ri.r.danger ? Theme.alarmSoft : Theme.glow }
        MouseArea { id: bbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: ri.s.press(ri.r) }
    }
}
