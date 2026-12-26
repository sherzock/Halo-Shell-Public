pragma ComponentBehavior: Bound
// Wallpaper (2026-11-24): the horizon (mockup 02) on the Background layer of every monitor, above awww.
// Part of the HALO shell (shell.qml); wallpaper/shell.qml runs it alone.
//
// When it moves: only while the monitor's active workspace is EMPTY, has no fullscreen window and the
// laptop is on AC. Otherwise the horizon is a still frame — no 30 fps redraws, so Hyprland doesn't have
// to recompose the screen behind your windows (the old rice paid for that in battery and heat).
// 2026-12-10: floating windows don't count (Sys.hasTiled): only a tiled one stops the motion.
// HALO_AMBIENT=1 forces motion on (screenshots, tuning); HALO_AMBIENT=0 forces it off.
//
// 2026-11-24 (theme centre): ~/.local/state/halo/wallpaper = "horizon" (or missing) → this part; anything
// else is an image the theme centre set with wallpaper.sh (awww) → the windows go away so the image shows.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.UPower
import "../common"

Scope {
    id: root
    // lofi mode (halo/backends/lofi-mode.sh writes $XDG_RUNTIME_DIR/lofi-mode while it lasts): the
    // horizon's warm light + dust fade in (2026-11-24)
    FileView { id: lofiFile; path: Sys.run + "/lofi-mode"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    Connections { target: Sys; function onRunFilesChanged() { lofiFile.reload() } }   // created / removed by lofi-mode.sh (2026-11-26: was a 3 s poll)
    readonly property bool lofiOn: lofiFile.loaded && lofiFile.text().trim() !== ""
    property real lofi: lofiOn ? 1 : 0
    Behavior on lofi { NumberAnimation { duration: 1200 } }
    readonly property string force: Quickshell.env("HALO_AMBIENT") ?? ""
    FileView {   // a missing file is not watched: create it, then load again
        id: wallFile; path: Theme.stateDir + "/wallpaper"; watchChanges: true; onFileChanged: reload(); printErrors: false
        onLoadFailed: { Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && [ -f "$1/wallpaper" ] || printf horizon > "$1/wallpaper"', "sh", Theme.stateDir]); wallRetry.start() }
    }
    Timer { id: wallRetry; interval: 1000; onTriggered: wallFile.reload() }
    readonly property bool horizon: !wallFile.loaded || ["", "horizon"].includes(wallFile.text().trim())

    // 2026-12-25: both live on the Background layer, where Hyprland draws the newest surface on top. awww is
    // a unit now (awww.service) that comes back after a crash or opens a surface for a new monitor, and that
    // surface then hid the horizon. When awww maps one, the horizon's windows are made again, on top of it.
    property bool remap: false
    Connections {
        target: Hyprland
        function onRawEvent(event) {
            if (root.horizon && event.name === "openlayer" && event.data === "awww-daemon") { root.remap = true; remapTimer.restart() }
        }
    }
    Timer { id: remapTimer; interval: 50; onTriggered: root.remap = false }

    Variants {
        model: root.horizon && !root.remap ? Quickshell.screens : []
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            WlrLayershell.namespace: "halo-wallpaper"
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            exclusionMode: ExclusionMode.Ignore
            anchors { top: true; bottom: true; left: true; right: true }
            color: Theme.ink

            readonly property var mon: Hyprland.monitorFor(modelData)
            readonly property var ws: mon ? mon.activeWorkspace : null
            readonly property bool calm: ws !== null && !Sys.hasTiled(ws) && !ws.hasFullscreen
            readonly property bool moving: root.force === "1" ? true : root.force === "0" ? false
                                           : calm && !UPower.onBattery

            Ambient { id: clock; running: win.moving }
            Horizon {
                anchors.fill: parent
                ambient: clock
                lofi: root.lofi
            }
        }
    }
}
