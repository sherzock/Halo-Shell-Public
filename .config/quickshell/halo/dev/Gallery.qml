// HALO dev gallery (2026-11-24): the horizon + every common/ component on one screen, to compare with the
// mockups. Runs on the Background layer (behind windows: switch to an empty workspace to look at it).
//   quickshell -p ~/.config/quickshell/halo/dev/shell.qml   (loads this file by URL)
//   HALO_SHOT=/path/out.png …   → renders, saves a PNG of itself (grabToImage, windows not included), quits
//   HALO_GALLERY=wall           → only the wallpaper (no component sheet)
import QtQuick
import Quickshell
import Quickshell.Wayland
import "../common"

Scope {
    PanelWindow {
        id: win
        screen: Quickshell.screens[0]
        WlrLayershell.namespace: "halo-gallery"
        WlrLayershell.layer: WlrLayer.Background
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: Theme.ink

        readonly property string shot: Quickshell.env("HALO_SHOT") ?? ""
        readonly property bool sheet: (Quickshell.env("HALO_GALLERY") ?? "") !== "wall"

        Ambient { id: clock; running: true; t: 1.3 }

        Item {
            id: scene
            anchors.fill: parent
            Horizon { anchors.fill: parent; ambient: clock }

            Item {
                visible: win.sheet
                anchors.fill: parent

                // left column: type
                Column {
                    x: Theme.s(64); y: Theme.s(90)
                    spacing: Theme.s(10)
                    Label { text: "[01] time" }
                    Display { text: "2:04"; size: 190; trackingEm: -0.07 }
                    Row {
                        spacing: Theme.s(16)
                        Serif { text: "Tuesday, November 24"; size: 34; italic: true }
                        Label { text: "2026.11.24"; caps: false; anchors.baseline: parent.children[0].baseline }
                    }
                }

                // orbs / rings / eclipse
                Row {
                    x: Theme.s(64); y: Theme.s(520)
                    spacing: Theme.s(28)
                    Orb { size: Theme.s(18); anchors.verticalCenter: parent.verticalCenter }
                    RingBubble { size: Theme.s(14); anchors.verticalCenter: parent.verticalCenter }
                    RingBubble { size: Theme.s(10); anchors.verticalCenter: parent.verticalCenter }
                    Orb { size: Theme.s(44); glowReach: 0.55; pulse: clock.wave(1.2); anchors.verticalCenter: parent.verticalCenter }
                    Orb { size: Theme.s(22); variant: "alarm"; anchors.verticalCenter: parent.verticalCenter }
                    Crescent { anchors.verticalCenter: parent.verticalCenter }
                }
                Eclipse {
                    x: Theme.s(1000); y: Theme.s(560)
                    size: Theme.s(170)
                    breath: clock.wave(Theme.breathe)
                    Label { anchors.centerIn: parent; text: "e x c # 3"; trackingEm: 0.3 }
                }

                // controls
                Column {
                    x: Theme.s(64); y: Theme.s(610)
                    spacing: Theme.s(14)
                    Row {
                        spacing: Theme.s(10)
                        KeyCap { keys: "SUPER⇧D"; label: "lofi mode"; focus: true }
                        KeyCap { keys: "SUPER Y"; label: "shelf" }
                        Btn { text: "reply · super⇧N" }
                        Btn { text: "active"; active: true }
                        Btn { text: "PANIC"; danger: true }
                    }
                    Row {
                        spacing: Theme.s(8)
                        Repeater {
                            model: ["=", ">", "?", "/", "~", "@", ":", "!", "#"]
                            Chip { required property string modelData; required property int index; text: modelData; checked: index === 0 }
                        }
                        Chip { text: "REC"; alarm: true }
                    }
                    Row {
                        spacing: Theme.s(20)
                        Field { placeholder: "reply…"; serif: true; width: Theme.s(260) }
                        Range { width: Theme.s(240); value: 64; anchors.verticalCenter: parent.verticalCenter }
                    }
                }

                // panel with overshoot (notification-like) + toast
                Panel {
                    x: Theme.s(1060); y: Theme.s(62)
                    width: Theme.s(358); height: Theme.s(136)
                    Column {
                        spacing: Theme.s(6)
                        Label { text: "vesktop · message"; caps: false; trackingEm: 0.06 }
                        Text { text: "Alex"; font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: Theme.s(15); color: Theme.glow }
                        Serif { text: "are you still up? the build finished"; size: 19 }
                    }
                }
                Toast {
                    id: toast
                    x: Theme.s(1060); y: Theme.s(240)
                    Component.onCompleted: show("note deleted.", "undo", 600000)
                }
            }
        }

        Timer {
            running: win.shot !== ""; interval: 2500
            onTriggered: scene.grabToImage(r => { r.saveToFile(win.shot); Qt.quit() })
        }
    }
}
