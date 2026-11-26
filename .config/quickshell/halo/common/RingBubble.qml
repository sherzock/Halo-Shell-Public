// Ring bubble (2026-11-24): a thin ring (1.3–1.5 px) — rising bubbles, drifting rings, "occupied"
// workspace marks. `filled` draws a tiny orb-like dot instead (the 11 px one in the bubble column).
import QtQuick

Rectangle {
    id: r
    property real size: Theme.s(20)
    property real strokeAlpha: 0.8
    property bool filled: false
    property color tone: Theme.glow
    width: size; height: size; radius: size / 2
    antialiasing: true
    color: filled ? Theme.orbMid : "transparent"
    border.width: filled ? 0 : Theme.stroke(1.5)
    border.color: Qt.alpha(tone, strokeAlpha)
    gradient: filled ? dot : null
    Gradient { id: dot; GradientStop { position: 0; color: Theme.white } GradientStop { position: 1; color: "#9a95ff" } }
}
