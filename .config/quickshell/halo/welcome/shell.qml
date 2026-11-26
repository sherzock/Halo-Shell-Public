// Standalone: quickshell -p ~/.config/quickshell/halo/welcome/shell.qml, then
// quickshell ipc -p … call welcome toggle center (by URL: see wallpaper/shell.qml)
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Welcome.qml" }
}
