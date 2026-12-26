// FitProbe (2026-12-26): put one in a window (FitProbe { name: "launcher"; window: win }) and `halo fit` reports
// what in it draws past the screen's edges while it is open — tools/test-screens.sh runs it on every screen
// shape. Costs nothing until asked: it only registers the window (Sys.trackFit).
import QtQuick

QtObject {
    required property string name
    required property var window
    Component.onCompleted: Sys.trackFit(name, window)
    Component.onDestruction: Sys.untrackFit(window)
}
