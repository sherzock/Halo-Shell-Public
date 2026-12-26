// Enter (2026-11-25): DESIGN.md's entrance ("from +8–14 px and blur 6–10 px, stagger 30–50 ms",
// cubic-bezier(.2,.8,.2,1)) for a whole panel's content, shared by every menu and the hub's tabs.
// Before, panels only faded (200–250 ms linear) and tabs slid as one block.
// Place it as a SIBLING of the content it reveals (never inside it: it renders that item):
//     Item { id: content; anchors.fill: parent; … }
//     Enter { target: content; when: root.open }        // plays every time `when` turns true
// or call play() (tab changes). Exit (2026-11-25): when `when` turns false (or leave() is called) the same
// pass runs backwards and faster — the bottom bands go first, the content sinks a little, blurs and
// fades, accelerating away — and the content stays hidden until the next play(); the window itself
// stays up while `leaving`, so parts bind their window's visibility to `open || enter.leaving`. While it runs, the content is drawn through shaders/enter.frag —
// bands from the top start first, each rises and sharpens; at rest the shader is off and the content
// is drawn normally (live: animations inside keep running during the entrance too).
import QtQuick

Item {
    id: e
    required property Item target
    property bool when: false
    property int duration: 620          // the whole cascade; one band takes duration × (1 − spread)
    property real spread: 0.32          // ≈ 200 ms from the top band to the bottom one
    property real rise: Theme.s(12)     // px
    property real blur: Theme.s(8)      // px
    property int exitDuration: 300
    property real progress: 1
    property bool gone: false              // left: keep the content hidden until the next play()
    readonly property bool running: anim.running || out.running
    readonly property bool leaving: out.running

    function play() {
        if (!target || target.width <= 0 || target.height <= 0) { gone = false; return }
        out.stop(); gone = false
        anim.restart()
    }
    function leave() {
        if (!target || target.width <= 0 || target.height <= 0) return
        anim.stop()
        out.from = progress
        out.restart()
    }
    onWhenChanged: if (when) play(); else leave()

    x: target ? target.x : 0; y: target ? target.y : 0
    width: target ? target.width : 0; height: target ? target.height : 0
    z: target ? target.z + 1 : 0

    ShaderEffectSource {
        id: src
        sourceItem: e.running || e.gone ? e.target : null
        hideSource: e.running || e.gone
        live: true
        visible: false
    }
    ShaderEffect {
        anchors.fill: parent
        visible: e.running
        property var source: src
        property real progress: e.progress
        // reduce motion / lite (2026-12-16, the motion review): the same pass as a short plain fade — no rise,
        // no blur, no cascade (before, Sys.still froze the ambient but every panel still rose and unblurred)
        property real spread: Sys.still ? 0 : e.spread
        property real rise: e.height > 0 && !Sys.still ? e.rise / e.height : 0
        property real blur: Sys.still ? 0 : e.blur
        property vector2d texel: Qt.vector2d(1 / Math.max(1, width), 1 / Math.max(1, height))
        fragmentShader: "shaders/enter.frag.qsb"
    }
    NumberAnimation { id: anim; target: e; property: "progress"; from: 0; to: 1; duration: Sys.still ? 200 : e.duration }
    // backwards: bands with a larger y reach 0 first (bottom leaves first); the per-band ease-out run in
    // reverse is an ease-in, so it accelerates away
    NumberAnimation { id: out; target: e; property: "progress"; to: 0; duration: Sys.still ? 150 : e.exitDuration; onFinished: e.gone = true }
}
