// Standalone: quickshell -p ~/.config/quickshell/halo/switcher/shell.qml, then
// quickshell ipc -p … call switcher key next "$(base64 of the window list)". By URL: see wallpaper/shell.qml
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Switcher.qml" }
}
