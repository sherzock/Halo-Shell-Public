// Panel (2026-11-24): radius 0, 1 px border (.36–.45), translucent fill (blur comes from a Hyprland layer
// rule), and the blueprint overshoot: 1 px lines that run 12 px past the corners along the top and the
// left edges (Main.dc.html .ov::before/::after). Children go inside with `padding` (18 px).
import QtQuick

Item {
    id: p
    property bool overshoot: true
    property real padding: Theme.s(18)
    property color fill: Theme.panelFill
    property color borderColor: Theme.panelBorder
    default property alias content: body.data
    implicitWidth: body.childrenRect.width + 2 * padding
    implicitHeight: body.childrenRect.height + 2 * padding

    Rectangle {
        anchors.fill: parent
        color: p.fill
        border.width: 1
        border.color: p.borderColor
    }
    // overshoot lines
    Rectangle {
        visible: p.overshoot
        x: -Theme.s(Theme.overshootLen); y: 0
        width: p.width + 2 * Theme.s(Theme.overshootLen); height: 1
        color: Theme.overshoot
    }
    Rectangle {
        visible: p.overshoot
        x: 0; y: -Theme.s(Theme.overshootLen)
        width: 1; height: p.height + 2 * Theme.s(Theme.overshootLen)
        color: Theme.overshoot
    }
    Item {
        id: body
        anchors.fill: parent
        anchors.margins: p.padding
    }
}
