// The capture's own short-lived process: tools/screenshot.sh runs `quickshell -n -p …/capture/shell.qml` with
// SHOT_UI=frame (the selector) or SHOT_UI=popup (+ SHOT_FILE, the actions afterwards). The pinned image has
// its own entry, pin/shell.qml. By URL (see wallpaper/shell.qml).
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + (Quickshell.env("SHOT_UI") === "popup" ? "/Popup.qml" : "/Frame.qml") }
}
