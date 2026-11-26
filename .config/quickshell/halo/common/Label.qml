// Label (2026-11-24): the technical voice — JetBrains Mono 10.5 px, tracking .12 em, muted.
// `[01] TIME`, `A.NET`, `SUPER + O · PRIVACY MENU`. caps: false for lowercase meta ("vesktop · message").
import QtQuick

Text {
    property bool caps: true
    property real size: Theme.fsLabel
    property real trackingEm: 0.12
    font.family: Theme.mono
    font.pixelSize: Theme.s(size)
    font.letterSpacing: Theme.tracking(trackingEm, Theme.s(size))
    font.capitalization: caps ? Font.AllUppercase : Font.MixedCase
    color: Theme.muted
    renderType: Text.NativeRendering
}
