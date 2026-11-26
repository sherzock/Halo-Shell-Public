// Display (2026-11-24): the very big black grotesque — Inter Tight 800, tracking −0.055 em, tight leading.
// Clocks, LAUNCH, PRIVACY, GOOD NIGHT, RESTORE. `size` in mockup px.
import QtQuick

Text {
    property real size: Theme.fsHuge
    property real trackingEm: -0.055
    font.family: Theme.display
    font.weight: Font.ExtraBold
    font.pixelSize: Theme.s(size)
    font.letterSpacing: Theme.tracking(trackingEm, Theme.s(size))
    lineHeight: 0.86
    color: Theme.glow
}
