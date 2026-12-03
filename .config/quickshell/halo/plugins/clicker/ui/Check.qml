// Check (2026-12-02): square HALO checkbox with a label. Space/Enter toggles.
import QtQuick

Item {
    id: c
    property bool checked: false
    property string text: ""
    signal toggled(bool v)
    activeFocusOnTab: true
    implicitHeight: Theme.s(22)
    implicitWidth: box.width + Theme.s(8) + lbl.implicitWidth
    Keys.onPressed: (e) => {
        if (e.key === Qt.Key_Space || e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { c.toggled(!c.checked); e.accepted = true }
    }
    Rectangle {
        id: box
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.s(14); height: width
        color: c.checked ? Theme.glow : "transparent"
        border.width: 1; border.color: c.activeFocus || ma.containsMouse ? Theme.lilac : Theme.btnBorder
        Text {
            anchors.centerIn: parent; visible: c.checked; text: "✓"
            font.pixelSize: Theme.s(11); font.bold: true; color: Theme.night
        }
    }
    Mono {
        id: lbl
        anchors.left: box.right; anchors.leftMargin: Theme.s(8); anchors.verticalCenter: parent.verticalCenter
        text: c.text; color: Theme.soft; size: 11
    }
    MouseArea {
        id: ma
        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
        onClicked: { c.forceActiveFocus(); c.toggled(!c.checked) }
    }
}
