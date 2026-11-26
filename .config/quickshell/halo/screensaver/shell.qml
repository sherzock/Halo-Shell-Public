// Standalone and the real thing: tools/screensaver.sh runs `quickshell -n -p …/halo/screensaver/shell.qml`.
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Saver.qml" }
}
