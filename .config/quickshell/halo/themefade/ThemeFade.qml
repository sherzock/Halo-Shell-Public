// ThemeFade (2026-12-16, the motion review): a theme change (mode, accents, palette) as a crossfade instead of a flip in one frame.
// On Theme.flipRequested every screen gets a click-through overlay with a still of itself (ScreencopyView,
// one frame); once the still is up, Theme applies the new mode underneath and the still fades out (.45 s),
// so the bar, the panels, the desktop and the windows' borders all turn over together.
// Reduce motion / lite: no still, the mode applies at once. Hyprland must not animate this layer
// (layer rule "theme-fade" no_anim in hyprland.lua), or the still itself would pop in.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Wayland
import "../common"

Scope {
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: w
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "theme-fade"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            mask: Region {}              // never takes a click
            property string phase: ""     // "" | "grab" | "hold" | "fade"
            visible: phase !== ""
            Component.onCompleted: Theme.faders++
            Component.onDestruction: Theme.faders--

            Connections {
                target: Theme
                // the flip itself stalls the shell for a moment (every colour binding, the wallpaper…); an
                // animation started before it finished its .45 s inside the stall and showed nothing
                // (2026-12-16, "no veo la transicion"). So: hold the still until the mode has applied and a beat
                // has passed, then fade.
                function onFlipped() { if (w.phase === "hold") settle.restart() }
                function onFlipRequested() {
                    if (Sys.still || w.phase !== "") { Theme.flipReady(); return }
                    w.phase = "grab"
                    safety.restart()
                }
            }
            Loader {               // a fresh view each time: one frame of this screen
                id: still
                anchors.fill: parent
                active: w.phase !== ""
                sourceComponent: ScreencopyView {
                    captureSource: w.screen
                    live: false              // one frame, taken as soon as the view is ready
                    onHasContentChanged: if (hasContent && w.phase === "grab") {
                        w.phase = "hold"
                        Theme.flipReady()
                    }
                }
            }
            Timer { id: settle; interval: 120; onTriggered: { w.phase = "fade"; fadeOut.restart() } }
            NumberAnimation {
                id: fadeOut
                target: still; property: "opacity"; from: 1; to: 0
                duration: 500; easing.type: Easing.InOutQuad
                onFinished: { w.phase = ""; still.opacity = 1 }
            }
            Timer {               // no frame came: give up quietly (Theme has applied the mode by its own timer)
                id: safety
                interval: 1500
                onTriggered: if (w.phase === "grab" || w.phase === "hold") w.phase = ""
            }
        }
    }
}
