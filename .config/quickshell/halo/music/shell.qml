// Standalone: quickshell -p ~/.config/quickshell/halo/music/shell.qml, then
// quickshell ipc -p … call music toggle center (by URL: see wallpaper/shell.qml)
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Music.qml" }
}
