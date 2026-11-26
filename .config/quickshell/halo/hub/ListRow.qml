// ListRow (2026-11-24): one row of a hub list (Wi-Fi networks, Bluetooth devices, audio outputs…), in the
// launcher's row language (mockup 03): a 30 px box (circle or square; an orb fill when chosen), the name
// (Inter Tight 700), a mono meta line and a kind tag on the right. The chosen row's frame is drawn by
// the list (a gliding highlight, see Wifi.qml), not here. `busy` dims the row while its action runs.
import QtQuick
import "../common"

Item {
    id: r
    property string glyph: ""
    property real signalLevel: -1         // ≥ 0: a Wi-Fi signal fan (SignalMark) instead of the glyph
    property bool round: false
    property string title: ""
    property string meta: ""
    property string tag: ""
    property bool on: false          // chosen (keyboard / hover)
    property bool lit: false         // the active one (connected, default output…): bright tag
    property bool busy: false
    signal clicked()
    signal altClicked()
    width: parent ? parent.width : 0
    height: Theme.s(48)
    opacity: busy ? 0.5 : 1

    Item {
        id: box
        x: Theme.s(10); anchors.verticalCenter: parent.verticalCenter
        width: Theme.s(30); height: width
        Orb { visible: r.on && r.round; anchors.fill: parent; size: parent.width; glowReach: 0.3; glowStrength: 0.5 }
        Rectangle {
            visible: r.on && !r.round
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.white }
                GradientStop { position: 0.45; color: Theme.orbMid }
                GradientStop { position: 1; color: Theme.orbEdge }
            }
        }
        Rectangle {
            visible: !r.on
            anchors.fill: parent
            radius: r.round ? width / 2 : 0
            color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.45)
        }
        SignalMark {
            visible: r.signalLevel >= 0
            anchors.fill: parent
            level: r.signalLevel
            ink: r.on ? "#0b0a16" : Theme.glow
        }
        Text {
            visible: r.signalLevel < 0
            anchors.centerIn: parent
            text: r.glyph
            font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: Theme.s(12)
            color: r.on ? "#0b0a16" : Theme.glow
        }
    }
    Column {
        x: Theme.s(52); anchors.verticalCenter: parent.verticalCenter
        width: parent.width - x - tagBox.width - Theme.s(24)
        Text {
            width: parent.width; elide: Text.ElideRight
            text: r.title
            font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: Theme.s(16)
            font.letterSpacing: Theme.tracking(-0.02, Theme.s(16))
            color: Theme.glow
        }
        Text {
            visible: text !== ""
            width: parent.width; elide: Text.ElideRight
            text: r.meta
            font.family: Theme.mono; font.pixelSize: Theme.s(10)
            color: Theme.muted
        }
    }
    Rectangle {
        id: tagBox
        visible: r.tag !== ""
        anchors { right: parent.right; rightMargin: Theme.s(12); verticalCenter: parent.verticalCenter }
        width: visible ? tagT.implicitWidth + Theme.s(12) : 0; height: Theme.s(20)
        color: r.lit ? Theme.glow : "transparent"
        border.width: 1; border.color: r.lit ? Theme.glow : Qt.alpha(Theme.glow, 0.3)
        Text {
            id: tagT
            anchors.centerIn: parent
            text: r.tag
            font.family: Theme.mono; font.pixelSize: Theme.s(10)
            font.letterSpacing: Theme.tracking(0.14, Theme.s(10))
            color: r.lit ? Theme.night : Theme.soft
        }
    }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (m) => m.button === Qt.RightButton ? r.altClicked() : r.clicked()
    }
}
