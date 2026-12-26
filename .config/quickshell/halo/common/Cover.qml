// Cover (2026-12-16): put one inside a panel's window — Cover { name: "launcher"; on: root.open } — and the desktop
// widgets fade out while it is open (Shared.covers). The name is the panel's; any number can be open at once.
import QtQuick

QtObject {
    property string name
    property bool on: false
    onOnChanged: Shared.cover(name, on)
    Component.onCompleted: Shared.cover(name, on)
    Component.onDestruction: Shared.cover(name, false)
}
