// SignalMark (2026-11-25): a Wi-Fi network's signal as the Wi-Fi fan — a dot and three concentric arcs,
// lit from the dot outwards (1 arc up to 33 %, 2 up to 66 %, 3 above), unlit ones in the same ink at low
// alpha. Replaces the block glyph "▁▂▄▆█", which read as one odd bar in a circle. The user chose the fan
// over four bars and a percentage ring (compared side by side in both modes).
// `level` is 0–100; `ink` follows the row (dark on the chosen row's orb).
import QtQuick
import "../common"

Canvas {
    id: c
    property real level: 0
    property color ink: Theme.glow
    property real dim: 0.22
    readonly property int lit: level <= 0 ? 0 : Math.max(1, Math.min(3, Math.ceil(level / (100 / 3))))
    antialiasing: true
    onLitChanged: requestPaint()
    onInkChanged: requestPaint()
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    function col(on) { return Qt.rgba(ink.r, ink.g, ink.b, on ? 1 : dim) }

    onPaint: {
        const g = getContext("2d")
        g.reset()
        const s = Math.min(width, height), cx = width / 2, cy = height / 2 + s * 0.2
        g.lineCap = "round"
        g.lineWidth = Math.max(1.2, s * 0.06)
        g.fillStyle = col(lit > 0)
        g.beginPath(); g.arc(cx, cy, g.lineWidth * 0.75, 0, Math.PI * 2); g.fill()
        for (let i = 0; i < 3; i++) {
            g.strokeStyle = col(i < lit)
            g.beginPath()
            g.arc(cx, cy, s * (0.15 + 0.115 * i), -Math.PI * 0.75, -Math.PI * 0.25)
            g.stroke()
        }
    }
}
