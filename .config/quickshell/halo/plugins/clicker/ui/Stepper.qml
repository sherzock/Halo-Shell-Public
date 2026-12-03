// Stepper (2026-12-02): [−] value [+]. ←/→ or ↓/↑ step (Shift ×10), mouse wheel steps, typing digits edits.
import QtQuick

FocusScope {
    id: st
    property real value: 0
    property real step: 1
    property real from: 0
    property real to: 100
    property int decimals: 0
    property string suffix: ""
    property real fieldWidth: 54
    signal moved(real v)
    activeFocusOnTab: true
    implicitHeight: Theme.s(26)
    implicitWidth: minus.width + field.width + plus.width - 2
    function set(v) {
        v = Math.max(from, Math.min(to, Math.round(v / step) * step))
        v = Number(v.toFixed(decimals))
        if (v !== value) st.moved(v)
    }
    Keys.onPressed: (e) => {
        const k = (e.modifiers & Qt.ShiftModifier) ? 10 : 1
        if (e.key === Qt.Key_Right || e.key === Qt.Key_Up) { set(value + step * k); e.accepted = true }
        else if (e.key === Qt.Key_Left || e.key === Qt.Key_Down) { set(value - step * k); e.accepted = true }
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { input.forceActiveFocus(); input.selectAll(); e.accepted = true }
    }
    Row {
        spacing: -1
        Btn { id: minus; text: "−"; width: Theme.s(26); activeFocusOnTab: false; onClicked: st.set(st.value - st.step) }
        Rectangle {
            id: field
            width: Theme.s(st.fieldWidth); height: Theme.s(26)
            color: "transparent"; border.width: 1; border.color: Theme.btnBorder
            TextInput {
                id: input
                anchors.fill: parent
                horizontalAlignment: TextInput.AlignHCenter; verticalAlignment: TextInput.AlignVCenter
                text: st.value.toFixed(st.decimals) + st.suffix
                font.family: Theme.mono; font.pixelSize: Theme.s(11.5)
                color: Theme.glow; selectionColor: Theme.peri; selectByMouse: true
                onActiveFocusChanged: if (activeFocus) text = st.value.toFixed(st.decimals); else text = Qt.binding(() => st.value.toFixed(st.decimals) + st.suffix)
                onAccepted: { const v = parseFloat(text); if (!isNaN(v)) st.set(v); st.forceActiveFocus() }
                Keys.onEscapePressed: (e) => { st.forceActiveFocus(); e.accepted = true }
            }
            WheelHandler { onWheel: (ev) => st.set(st.value + (ev.angleDelta.y > 0 ? st.step : -st.step)) }
        }
        Btn { id: plus; text: "+"; width: Theme.s(26); activeFocusOnTab: false; onClicked: st.set(st.value + st.step) }
    }
    Rectangle {
        anchors.fill: parent; anchors.margins: -Theme.s(3)
        color: "transparent"; border.width: 1; border.color: Theme.lilac
        visible: st.activeFocus
    }
}
