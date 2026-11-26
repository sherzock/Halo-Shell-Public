// Crescent (2026-11-24): the thin moon ring of the video (Main.dc.html svg path, viewBox 38, stroke 1.3).
import QtQuick
import QtQuick.Shapes

Shape {
    id: c
    property real size: Theme.s(36)
    property color tone: Theme.light ? Theme.glow : "#efeaff"
    width: size; height: size
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        scale: Qt.size(Math.max(1, c.size) / 38, Math.max(1, c.size) / 38)
        fillColor: "transparent"
        strokeColor: c.tone
        strokeWidth: 1.3 * 38 / Math.max(1, c.size) * Theme.scale
        PathSvg { path: "M26 6a14 14 0 1 0 0 26a11 11 0 1 1 0-26z" }
    }
}
