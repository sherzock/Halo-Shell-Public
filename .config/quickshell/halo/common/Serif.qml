// Serif (2026-11-24): Instrument Serif — dates, track titles, lyrics, notification bodies, empty states
// ("a free day."). Often italic.
import QtQuick

Text {
    property real size: Theme.fsSerif
    property bool italic: false
    font.family: Theme.serif
    font.italic: italic
    font.pixelSize: Theme.s(size)
    color: Theme.glow
}
