pragma ComponentBehavior: Bound
// Field (2026-11-24): text input — 1 px box, placeholder muted, lilac border on focus (no outline glow).
// `serif` for prose (notification reply, notes), mono for commands. Enter → accepted(text), Esc → cancelled.
import QtQuick

Rectangle {
    id: f
    property alias text: ti.text
    property string placeholder: ""
    property bool serif: false
    property real size: serif ? 18 : 12
    property alias input: ti
    signal accepted(string text)
    signal cancelled()
    implicitHeight: Theme.s(serif ? 38 : 32)
    implicitWidth: Theme.s(240)
    color: "transparent"
    border.width: 1
    border.color: input.activeFocus ? Theme.lilac : Theme.btnBorder
    activeFocusOnTab: false
    onActiveFocusChanged: if (activeFocus) ti.forceActiveFocus()
    TextInput {
        id: ti
        anchors { fill: parent; leftMargin: Theme.s(10); rightMargin: Theme.s(10) }
        verticalAlignment: TextInput.AlignVCenter
        activeFocusOnTab: true
        clip: true
        color: Theme.glow
        selectionColor: Theme.peri
        selectedTextColor: Theme.white
        font.family: f.serif ? Theme.serif : Theme.mono
        font.pixelSize: Theme.s(f.size)
        cursorDelegate: Rectangle { width: Theme.stroke(1.5); color: Theme.lilac; visible: f.input.cursorVisible }
        Keys.onReturnPressed: f.accepted(text)
        Keys.onEnterPressed: f.accepted(text)
        Keys.onEscapePressed: f.cancelled()
        Text {
            anchors.fill: parent
            verticalAlignment: Text.AlignVCenter
            visible: ti.text === "" && f.placeholder !== ""
            text: f.placeholder
            font: ti.font
            color: Theme.light ? Theme.muted : "#8e8ba8"
        }
    }
}
