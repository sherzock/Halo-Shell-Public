// Pressable (2026-11-24): the shared behaviour of every HALO control — Tab reaches it, Enter/Space presses
// it, the mouse hovers/clicks it, the focus ring shows. Visual controls (KeyCap, Btn, Chip) extend it.
// ⇧Enter / right click → altClicked() (the secondary action: "open its menu" on hub tiles).
// 2026-11-24: border is 0 / transparent by default. Qt bug: `Behavior on border.color` on a Rectangle that
// never set its border makes the item punch a fully transparent hole through the window (seen through the
// hub's power-profile buttons; reproduced alone). Controls that want a border set width + colour.
import QtQuick

Rectangle {
    id: p
    readonly property bool hovered: ma.containsMouse
    readonly property bool lit: hovered || activeFocus
    signal clicked()
    signal altClicked()
    activeFocusOnTab: (p.enabled && p.visible) || p.activeFocus   // 2026-11-28: Qt refuses (warns) to drop it while the item holds focus
    color: "transparent"
    border.width: 0
    border.color: "transparent"
    opacity: p.enabled ? 1 : 0.4
    Keys.onPressed: (e) => {
        if (!p.enabled) return
        if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ShiftModifier)) { p.altClicked(); e.accepted = true }
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { p.clicked(); e.accepted = true }
    }
    Behavior on border.color { ColorAnimation { duration: 200 } }
    Behavior on color { ColorAnimation { duration: 200 } }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        enabled: p.enabled
        cursorShape: Qt.PointingHandCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: (m) => m.button === Qt.RightButton ? p.altClicked() : p.clicked()
    }
    FocusRing { z: 10 }
}
