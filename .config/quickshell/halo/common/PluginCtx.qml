// PluginCtx (2026-12-03): the `halo` object a plugin's QML gets. The bar, the desktop and shell.qml (panels) each
// add what their plugins need (sizes, orientation, the desktop's scale…); this is what every plugin gets.
//   pid    the plugin's id        cfg    its settings (Plugins.cfg: plugins.ID.KEY over its defaults, live)
//   theme  HALO's Theme           sys    Sys (settings, paths, sounds)
import QtQuick

QtObject {
    property string pid
    readonly property var cfg: Plugins.cfg(pid)
    readonly property var theme: Theme
    readonly property var sys: Sys
}
