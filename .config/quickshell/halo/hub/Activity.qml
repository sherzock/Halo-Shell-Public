// Activity (2026-12-20, the user asked for it): hub tab — screen time from activity/Activity.qml (Shared.usage:
// seconds per window class per day, counted only while you aren't idle).
//   Left: the chosen day's total, the last 7 days as bars, and the games of those 7 days.
//   Right: the chosen day's apps, most used first.
// Keys: ← / → (h / l) another of the last 7 days. Click a bar too.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../common"

FocusScope {
    id: v
    property var hub
    property var amb
    function px(n) { return Theme.s(n) }

    // the last 7 days, oldest first; sel = the chosen one (6 = today)
    property int sel: 6
    readonly property var days: {
        const out = [], now = new Date()
        for (let i = 6; i >= 0; i--) {
            const d = new Date(now.getFullYear(), now.getMonth(), now.getDate() - i)
            const key = Qt.formatDate(d, "yyyy-MM-dd"), apps = Shared.usage[key] || {}
            let total = 0
            for (const c in apps) total += apps[c]
            out.push({ key: key, date: d, apps: apps, total: total })
        }
        return out
    }
    readonly property var day: days[sel]
    readonly property real maxTotal: Math.max(3600, ...days.map(d => d.total))
    readonly property var apps: Object.keys(day.apps).map(c => ({ cls: c, secs: day.apps[c] }))
                                      .sort((a, b) => b.secs - a.secs).slice(0, 9)
    readonly property var games: {
        const t = {}
        for (const d of days) for (const c in d.apps) if (Shared.games[c]) t[c] = (t[c] || 0) + d.apps[c]
        return Object.keys(t).map(c => ({ cls: c, secs: t[c] })).sort((a, b) => b.secs - a.secs).slice(0, 4)
    }

    function fmt(s) {
        const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60)
        return h ? h + " h" + (m ? " " + m + " min" : "") : m ? m + " min" : s > 0 ? "< 1 min" : "0 min"
    }
    function name(c) {
        if (Shared.games[c] && Shared.games[c].name) return Shared.games[c].name
        const e = DesktopEntries.heuristicLookup(c)
        return e && e.name ? e.name : c
    }
    function dayName(i) {
        return i === 6 ? "today" : i === 5 ? "yesterday" : Qt.formatDate(days[i].date, "dddd").toLowerCase()
    }
    function opened() { sel = 6 }   // the hub calls it when the tab shows: back to today
    function key(e) {
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return false
        if (e.key === Qt.Key_Left || e.key === Qt.Key_H) sel = Math.max(0, sel - 1)
        else if (e.key === Qt.Key_Right || e.key === Qt.Key_L) sel = Math.min(6, sel + 1)
        else return false
        return true
    }

    // ================= left =================
    Column {
        id: leftCol
        x: v.px(26); y: v.px(24)
        width: parent.width - x - v.px(26) - v.px(360) - v.px(26)
        spacing: v.px(14)

        Label { text: "SCREEN TIME · " + v.dayName(v.sel) }
        Display { size: 54; lineHeight: 1; text: v.fmt(v.day.total) }
        Text {
            readonly property real avg: v.days.reduce((a, d) => a + d.total, 0) / Math.max(1, v.days.filter(d => d.total > 0).length)
            text: v.day.total || avg ? "7-day average " + v.fmt(avg) + (v.sel > 0 ? " · the day before " + v.fmt(v.days[v.sel - 1].total) : "")
                                     : "counted while you use the computer — nothing yet"
            font.family: Theme.mono; font.pixelSize: v.px(11); color: Theme.muted
        }

        // the week
        Row {
            id: week
            width: parent.width; height: v.px(250)
            spacing: v.px(10)
            Repeater {
                model: v.days
                Item {
                    id: col
                    required property var modelData
                    required property int index
                    readonly property bool on: v.sel === index
                    width: (week.width - 6 * week.spacing) / 7; height: week.height
                    Text {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: bar.top; bottomMargin: v.px(6) }
                        text: col.modelData.total ? v.fmt(col.modelData.total).replace(" min", "m").replace(" h", "h") : ""
                        font.family: Theme.mono; font.pixelSize: v.px(10); color: col.on ? Theme.glow : Theme.muted
                    }
                    Rectangle {
                        id: bar
                        anchors { bottom: lab.top; bottomMargin: v.px(8); horizontalCenter: parent.horizontalCenter }
                        width: parent.width * 0.62
                        height: Math.max(v.px(2), (week.height - v.px(52)) * col.modelData.total / v.maxTotal)
                        Behavior on height { NumberAnimation { duration: Sys.still ? 0 : Theme.durGlide; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
                        color: Qt.alpha(Theme.peri2, col.on ? 0 : bma.containsMouse ? 0.5 : 0.3)
                        gradient: col.on ? onGrad : null
                        Gradient { id: onGrad; GradientStop { position: 0; color: Theme.glow } GradientStop { position: 1; color: Theme.peri } }
                    }
                    Text {
                        id: lab
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                        text: col.index === 6 ? "today" : Qt.formatDate(col.modelData.date, "ddd d").toLowerCase()
                        font.family: Theme.mono; font.pixelSize: v.px(10.5); color: col.on ? (Theme.light ? Theme.glow : Theme.white) : Theme.muted
                    }
                    MouseArea { id: bma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: v.sel = col.index }
                }
            }
        }

        // games of the week
        Column {
            width: parent.width
            spacing: v.px(6)
            visible: v.games.length > 0
            Label { text: "GAMES · 7 DAYS" }
            Repeater {
                model: v.games
                Item {
                    id: gr
                    required property var modelData
                    width: leftCol.width; height: v.px(24)
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - gt.width - v.px(12); elide: Text.ElideRight
                        text: v.name(gr.modelData.cls)
                        font.family: Theme.mono; font.pixelSize: v.px(12); color: Theme.light ? Theme.glow : Theme.white
                    }
                    Text {
                        id: gt
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: v.fmt(gr.modelData.secs)
                        font.family: Theme.mono; font.pixelSize: v.px(12); color: Theme.soft2
                    }
                }
            }
        }
    }

    // ================= right: the day's apps =================
    Item {
        id: appCol
        x: parent.width - v.px(26) - width; y: v.px(24)
        width: v.px(360); height: parent.height - y - v.px(24)
        Label { text: "APPS · " + v.dayName(v.sel) }
        Label { anchors.right: parent.right; text: "← → day" }
        Text {
            y: v.px(34)
            visible: !v.apps.length
            text: "no screen time this day"
            font.family: Theme.mono; font.pixelSize: v.px(11); color: Theme.muted
        }
        Column {
            y: v.px(30)
            width: parent.width
            spacing: v.px(4)
            Repeater {
                model: v.apps
                Item {
                    id: ar
                    required property var modelData
                    width: appCol.width; height: v.px(46)
                    Text {
                        y: v.px(8)
                        width: parent.width - at.width - v.px(12); elide: Text.ElideRight
                        text: v.name(ar.modelData.cls)
                        font.family: Theme.mono; font.pixelSize: v.px(12.5); color: Theme.light ? Theme.glow : Theme.white
                    }
                    Text {
                        id: at
                        anchors.right: parent.right; y: v.px(8)
                        text: v.fmt(ar.modelData.secs)
                        font.family: Theme.mono; font.pixelSize: v.px(12); color: Theme.soft2
                    }
                    Rectangle {   // the track, and the share of the busiest app
                        y: v.px(32); width: parent.width; height: v.px(2)
                        color: Qt.alpha(Theme.glow, 0.12)
                        Rectangle {
                            height: parent.height
                            width: parent.width * ar.modelData.secs / Math.max(1, v.apps[0].secs)
                            Behavior on width { NumberAnimation { duration: Sys.still ? 0 : Theme.durGlide; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
                            color: Theme.lilac
                        }
                    }
                }
            }
        }
    }
}
