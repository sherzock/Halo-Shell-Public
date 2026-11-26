// Standalone: quickshell -p ~/.config/quickshell/halo/privacy/shell.qml, then
// quickshell ipc -p … call privacy toggle right (by URL: see wallpaper/shell.qml)
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Privacy.qml" }
}
