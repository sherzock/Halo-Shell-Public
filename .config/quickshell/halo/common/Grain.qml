// Grain (2026-11-24): film grain as a pre-baked, tiled noise texture (tools/make-grain.py) jittered in
// 4 steps every 0.5 s (Main.dc.html .grain) — never a per-frame shader. Light specks on dark ("screen"),
// dark specks on paper ("multiply"). `t` from an Ambient clock; strength 0.12–0.22.
import QtQuick

Item {
    id: g
    property real t: 0
    property real strength: 0.2
    clip: true
    opacity: strength           // the texture is full-strength noise; 0.12–0.22 on screen
    readonly property var steps: [[0, 0], [-30, 12], [18, -24], [-12, 30]]
    readonly property int step: Math.floor(t * 8) % 4
    Image {
        x: -Theme.s(40) + Theme.s(g.steps[g.step][0])
        y: -Theme.s(40) + Theme.s(g.steps[g.step][1])
        width: g.width + Theme.s(80); height: g.height + Theme.s(80)
        fillMode: Image.Tile
        smooth: false
        cache: true
        source: Theme.light ? "grain-dark.png" : "grain-light.png"
    }
}
