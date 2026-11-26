// Standalone: quickshell -p ~/.config/quickshell/halo/wallpaper/shell.qml
// Loads Wallpaper.qml by file:// URL (like the main shell): Quickshell's qs:@ view of a config folder doesn't
// reach ../common, so a part opened as the config root couldn't import it.
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Wallpaper.qml" }
}
