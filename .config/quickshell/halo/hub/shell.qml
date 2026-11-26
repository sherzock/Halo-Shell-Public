// Standalone: quickshell -p ~/.config/quickshell/halo/hub/shell.qml (by URL: see wallpaper/shell.qml)
// then: quickshell ipc -p ~/.config/quickshell/halo/hub/shell.qml call hub goto today
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Hub.qml" }
}
