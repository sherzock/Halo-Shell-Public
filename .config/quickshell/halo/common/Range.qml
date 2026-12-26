// Range (2026-11-24): slider with an orb thumb (Control.dc.html .rng): 4 px track
// linear-gradient(90deg, haze, peri2, glow), 18 px orb thumb. Keyboard: ←/→ step, PgUp/PgDn ×10,
// Home/End. `moved(value)` fires on user input only (backends listen to it, not to `value`).
import QtQuick

Item {
    id: r
    property real from: 0
    property real to: 100
    property real value: 50
    property real step: 1
    signal moved(real value)
    implicitHeight: Theme.s(30)
    implicitWidth: Theme.s(240)
    activeFocusOnTab: true

    readonly property real frac: to > from ? Math.max(0, Math.min(1, (value - from) / (to - from))) : 0
    function set(v) {
        v = Math.max(from, Math.min(to, Math.round(v / step) * step))
        if (v !== value) { value = v; moved(v) }
    }
    Keys.onPressed: (e) => {
        const big = (to - from) / 10
        if (e.key === Qt.Key_Left || e.key === Qt.Key_Down) r.set(value - step)
        else if (e.key === Qt.Key_Right || e.key === Qt.Key_Up) r.set(value + step)
        else if (e.key === Qt.Key_PageDown) r.set(value - big)
        else if (e.key === Qt.Key_PageUp) r.set(value + big)
        else if (e.key === Qt.Key_Home) r.set(from)
        else if (e.key === Qt.Key_End) r.set(to)
        else return
        e.accepted = true
    }
    Rectangle {
        id: track
        anchors.verticalCenter: parent.verticalCenter
        x: thumb.size / 2; width: parent.width - thumb.size
        height: Theme.s(4)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: Theme.haze }
            GradientStop { position: 0.5; color: Theme.peri2 }
            GradientStop { position: 1; color: Theme.glow }
        }
    }
    Orb {
        id: thumb
        size: Theme.s(18)
        mid: 0.4
        x: track.x + r.frac * track.width - size / 2
        anchors.verticalCenter: parent.verticalCenter
        glowStrength: r.activeFocus || ma.containsMouse ? 1 : 0.8
        Behavior on glowStrength { NumberAnimation { duration: 160 } }   // 2026-12-16
    }
    FocusRing { target: r }
    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        function at(mx) { r.set(r.from + (mx - track.x) / track.width * (r.to - r.from)) }
        onPressed: (m) => { r.forceActiveFocus(); at(m.x) }
        onPositionChanged: (m) => { if (pressed) at(m.x) }
        onWheel: (w) => r.set(r.value + (w.angleDelta.y > 0 ? r.step : -r.step))
    }
}
