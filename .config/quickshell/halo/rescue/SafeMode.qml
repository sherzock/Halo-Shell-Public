// SafeMode (2026-11-24): what the desktop shows while the shell runs in safe mode, mockup 14c. A part that
// shell.qml loads ONLY in safe mode (~/.local/state/halo/safe-mode exists; the desktop part is off then).
// A plain eclipse, "back, in safe mode.", which parts are up, and two ways on:
//   ⏎ show the crash again — the journal of the shell unit in kitty (the rescue screen itself would close
//     at once: the unit is up now)
//   O safe mode off — removes the file and restarts the shell with every part
// On start it sits on the Top layer with the keyboard (Esc puts it away); after that it stays on the Bottom
// layer as the desktop, under the windows. IPC "safe": show (back on top), off.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../common"

Scope {
    id: root
    property bool front: true
    readonly property string unit: "halo.service"
    function crash() { Quickshell.execDetached([Quickshell.env("HOME") + "/.config/hypr/scripts/app.sh", "run", "--hold", "journalctl", "--user", "-u", unit, "-n", "80", "--no-pager"]); front = false }
    function off() {
        Quickshell.execDetached(["sh", "-c", 'rm -f "$1/safe-mode"; if [ -n "$INVOCATION_ID" ]; then systemctl --user restart halo.service; else quickshell ipc -c halo call halo reload; fi', "sh", Theme.stateDir])
    }
    IpcHandler {
        target: "safe"
        function show(): void { root.front = true }
        function off(): void { root.off() }
    }

    component Face: Item {
        id: face
        readonly property real u: Math.min((height + Theme.s(Theme.barHeight)) / 900, width / 1440)
        function px(v) { return v * u }
        function py(v) { return (v - 44) * u }
        Eclipse { x: parent.width / 2 - width / 2; y: face.py(380) - height / 2; size: face.px(186); breath: 0.4 }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter; y: face.py(522)
            text: "back, in safe mode."
            font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: face.px(46); font.letterSpacing: -face.px(46) * 0.05; color: Theme.glow
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter; y: face.py(586)
            textFormat: Text.StyledText
            text: "bar · notifications · launcher · osd are up · the rest stays off until <font color='" + Theme.glow + "'>O safe off</font>"
            font.family: Theme.mono; font.pixelSize: face.px(11); color: Theme.soft
        }
        Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter; y: face.py(622)
            width: bt.width + face.px(30); height: face.px(36)
            color: bm.containsMouse ? Theme.hover : Qt.alpha(Theme.ink, 0.4); border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
            Text { id: bt; anchors.centerIn: parent; text: "↻ show the crash again · ⏎"; font.family: Theme.mono; font.pixelSize: face.px(11); color: Theme.glow }
            MouseArea { id: bm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.crash() }
        }
    }

    // the desktop (under the windows)
    PanelWindow {
        screen: Quickshell.screens[0]
        WlrLayershell.namespace: "halo-safe-desktop"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Normal
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        Face { anchors.fill: parent }
    }
    // the first look (with the keyboard)
    PanelWindow {
        id: top
        visible: root.front
        screen: Quickshell.screens[0]
        WlrLayershell.namespace: "halo-safe"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        exclusionMode: ExclusionMode.Normal
        anchors { top: true; bottom: true; left: true; right: true }
        color: Qt.alpha(Theme.ink, 0.55)
        Face { anchors.fill: parent }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s(28)
            text: "⏎ show the crash · O safe mode off · esc to the desktop"
            font.family: Theme.mono; font.pixelSize: Theme.t(Theme.fsMeta); color: Theme.muted
        }
        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Escape) root.front = false
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) root.crash()
                else if (e.key === Qt.Key_O) root.off()
                else return
                e.accepted = true
            }
        }
    }
}
