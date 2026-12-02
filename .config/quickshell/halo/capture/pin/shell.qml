// The pinned screenshot's own process (capture/Popup.qml → P / Pin; SHOT_FILE = the image), 2026-11-30. Its own
// entry file, not capture/shell.qml: tools/screenshot.sh finds / ends the capture by that path, and a pinned
// image must neither block the next capture nor be closed by it. By URL (see wallpaper/shell.qml).
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/../Pin.qml" }
}
