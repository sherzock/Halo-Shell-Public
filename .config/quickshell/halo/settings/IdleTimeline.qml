// IdleTimeline (2026-12-03, was component Timeline in Settings.qml): Power → the idle chain as a line — saver ·
// dim · lock · off · sleep at their times; labels of two close events move apart.
pragma ComponentBehavior: Bound
import QtQuick
import "../common"

Item {
    id: tl
    required property var s      // the Settings part
    property real u: 1
    readonly property real maxT: Math.max(60, tl.s.get("idle.screensaver"), tl.s.get("idle.dim"), tl.s.get("idle.lock"), tl.s.get("idle.screen_off"), tl.s.get("idle.suspend")) * 1.06
    // [name, seconds, outer]: when two events sit close, the earlier one's labels move out (time higher,
    // name lower), as in the mockup
    readonly property var ev: {
        const e = [["saver", tl.s.get("idle.screensaver")], ["dim", tl.s.get("idle.dim")], ["lock", tl.s.get("idle.lock")],
                   ["off", tl.s.get("idle.screen_off")], ["sleep", tl.s.get("idle.suspend")]].filter(x => x[1] > 0).map(x => [x[0], x[1], false])
        for (let i = 1; i < e.length; i++) if (Math.abs(e[i][1] - e[i - 1][1]) / maxT < 0.08 && !e[i - 1][2]) e[i - 1][2] = true
        return e
    }
    height: 96 * u
    Rectangle { y: 40 * tl.u; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.35) }
    Repeater {
        model: tl.ev
        Item {
            id: te
            required property var modelData
            required property int index
            readonly property real cx: tl.width * te.modelData[1] / tl.maxT
            // labels alternate above / below when two events sit close
            readonly property bool low: !!te.modelData[2]
            Rectangle { x: te.cx - width / 2; y: 40 * tl.u - height / 2; width: 12 * tl.u; height: width; radius: width / 2; color: te.modelData[0] === "lock" ? Theme.glow : Theme.night; border.width: 1; border.color: Theme.glow }
            Text { x: te.cx - width / 2; y: (te.low ? 4 : 14) * tl.u; text: tl.s.mins(te.modelData[1]); font.family: Theme.mono; font.pixelSize: 9.5 * tl.u; color: Theme.soft }
            Text { x: te.cx - width / 2; y: (te.low ? 66 : 52) * tl.u; text: te.modelData[0]; font.family: Theme.mono; font.pixelSize: 9.5 * tl.u; color: Theme.soft }
        }
    }
}
