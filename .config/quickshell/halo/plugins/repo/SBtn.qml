// SBtn (2026-12-03, was an inline component of Repo.qml): a small outlined button of the viewer.
import QtQuick
import "../../common"

Rectangle {
    id: sbx
    property string label
    signal clicked()
    property real u: 1
    width: sbt.width + 20 * u; height: 30 * u
    color: sbxm.containsMouse ? Theme.hover : "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
    Text { id: sbt; anchors.centerIn: parent; text: sbx.label; font.family: Theme.mono; font.pixelSize: 10.5 * sbx.u; color: Theme.glow }
    MouseArea { id: sbxm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sbx.clicked() }
}
