// Btn (2026-11-24): ghost button (Main/Control .nbtn/.ghost) — 30 px, transparent, 1 px border .35,
// JetBrains Mono 10.5 px. Hover/focus: lilac border. `active`: inverted fill (glow on night).
// `danger` is for PANIC only (the one red thing on screen).
import QtQuick

Pressable {
    id: b
    property string text: ""
    property bool active: false
    property bool danger: false
    implicitHeight: Theme.s(Theme.btnHeight)
    implicitWidth: label.implicitWidth + Theme.s(20)
    color: active ? (danger ? Theme.alarm : Theme.glow) : (hovered ? Theme.hover : "transparent")
    // hover / on ease in (2026-12-16, the motion review: they switched in a frame)
    Behavior on color { ColorAnimation { duration: Theme.durHover } }
    Behavior on border.color { ColorAnimation { duration: Theme.durHover } }
    border.width: 1
    border.color: danger ? Theme.alarm : active ? Theme.glow : lit ? Theme.lilac : Theme.btnBorder
    Text {
        id: label
        anchors.centerIn: parent
        text: b.text
        font.family: Theme.mono; font.pixelSize: Theme.t(10.5)
        font.letterSpacing: Theme.tracking(0.02, Theme.s(10.5))
        color: b.active ? Theme.night : b.danger ? (Theme.light ? Theme.alarm : Theme.alarmSoft) : Theme.glow
    }
}
