// Standalone: quickshell -p ~/.config/quickshell/halo/launcher/shell.qml (by URL: see wallpaper/shell.qml)
// then: quickshell ipc -p ~/.config/quickshell/halo/launcher/shell.qml call launcher toggle apps
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Launcher.qml" }
}
