// Horizon (2026-11-24): the HALO wallpaper motif — shaders/horizon.frag (lens, beams, ripples, core,
// dome, vignette) + the rising bubbles, the crescent and the grain on top. Positions are mockup px from
// Main.dc.html, mapped like the shader: height ↦ 900, centred horizontally.
// `ambient` drives it; when the ambient stops the whole thing is a still frame (no redraws).
import QtQuick

Item {
    id: h
    required property Ambient ambient
    property real lofi: 0
    property bool bubbles: true
    property real grain: 0.2

    readonly property real u: height / 900            // mockup px → item px
    function mx(x) { return width / 2 + (x - 720) * u }

    ShaderEffect {
        anchors.fill: parent
        property real t: h.ambient.t
        property real aspect: width / Math.max(1, height)
        property real px: 900 / Math.max(1, height)
        property real lofi: h.lofi
        property real light: Theme.light ? 1 : 0
        fragmentShader: "shaders/horizon.frag.qsb"
    }
    Bubbles {
        visible: h.bubbles
        x: h.mx(720); y: 800 * h.u
        t: h.ambient.t
    }
    Crescent {
        x: h.mx(648); y: 560 * h.u
        size: 36 * h.u
        tone: Theme.light ? Theme.glow : "#efeaff"
        opacity: 0.8
    }
    Grain {
        anchors.fill: parent
        t: h.ambient.t
        strength: h.grain
    }
}
