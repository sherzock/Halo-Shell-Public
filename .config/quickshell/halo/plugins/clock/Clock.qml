// [01] TIME, the "clock" plugin (2026-12-03: was a widget of desktop/Desktop.qml). The clock (12 h + AM/PM, or
// 24 h from settings bar.clock24), the long date + iso date (setting "date"), seconds small after the minutes
// (setting "seconds"). Placed by plugin.json (mockup px 64, 92); `halo` is the desktop's: s() = mockup px →
// screen, u, shown (the desktop is on screen: the timer only runs then).
import QtQuick
import "../../common"

Item {
    id: c
    property var halo
    readonly property var cfg: halo ? halo.cfg : ({})
    function px(v) { return halo ? halo.s(v) : v }
    readonly property bool clock24: Sys.cfg("bar").clock24 === true
    readonly property var dayNames: ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    readonly property var monthNames: ["January", "February", "March", "April", "May", "June", "July", "August",
                                       "September", "October", "November", "December"]
    property date now: new Date()
    Timer { interval: 1000; repeat: true; running: !!c.halo && c.halo.shown; triggeredOnStart: true; onTriggered: c.now = new Date() }
    width: childrenRect.width; height: childrenRect.height

    Label { id: tl; text: "[01] TIME"; size: 10.5 * (c.halo ? c.halo.u : 1) / Theme.scale }
    Row {
        id: clockRow
        // Inter's line box leaves ~18 px above the digits at 188 px: pull up to the mockup's 14 px gap
        anchors { top: tl.bottom; topMargin: -c.px(4) }
        spacing: c.px(16)
        Text {
            id: big
            text: c.clock24 ? Qt.formatTime(c.now, "HH:mm") : ((c.now.getHours() + 11) % 12 + 1) + ":" + String(c.now.getMinutes()).padStart(2, "0")
            font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: c.px(188)
            font.letterSpacing: Theme.tracking(-0.075, c.px(188))
            lineHeight: 0.78
            color: Theme.glow
        }
        Text {
            visible: c.cfg.seconds === true
            anchors.baseline: big.baseline
            text: String(c.now.getSeconds()).padStart(2, "0")
            font.family: Theme.mono; font.pixelSize: c.px(11); color: Theme.glow
        }
        Text {
            visible: !c.clock24
            anchors.baseline: big.baseline
            text: c.now.getHours() < 12 ? "AM" : "PM"
            font.family: Theme.mono; font.pixelSize: c.px(11); color: Theme.soft2
        }
    }
    Row {
        visible: c.cfg.date !== false
        anchors { top: clockRow.bottom; topMargin: -c.px(22) }
        spacing: c.px(16)
        Text {
            id: longDate
            text: c.dayNames[c.now.getDay()] + ", " + c.monthNames[c.now.getMonth()] + " " + c.now.getDate()
            font.family: Theme.serif; font.italic: true; font.pixelSize: c.px(32); color: Theme.glow
        }
        Text {
            anchors.baseline: longDate.baseline
            text: Sys.isoDate(c.now)
            font.family: Theme.mono; font.pixelSize: c.px(11); color: Theme.muted
        }
    }
}
