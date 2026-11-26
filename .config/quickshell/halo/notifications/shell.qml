// Standalone: quickshell -p ~/.config/quickshell/halo/notifications/shell.qml (by URL: see wallpaper/shell.qml)
// Needs org.freedesktop.Notifications free: stop rice.service first (tools/dev.sh does it).
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Notifications.qml" }
}
