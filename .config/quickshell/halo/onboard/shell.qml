// Standalone: quickshell -p ~/.config/quickshell/halo/onboard/shell.qml, then
// quickshell ipc -p … call onboard start. By URL: see wallpaper/shell.qml
import Quickshell
import Quickshell.Io
ShellRoot {
    LazyLoader { id: l; active: true; source: "file://" + Quickshell.shellDir + "/Onboard.qml" }
    IpcHandler { target: "onboard"; function start(): string { return l.item ? l.item.ipc.start() : "off" } }
}
