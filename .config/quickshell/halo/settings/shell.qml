// Standalone: quickshell -p ~/.config/quickshell/halo/settings/shell.qml, then
// quickshell ipc -p … call settings toggle x. By URL: see wallpaper/shell.qml
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Settings.qml" }
}
