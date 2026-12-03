// Btn (2026-12-02): HALO ghost button. Tab reaches it, Enter/Space presses it, focus shows a lilac ring.
// `active` = inverted fill. Border is always set explicitly (Qt hole-punch bug, see HALO common/Pressable.qml).
import QtQuick

Rectangle {
    id: b
    property string text: ""
    property bool active: false
    property bool accent: false          // the START button
    property real fontSize: 10.5
    readonly property bool lit: ma.containsMouse || activeFocus
    signal clicked()
    activeFocusOnTab: enabled && visible
    implicitHeight: Theme.s(26)
    implicitWidth: label.implicitWidth + Theme.s(18)
    opacity: enabled ? 1 : 0.4
    color: active ? (accent ? Theme.peri : Theme.glow) : (ma.containsMouse ? Theme.hover : "transparent")
    border.width: 1
    border.color: active ? (accent ? Theme.peri : Theme.glow) : lit ? Theme.lilac : Theme.btnBorder
    Behavior on color { ColorAnimation { duration: 160 } }
    Keys.onPressed: (e) => {
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { b.clicked(); e.accepted = true }
    }
    Text {
        id: label
        anchors.centerIn: parent
        text: b.text
        font.family: Theme.mono; font.pixelSize: Theme.s(b.fontSize)
        font.letterSpacing: 0.04 * Theme.s(b.fontSize)
        color: b.active ? (b.accent ? "#ffffff" : Theme.night) : Theme.glow
    }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: { b.forceActiveFocus(); b.clicked() }
    }
    Rectangle {
        anchors.fill: parent; anchors.margins: -Theme.s(3)
        color: "transparent"; border.width: 1; border.color: Theme.lilac
        visible: b.activeFocus
    }
}
