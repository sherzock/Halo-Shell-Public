pragma Singleton
// Theme (2026-12-02): a small copy of HALO's tokens (common/Theme.qml) so the clicker looks like the rest of
// the desktop but stays a standalone config (it must not break, or be broken by, the HALO shell).
// Follows HALO's light/dark switch (~/.local/state/halo/theme).
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: t
    readonly property bool light: modeFile.text().trim() === "light"
    property FileView modeFile: FileView {
        path: Quickshell.env("HOME") + "/.local/state/halo/theme"
        watchChanges: true; onFileChanged: reload(); printErrors: false; blockLoading: true
    }

    readonly property real scale: {
        const sc = Quickshell.screens.length ? Quickshell.screens[0] : null
        return sc ? Math.max(1, Math.min(2, sc.width / 1440)) : 1
    }
    function s(px) { return Math.round(px * scale) }

    readonly property color night:  light ? "#ffffff" : "#0b0a16"
    readonly property color peri:   light ? "#5b5ef0" : "#6b6ef5"
    readonly property color peri2:  light ? "#5b5ef0" : "#8f8cff"
    readonly property color lilac:  light ? "#a9a6ff" : "#c9c4ff"
    readonly property color glow:   light ? "#141418" : "#f4f2ff"
    readonly property color soft:   light ? "#2a2a33" : "#d6d3f0"
    readonly property color muted:  light ? "#3c3c46" : "#a9a6c8"
    readonly property color alarm:  "#ff5f57"
    readonly property color warm:   "#ffcf9e"
    readonly property color panelFill:   light ? Qt.rgba(0.96, 0.96, 0.97, 0.98) : Qt.rgba(8/255, 7/255, 16/255, 0.97)
    readonly property color panelBorder: Qt.alpha(glow, light ? 0.5 : 0.40)
    readonly property color hairline:    Qt.alpha(glow, light ? 0.24 : 0.18)
    readonly property color btnBorder:   Qt.alpha(glow, 0.35)
    readonly property color hover:       Qt.alpha(glow, 0.06)

    readonly property string display: "Inter Tight"
    readonly property string mono:    "JetBrains Mono"
    readonly property string serif:   "Instrument Serif"
}
