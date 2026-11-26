// Focus ring (2026-11-24): `outline: 1px solid lilac; outline-offset: 3px` of the mockups. Put it inside
// any focusable control: it follows the parent's activeFocus. Keyboard first: every control shows it.
import QtQuick

Rectangle {
    property Item target: parent
    property real offset: Theme.s(3)
    anchors.fill: parent
    anchors.margins: -offset
    color: "transparent"
    border.width: 1
    border.color: Theme.lilac
    visible: !!target && target.activeFocus
}
