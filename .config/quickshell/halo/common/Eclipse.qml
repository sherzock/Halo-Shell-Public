// Eclipse (2026-11-24): black disc + 2 px glow ring + two soft glows (lilac close, peri wide) that breathe
// over 4 s — launcher preview, welcome clock, lock, PANIC (`red`). Values from Lock.dc.html `lk-glow`:
//   rest  0 0 0 2px #f4f2ff, 0 0 34px 8px rgba(230,226,255,.6), 0 0 140px 40px rgba(107,110,245,.22)
//   peak  0 0 0 2px #fff,    0 0 52px 14px rgba(240,238,255,.8), 0 0 180px 60px rgba(107,110,245,.34)
// `breath` 0..1 comes from an Ambient clock (ambient.wave(Theme.breathe)). Children go inside the disc.
import QtQuick

Item {
    id: e
    property real size: Theme.s(256)
    property real breath: 0
    property bool red: false
    property real ringWidth: Theme.stroke(1.5)
    property color discColor: "#000000"
    default property alias content: inner.data
    width: size; height: size

    readonly property real k: Theme.scale
    // overridable (2026-11-25): the light lock draws an ink disc ringed in the accent on paper
    property color ringColor: red ? Theme.alarm : (breath > 0.5 ? Theme.white : Theme.darkGlow)
    property color nearColor: red ? Theme.alarm : "#ebe8ff"
    property color farColor:  red ? Theme.alarm : Theme.peri

    // wide peri glow
    Glow {
        readonly property real reach: (40 + 140 * 0.5 + (20 + 40 * 0.5) * e.breath) * e.k
        anchors.centerIn: parent
        width: e.size + 2 * reach
        color: e.farColor
        strength: 0.22 + 0.12 * e.breath
        hole: e.size / width * 0.98
    }
    // close lilac/white glow
    Glow {
        readonly property real reach: (8 + 34 * 0.6 + (6 + 18 * 0.6) * e.breath) * e.k
        anchors.centerIn: parent
        width: e.size + 2 * reach
        color: e.nearColor
        strength: 0.6 + 0.2 * e.breath
        hole: e.size / width * 0.98
    }
    Rectangle {
        anchors.fill: parent
        radius: width / 2
        color: e.discColor
        border.width: e.ringWidth
        border.color: e.ringColor
        antialiasing: true
    }
    Item { id: inner; anchors.fill: parent }
}
