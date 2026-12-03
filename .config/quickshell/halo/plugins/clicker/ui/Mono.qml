// Mono label (JetBrains Mono, HALO's label/meta type).
import QtQuick

Text {
    property real size: 10.5
    font.family: Theme.mono
    font.pixelSize: Theme.s(size)
    font.letterSpacing: 0.04 * Theme.s(size)
    color: Theme.muted
}
