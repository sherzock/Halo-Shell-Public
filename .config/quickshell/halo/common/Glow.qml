// Glow (2026-11-24): a soft radial light — CSS box-shadow / blurred radial-gradient in QML.
// `hole` (0..1 of the radius) keeps the centre clear for rings around a disc (eclipse glows).
// Drawn with Shapes (GPU gradient), never with a blur pass.
import QtQuick
import QtQuick.Shapes

Shape {
    id: g
    property color color: Theme.peri2
    property real strength: 1          // alpha at the brightest point
    property real hole: 0              // 0..1
    property real falloff: 1           // where it reaches 0 (0..1 of the radius)
    width: 100; height: width
    preferredRendererType: Shape.CurveRenderer
    ShapePath {
        strokeWidth: -1; strokeColor: "transparent"
        fillGradient: RadialGradient {
            centerX: g.width / 2; centerY: g.height / 2; centerRadius: g.width / 2
            focalX: centerX; focalY: centerY
            GradientStop { position: 0; color: g.hole > 0 ? "transparent" : Qt.alpha(g.color, g.strength) }
            GradientStop { position: Math.max(0, g.hole - 0.001); color: g.hole > 0 ? "transparent" : Qt.alpha(g.color, g.strength) }
            GradientStop { position: g.hole; color: Qt.alpha(g.color, g.strength) }
            GradientStop { position: g.hole + (g.falloff - g.hole) * 0.35; color: Qt.alpha(g.color, g.strength * 0.45) }
            GradientStop { position: g.falloff; color: "transparent" }
        }
        PathAngleArc { centerX: g.width / 2; centerY: g.height / 2; radiusX: g.width / 2; radiusY: g.height / 2; startAngle: 0; sweepAngle: 360 }
    }
}
