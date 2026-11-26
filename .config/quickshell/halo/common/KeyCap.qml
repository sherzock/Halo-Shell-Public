// KeyCap (2026-11-24): a key hint that is also a button — "SUPER⇧D lofi mode" (Main.dc.html .key):
// 32 px high, 1 px border .3, half-ink fill, JetBrains Mono 11 px, keys bold white + description.
import QtQuick

Pressable {
    id: k
    property string keys: ""
    property string label: ""
    implicitHeight: Theme.s(Theme.keyHeight)
    implicitWidth: row.implicitWidth + Theme.s(20)
    color: Theme.keyFill
    border.width: 1
    border.color: lit ? Theme.lilac : Theme.keyBorder
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s(8)
        Text {
            visible: k.keys !== ""
            text: k.keys
            font.family: Theme.mono; font.pixelSize: Theme.s(Theme.fsMeta); font.weight: Font.Bold
            font.letterSpacing: Theme.tracking(0.04, Theme.s(Theme.fsMeta))
            color: Theme.light ? Theme.glow : Theme.white
        }
        Text {
            visible: k.label !== ""
            text: k.label
            font.family: Theme.mono; font.pixelSize: Theme.s(Theme.fsMeta)
            font.letterSpacing: Theme.tracking(0.04, Theme.s(Theme.fsMeta))
            color: Theme.soft
        }
    }
}
