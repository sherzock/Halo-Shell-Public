// Standalone: quickshell -p ~/.config/quickshell/halo/keys/shell.qml, then
// quickshell ipc -p … call keys toggle x. By URL: see wallpaper/shell.qml
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Keys.qml" }
}
