// Chip (2026-11-24): toggle / filter chip (Launcher prefixes, bar modes, Control toggles; .chip):
// 30 px, 1 px border .28, JetBrains Mono 11 px soft. `checked`: inverted (glow fill, night text).
// `alarm`: REC / mic-in-use chips — red text and border, nothing else red.
import QtQuick

Pressable {
    id: c
    property string text: ""
    property bool checked: false
    property bool alarm: false
    property real size: Theme.fsMeta
    implicitHeight: Theme.s(Theme.btnHeight)
    implicitWidth: label.implicitWidth + Theme.s(20)
    color: checked ? Theme.glow : (hovered ? Theme.hover : "transparent")
    // hover / checked ease in (2026-12-16, the motion review: they switched in a frame)
    Behavior on color { ColorAnimation { duration: Theme.durHover } }
    Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
    border.width: 1
    border.color: alarm ? Theme.alarm : checked ? Theme.glow : lit ? Theme.lilac : Theme.chipBorder
    Text {
        id: label
        anchors.centerIn: parent
        text: c.text
        font.family: Theme.mono; font.pixelSize: Theme.t(c.size)
        font.letterSpacing: Theme.tracking(0.04, Theme.s(c.size))
        color: c.alarm ? Theme.alarm : c.checked ? Theme.night : Theme.soft
    }
}
