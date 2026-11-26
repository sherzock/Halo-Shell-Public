// Standalone and the real thing: tools/lock.sh runs `quickshell -n -p ~/.config/quickshell/halo/lock/shell.qml`.
// Loaded by URL (a config root can't import ../common). Preview: LOCK_PREVIEW=20 quickshell -p this file.
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Lock.qml" }
}
