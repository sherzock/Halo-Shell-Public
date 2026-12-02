// Pinned screenshot (capture/Popup.qml → P / Pin: pin/shell.qml, SHOT_FILE = the image). Moved into HALO 2026-11-30 from the
// old ~/.config/quickshell/shot-pin (dotfiles repo retired); HALO tokens instead of the old theme. Floating window,
// on every workspace, always opaque (rule "shot-pin" in hyprland.lua, by title).
// Move: drag (or Super+drag); size: Super+right-drag.
// Wheel: opacity · double click / right click / Esc: close · Ctrl+C: copy it again.
import QtQuick
import Quickshell
import "../common"

Scope {
    id: root
    readonly property string file: Quickshell.env("SHOT_FILE") || ""

    FloatingWindow {
        id: win
        title: "Pinned screenshot"
        color: "transparent"
        // the image at screen scale, at most 45 % of the screen
        readonly property real dpr: devicePixelRatio || 1.25
        readonly property size src: img.sourceSize
        readonly property real k: src.width > 0
            ? Math.min(1 / dpr, (screen ? screen.width : 2048) * 0.45 / src.width, (screen ? screen.height : 1280) * 0.45 / src.height) : 1
        implicitWidth: Math.max(80, Math.round(src.width * k) + 2)
        implicitHeight: Math.max(60, Math.round(src.height * k) + 2)

        Rectangle {
            id: frame
            anchors.fill: parent
            color: Theme.ink
            border.width: 1
            border.color: Qt.alpha(Theme.glow, 0.5)
            focus: true
            property real imgOpacity: 1
            Image {
                id: img
                anchors.fill: parent; anchors.margins: 1
                source: root.file ? "file://" + root.file : ""
                fillMode: Image.PreserveAspectFit
                smooth: true; mipmap: true
                opacity: frame.imgOpacity
            }
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Escape) Qt.quit()
                else if (e.key === Qt.Key_C && (e.modifiers & Qt.ControlModifier))
                    Quickshell.execDetached(["sh", "-c", 'wl-copy --type image/png < "$1"', "sh", root.file])
            }
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPressed: (m) => { if (m.button === Qt.LeftButton) win.startSystemMove() }
                onClicked: (m) => { if (m.button === Qt.RightButton) Qt.quit() }
                onDoubleClicked: Qt.quit()
                onWheel: (w) => frame.imgOpacity = Math.max(0.2, Math.min(1, frame.imgOpacity + (w.angleDelta.y > 0 ? 0.1 : -0.1)))
            }
        }
    }
}
