// The rescue screen's own process: tools/rescue.sh runs `quickshell -n -p …/halo/rescue/shell.qml` (as a transient
// unit) when systemd gives up on the shell. RESCUE_PREVIEW=1 to look at it safely. By URL: see wallpaper/shell.qml
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Rescue.qml" }
}
