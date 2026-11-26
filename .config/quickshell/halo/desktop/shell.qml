// Standalone: quickshell -p ~/.config/quickshell/halo/desktop/shell.qml (by URL: see wallpaper/shell.qml)
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Desktop.qml" }
}
