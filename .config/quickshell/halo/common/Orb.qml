// Orb (2026-11-24): the glowing ball with a white core — active workspace, selected items, play button,
// slider thumbs, cover stand-in, weather. radial-gradient(circle at 50% 45%, #fff, #d9d5ff, #7b7ef7) +
// outer glow (box-shadow 0 0 12px). variant: "peri" (default) | "alarm" (critical, REC) | "warm" (lofi).
// `pulse` (0..1, from an Ambient clock) swells the glow, e.g. the music cover that beats.
import QtQuick
import QtQuick.Shapes

Item {
    id: o
    property real size: Theme.s(18)
    property string variant: "peri"
    property real glowStrength: 0.9
    property real glowReach: 0.66        // glow radius beyond the edge, × size (12 px on an 18 px orb)
    property real pulse: 0
    property real mid: 0.4               // where the lilac stop sits
    width: size; height: size

    readonly property color cMid:  variant === "alarm" ? Theme.alarmSoft : variant === "warm" ? Theme.warm : Theme.orbMid
    readonly property color cEdge: variant === "alarm" ? Theme.alarm : variant === "warm" ? "#e8a46a" : Theme.orbEdge
    readonly property color cGlow: variant === "alarm" ? Theme.alarm : variant === "warm" ? Theme.warm : Theme.peri2

    Glow {
        visible: o.glowStrength > 0
        anchors.centerIn: parent
        width: o.size * (1 + 2 * o.glowReach * (1 + 0.35 * o.pulse))
        color: o.cGlow
        strength: o.glowStrength * (0.75 + 0.25 * o.pulse)
        hole: o.size / width * 0.9
    }
    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1; strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: o.size * 0.5; centerY: o.size * 0.45; centerRadius: o.size * 0.743
                focalX: centerX; focalY: centerY
                GradientStop { position: 0; color: Theme.white }
                GradientStop { position: o.mid; color: o.cMid }
                GradientStop { position: 1; color: o.cEdge }
            }
            PathAngleArc { centerX: o.size / 2; centerY: o.size / 2; radiusX: o.size / 2; radiusY: o.size / 2; startAngle: 0; sweepAngle: 360 }
        }
    }
}
