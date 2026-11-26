// Standalone: quickshell -p ~/.config/quickshell/halo/shelf/shell.qml (by URL: see wallpaper/shell.qml)
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Shelf.qml" }
}
