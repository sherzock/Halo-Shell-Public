pragma ComponentBehavior: Bound
// Bubbles (2026-11-24): the column of rings that rises from below the horizon (Main.dc.html @keyframes rise:
// 7 s linear, from scale .6 / opacity 0, opaque at 12 %, to −330 px / scale 1.1 / opacity 0).
// The item's origin is the bottom-centre of the column. `t` from an Ambient clock.
import QtQuick

Item {
    id: b
    property real t: 0
    property real period: Theme.rise
    property real travel: Theme.s(330)
    // [size(mockup px), stroke alpha, delay(s), filled]
    property var items: [[34, .85, 0, false], [16, .75, 1.2, false], [26, .8, 2.4, false],
                         [11, 1, 3.5, true], [42, .7, 4.6, false], [20, .8, 5.8, false]]
    width: 0; height: 0
    Repeater {
        model: b.items
        RingBubble {
            required property var modelData
            readonly property real ph: { const p = (b.t + modelData[2]) / b.period; return p - Math.floor(p) }
            size: Theme.s(modelData[0])
            strokeAlpha: modelData[1]
            filled: modelData[3]
            x: -width / 2
            y: -height / 2 - b.travel * ph
            scale: 0.6 + 0.5 * ph
            opacity: ph < 0.12 ? ph / 0.12 : 1 - (ph - 0.12) / 0.88
        }
    }
}
