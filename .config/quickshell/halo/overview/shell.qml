// Standalone: quickshell -p ~/.config/quickshell/halo/overview/shell.qml, then
// quickshell ipc -p … call overview toggle x (or setups toggle x). By URL: see wallpaper/shell.qml
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Overview.qml" }
}
