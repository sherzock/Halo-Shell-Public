// Ambient clock (2026-11-24): the only driver of decorative motion in HALO. One per scene/window; children
// read `t` (seconds) and compute their pose from it. Ticks at Theme.ambientFps (30) instead of Qt's
// animations, which would redraw at the monitor's 240 Hz (the old rice learned this the hard way).
// `running: false` freezes the pose (no redraws at all): bind it to visible / !fullscreen / !onBattery.
import QtQuick

QtObject {
    id: a
    property bool running: true
    property real fps: Theme.ambientFps
    property real t: 0
    // helpers: phase in [0,1) of a period, and a 0..1 sine wave ("breathe")
    function phase(period, offset) { const p = (t + (offset || 0)) / period; return p - Math.floor(p) }
    function wave(period, offset) { return 0.5 - 0.5 * Math.cos(2 * Math.PI * phase(period, offset)) }

    property Timer _timer: Timer {
        // frozen while reduce motion / lite mode is on (Sys.still, 2026-11-26)
        interval: Math.round(1000 / a.fps); repeat: true; running: a.running && !Sys.still
        property real last: 0
        onRunningChanged: last = Date.now()
        onTriggered: {
            const now = Date.now()
            a.t += Math.min(0.1, (now - last) / 1000)   // clamp: after a suspend, don't jump
            last = now
        }
    }
}
