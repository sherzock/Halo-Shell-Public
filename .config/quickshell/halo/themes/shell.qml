// Standalone: quickshell -p ~/.config/quickshell/halo/themes/shell.qml, then
// quickshell ipc -p … call themes toggle x. By URL: see wallpaper/shell.qml
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Themes.qml" }
}
