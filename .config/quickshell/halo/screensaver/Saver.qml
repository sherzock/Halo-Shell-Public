// Saver (2026-11-24): the HALO screensaver (not mocked; the spinning X of the old one is dropped). Black +
// Always dark, also in light mode (2026-11-25): secondary text uses Theme.darkSoft / darkMuted — the
// light tokens were dark grey on black, unreadable.
// grain, the breathing eclipse with the time inside it (the welcome clock motif, mockup 01) and the date
// under it; the whole group glides at ~14 px/s and bounces off the edges so nothing burns in.
// Its own short-lived process, like the old one: tools/screensaver.sh start | stop | preview
// (hypridle: listener idle.screensaver → start, on-resume → stop). Fades in over 1.2 s, out over .5 s.
// IPC "saver": dismiss(). Preview mode (SAVER_PREVIEW=1): takes the keyboard; any key or mouse move ends it.
// Motion: one Ambient clock — 30 fps on AC, 15 on battery.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.UPower
import "../common"

Scope {
    id: root
    readonly property bool preview: Quickshell.env("SAVER_PREVIEW") === "1"
    property bool leaving: false
    function dismiss() { if (leaving) return; leaving = true; quit.start() }
    Timer { id: quit; interval: 550; onTriggered: Qt.quit() }
    IpcHandler { target: "saver"; function dismiss(): void { root.dismiss() } }

    Ambient { id: amb; fps: UPower.onBattery ? 15 : 30 }
    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property bool clock24: (Sys.cfg("bar") || {}).clock24 === true
    readonly property string timeText: clock24 ? Qt.formatTime(clock.date, "HH:mm")
                                              : ((clock.date.getHours() + 11) % 12 + 1) + ":" + Qt.formatTime(clock.date, "mm")

    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "screensaver"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: root.preview ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            readonly property real u: Math.min(height / 900, width / 1440)   // 2026-12-24: fitted to the tighter side (a 21:9 or a portrait screen), not the height alone
            function px(v) { return v * u }

            Item {
                id: stage
                anchors.fill: parent
                opacity: 0
                Component.onCompleted: opacity = 1
                Behavior on opacity { NumberAnimation { duration: root.leaving ? 500 : 1200; easing.type: Easing.InOutQuad } }
                Binding on opacity { when: root.leaving; value: 0 }

                Rectangle { anchors.fill: parent; color: Theme.black }
                Grain { anchors.fill: parent; t: amb.t; strength: 0.12 }

                Item {
                    id: group
                    width: win.px(420); height: win.px(470)
                    // bounce: a triangle wave per axis, different speeds so the path never repeats soon
                    function tri(t, span) { const p = (t % (2 * span)); return p < span ? p : 2 * span - p }
                    readonly property real spanX: Math.max(1, stage.width - width)
                    readonly property real spanY: Math.max(1, stage.height - height)
                    x: tri(amb.t * win.px(14) + spanX * 0.5, spanX)
                    y: tri(amb.t * win.px(10) + spanY * 0.4, spanY)

                    Eclipse {
                        id: ecl
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: win.px(60)
                        size: win.px(260)
                        breath: amb.wave(Theme.breathe)
                        Text {
                            anchors.centerIn: parent
                            text: root.timeText
                            font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(68)
                            font.letterSpacing: -win.px(68) * 0.06
                            color: Theme.darkGlow
                        }
                    }
                    RingBubble { x: ecl.x + ecl.width + win.px(18); y: ecl.y + win.px(8) - win.px(8) * amb.wave(5); size: win.px(14); strokeAlpha: 1; tone: Theme.bubble }
                    Crescent { x: ecl.x - win.px(52); y: ecl.y + ecl.height * 0.62 - win.px(8) * amb.wave(6, 1); size: win.px(32) }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: ecl.y + ecl.height + win.px(64)
                        text: Qt.locale("en_US").toString(clock.date, "dddd, MMMM d")
                        font.family: Theme.serif; font.pixelSize: win.px(24); color: Theme.darkSoft
                    }
                }
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.preview
                hoverEnabled: true
                cursorShape: Qt.BlankCursor
                property point first: Qt.point(-1, -1)
                onPositionChanged: (m) => {   // ignore the first event (the pointer is already there)
                    if (first.x < 0) { first = Qt.point(m.x, m.y); return }
                    if (Math.abs(m.x - first.x) + Math.abs(m.y - first.y) > 12) root.dismiss()
                }
                onPressed: root.dismiss()
            }
            Item { anchors.fill: parent; focus: root.preview; Keys.onPressed: root.dismiss() }
        }
    }
}
