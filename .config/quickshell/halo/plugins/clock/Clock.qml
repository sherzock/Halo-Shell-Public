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
        // the minute turns over (2026-12-16, the motion review): only the part that changed moves — the old digits
        // rise out and fade as the new ones rise in from below (.5 s, the entrance curve); "10:" stays put (the first
        // try moved the whole time and doubled the digits that hadn't changed). At rest it is one Text again
        // (exact kerning). Not while hidden, nor with reduce motion.
        Item {
            id: bigBox
            width: big.implicitWidth; height: big.implicitHeight
            baselineOffset: big.baselineOffset
            readonly property string time: c.clock24 ? Qt.formatTime(c.now, "HH:mm") : ((c.now.getHours() + 11) % 12 + 1) + ":" + String(c.now.getMinutes()).padStart(2, "0")
            property string was: ""
            property string keep: ""      // the shared start while turning ("10:"), "" at rest
            onTimeChanged: {
                if (was !== "" && was !== time && !Sys.still && c.halo && c.halo.shown) {
                    let n = 0
                    while (n < Math.min(was.length, time.length) && was[n] === time[n]) n++
                    if (was.length !== time.length) n = 0      // 9:59 → 10:00: everything moves
                    keep = time.slice(0, n)
                    ghost.text = was.slice(n)
                    turn.restart()
                }
                was = time
            }
            Component.onCompleted: was = time
            Text {
                id: big
                visible: !turn.running
                text: bigBox.time
                font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: c.px(188)
                font.letterSpacing: Theme.tracking(-0.075, c.px(188))
                lineHeight: 0.78
                color: Theme.glow
            }
            // while turning: the kept start, still; the new end and the old end beside it
            Text { id: kept; visible: turn.running && bigBox.keep !== ""; text: bigBox.keep; font: big.font; lineHeight: big.lineHeight; color: big.color }
            Text { id: fresh; visible: turn.running; x: bigBox.keep !== "" ? kept.implicitWidth : 0
                   text: bigBox.time.slice(bigBox.keep.length); font: big.font; lineHeight: big.lineHeight; color: big.color }
            Text { id: ghost; opacity: 0; x: fresh.x; font: big.font; lineHeight: big.lineHeight; color: big.color }
            ParallelAnimation {
                id: turn
                NumberAnimation { target: ghost; property: "opacity"; from: 1; to: 0; duration: 320; easing.type: Easing.InQuad }
                NumberAnimation { target: ghost; property: "y"; from: 0; to: -c.px(14); duration: 320; easing.type: Easing.InCubic }
                NumberAnimation { target: fresh; property: "opacity"; from: 0; to: 1; duration: 520; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                NumberAnimation { target: fresh; property: "y"; from: c.px(14); to: 0; duration: 520; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                onFinished: bigBox.keep = ""
            }
        }
        Text {
            visible: c.cfg.seconds === true
            anchors.baseline: bigBox.baseline
            text: String(c.now.getSeconds()).padStart(2, "0")
            font.family: Theme.mono; font.pixelSize: c.px(11); color: Theme.glow
        }
        Text {
            visible: !c.clock24
            anchors.baseline: bigBox.baseline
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
