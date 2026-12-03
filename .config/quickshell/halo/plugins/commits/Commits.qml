// [03] COMMITS, the "commits" plugin (2026-12-03: was a widget of desktop/Desktop.qml). 12 (or 6, setting
// "months") months of your commits in every local repo (halo/backends/git-backend.py contrib, read every 10 min
// while the desktop shows), levels by quartiles of your own busy days; today framed; the weeks light up left →
// right (22 ms apart) each time the desktop shows (halo.gen). Placed by plugin.json (mockup px 900, 660).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell.Io
import "../../common"

Item {
    id: commits
    property var halo
    readonly property var cfg: halo ? halo.cfg : ({})
    function px(v) { return halo ? halo.s(v) : v }
    readonly property int nWeeks: Number(cfg.months) === 6 ? 27 : 53
    width: px(476); height: px(110)
    visible: Object.keys(contrib).length > 0
    readonly property var monthNames: ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    property var contrib: ({})
    property date now: new Date()
    Proc { part: "commits";
        id: contribProc
        command: ["python3", Sys.backends + "/git-backend.py", "contrib"]
        stdout: StdioCollector { onStreamFinished: { try { commits.contrib = JSON.parse(text).days || {} } catch (e) { contribProc.bad(e, text) } } }
    }
    Timer { interval: 600000; repeat: true; running: !!commits.halo && commits.halo.shown; triggeredOnStart: true
            onTriggered: { commits.now = new Date(); contribProc.running = true } }

    readonly property date today: new Date(now.getFullYear(), now.getMonth(), now.getDate())
    readonly property int dow: (today.getDay() + 6) % 7
    readonly property var weeks: {
        const mon = new Date(today); mon.setDate(today.getDate() - dow)
        const days = contrib, last = nWeeks - 1
        const busy = Object.values(days).filter(n => n > 0).sort((a, b) => a - b)
        const q = f => busy.length ? busy[Math.min(busy.length - 1, Math.floor(busy.length * f))] : 1
        const q1 = q(0.25), q2 = q(0.5), q3 = q(0.75)
        const out = []
        let total = 0, lastM = -1
        const months = []
        for (let c = 0; c < nWeeks; c++) {
            const start = new Date(mon); start.setDate(mon.getDate() - (last - c) * 7)
            if (start.getMonth() !== lastM && c < last - 1) { months.push({ c: c, m: start.getMonth() }); lastM = start.getMonth() }
            const col = []
            for (let r = 0; r < 7; r++) {
                const d = new Date(start); d.setDate(start.getDate() + r)
                const n = days[Sys.isoDate(d).replace(/\./g, "-")] || 0
                total += n
                col.push({ lvl: c === last && r > dow ? -1 : n === 0 ? 0 : n <= q1 ? 1 : n <= q2 ? 2 : n <= q3 ? 3 : 4, today: c === last && r === dow })
            }
            out.push(col)
        }
        return { cols: out, total: total, months: months.filter((m, i, a) => i === 0 || m.c - a[i - 1].c > 2) }
    }
    readonly property var colors: [Qt.alpha(Theme.glow, 0.08), Qt.lighter(Theme.haze, 1.25), Theme.peri, Theme.peri2, Theme.darkGlow]
    Label { size: 10.5 * (commits.halo ? commits.halo.u : 1) / Theme.scale; trackingEm: 0.1
            text: "[03] COMMITS · " + (commits.nWeeks === 27 ? 6 : 12) + " MONTHS · ALL LOCAL REPOS" }
    Label { anchors.right: parent.right; size: 10.5 * (commits.halo ? commits.halo.u : 1) / Theme.scale; caps: false; color: Theme.glow
            text: commits.weeks.total.toLocaleString(Qt.locale("en_US"), "f", 0) + " commits" }
    Item {
        y: commits.px(24); width: parent.width; height: commits.px(14)
        Repeater {
            model: commits.weeks.months
            Text {
                required property var modelData
                x: modelData.c * commits.px(9)
                text: commits.monthNames[modelData.m]
                font.family: Theme.mono; font.pixelSize: commits.px(9); color: Theme.muted
            }
        }
    }
    Row {
        y: commits.px(38)
        spacing: commits.px(2)
        Repeater {
            model: commits.weeks.cols
            Column {
                id: wcol
                required property var modelData
                required property int index
                spacing: commits.px(2)
                // cellin: the weeks light up left → right (22 ms apart)
                opacity: 0
                transform: Translate { id: cShift }
                // halo arrives after the item is made: until then there is no gen to follow
                Connections { target: commits.halo; ignoreUnknownSignals: true; function onGenChanged() { cIn.restart() } }
                Component.onCompleted: cIn.restart()
                SequentialAnimation {
                    id: cIn
                    ScriptAction { script: { wcol.opacity = 0; cShift.y = -commits.px(4) } }
                    PauseAnimation { duration: 250 + wcol.index * 22 }
                    ParallelAnimation {
                        NumberAnimation { target: wcol; property: "opacity"; to: 1; duration: 500; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                        NumberAnimation { target: cShift; property: "y"; to: 0; duration: 500; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
                    }
                }
                Repeater {
                    model: wcol.modelData
                    Rectangle {
                        required property var modelData
                        width: commits.px(7); height: width
                        color: modelData.lvl < 0 ? "transparent" : commits.colors[modelData.lvl]
                        border.width: modelData.today ? Theme.stroke(1) : 0
                        border.color: modelData.today ? Theme.glow : "transparent"
                        Rectangle {   // today: a frame 1.5 px out, as the mockup's double box-shadow
                            visible: parent.modelData.today
                            anchors.centerIn: parent
                            width: parent.width + commits.px(5); height: width
                            color: "transparent"; border.width: Theme.stroke(1); border.color: Theme.glow
                        }
                        Glow { visible: parent.modelData.lvl === 4; anchors.centerIn: parent; width: parent.width * 2.6; color: Theme.lilac; strength: 0.35; falloff: 1 }
                    }
                }
            }
        }
    }
}
