// Section header: "[01] SPEED ──────" — HALO's numbered mono label with a hairline.
import QtQuick

Item {
    property string num: "01"
    property string title: ""
    implicitHeight: Theme.s(22)
    Mono {
        id: lbl
        anchors.verticalCenter: parent.verticalCenter
        text: "[" + parent.num + "] " + parent.title.toUpperCase()
        color: Theme.muted
    }
    Rectangle {
        anchors.left: lbl.right; anchors.leftMargin: Theme.s(8); anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        height: 1; color: Theme.hairline
    }
}
