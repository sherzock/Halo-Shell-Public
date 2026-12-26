// Weather (2026-12-14): the hub's weather detail — a page of the Today tab (hub/Today.qml) that the weather card
// opens (click, Enter or W). The user wanted "more info of the weather" behind the card.
//   header: orb, temperature, sky, place · updated; refresh / back
//   now: feels, humidity, wind + compass + gusts, UV, pressure, visibility, dew point, sunrise / sunset
//   next 24 h: the temperature as one lilac line over a faint fill, the chance of rain as bars under it,
//   a label every 3 h (no icons: HALO's language is type, lines and the orb)
//   7 days: day, sky, max / min, a bar of the day's range inside the week's, rain and UV
// Data from weather-backend.py ("now", "hourly", "week"). Keys live in Today.key(): Esc / W back, R refresh.
// Nothing moves here but the orb's breath (Ambient, already running for the hub).
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import "../common"

Item {
    id: w
    property var weather: null
    property var amb
    property bool busy: false
    signal back()
    signal refresh()
    function px(n) { return Theme.s(n) }

    readonly property var now: weather ? weather.now : null
    readonly property var hourly: weather && weather.hourly ? weather.hourly : []
    readonly property var week: weather && weather.week ? weather.week : []
    readonly property bool imperial: !!weather && weather.units === "f"
    readonly property string speed: imperial ? "mph" : "km/h"
    function updated() {
        if (!weather || !weather.updated) return ""
        const d = new Date(weather.updated * 1000)
        return "updated " + String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0")
    }
    function uvWord(u) { return u >= 8 ? "very high" : u >= 6 ? "high" : u >= 3 ? "moderate" : "low" }

    component Val: Text {
        font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: w.px(20)
        color: Theme.glow
    }
    component Meta: Text {
        font.family: Theme.mono; font.pixelSize: w.px(Theme.fsMeta)
        color: Theme.muted
        elide: Text.ElideRight
    }

    // ================= header =================
    Item {
        id: head
        width: parent.width; height: w.px(100)
        Orb {
            id: orb
            anchors.verticalCenter: parent.verticalCenter
            size: w.px(84); mid: 0.5; glowReach: 0.5; glowStrength: 0.55
            scale: 1 + 0.05 * (w.amb ? w.amb.wave(5) : 0)
        }
        Column {
            x: orb.width + w.px(28); anchors.verticalCenter: parent.verticalCenter
            spacing: w.px(6)
            Row {
                spacing: w.px(14)
                Display {
                    id: big
                    size: 72; trackingEm: -0.05
                    text: w.now ? w.now.temp + "°" : "—"
                }
                Serif {
                    anchors.baseline: big.baseline
                    italic: true; size: 30
                    text: w.now ? String(w.now.desc).toLowerCase() : "weather…"
                }
            }
            Label {
                caps: false
                text: !w.weather ? "no data yet" : [w.weather.loc, w.updated(),
                      "↑" + w.now.max + "° ↓" + w.now.min + "°"].filter(s => !!s).join("  ·  ")
            }
        }
        Row {
            anchors { right: parent.right; top: parent.top; topMargin: w.px(8) }
            spacing: w.px(6)
            Btn { text: w.busy ? "refreshing…" : "refresh  R"; enabled: !w.busy; onClicked: w.refresh() }
            Btn { text: "back  esc"; onClicked: w.back() }
        }
    }

    // ================= now =================
    Row {
        id: stats
        y: head.height + w.px(18)
        width: parent.width; height: w.px(62)
        readonly property var cells: !w.now ? [] : [
            { k: "FEELS", v: w.now.feels + "°", m: "dew " + w.now.dew + "°" },
            { k: "HUMIDITY", v: w.now.hum + "%", m: "clouds " + w.now.cloud + "%" },
            { k: "WIND", v: w.now.wind + " " + w.speed, m: (w.now.dir ? w.now.dir + " · " : "") + "gusts " + w.now.gust },
            { k: "UV", v: String(w.now.uv), m: w.uvWord(w.now.uv) + (w.week.length ? " · max " + w.week[0].uv : "") },
            { k: "PRESSURE", v: w.now.pressure + "", m: "hPa" },
            { k: "VISIBILITY", v: w.now.vis === null || w.now.vis === undefined ? "—" : w.now.vis + (w.imperial ? " mi" : " km"),
              m: "rain today " + w.now.rain + (w.imperial ? " in" : " mm") },
            { k: "SUN", v: w.weather.sun ? w.weather.sun.rise : "—", m: w.weather.sun ? "sets " + w.weather.sun.set : "" }
        ]
        Repeater {
            model: stats.cells
            Item {
                id: cell
                required property var modelData
                required property int index
                width: stats.width / Math.max(1, stats.cells.length); height: stats.height
                Rectangle { visible: cell.index > 0; width: 1; height: parent.height; color: Theme.hairline }
                Column {
                    x: cell.index > 0 ? w.px(14) : 0
                    width: parent.width - x - w.px(6)
                    spacing: w.px(5)
                    Label { text: cell.modelData.k }
                    Val { text: cell.modelData.v; width: parent.width; elide: Text.ElideRight }
                    Meta { text: cell.modelData.m; width: parent.width }
                }
            }
        }
    }

    // ================= next 24 h =================
    Item {
        id: hours
        y: stats.y + stats.height + w.px(26)
        width: parent.width; height: w.px(176)
        Label { id: hL; text: "NEXT 24 HOURS" }
        Row {
            anchors { right: parent.right; verticalCenter: hL.verticalCenter }
            spacing: w.px(8)
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: w.px(14); height: w.px(2); color: Theme.lilac }
            Label { text: "temperature" }
            Rectangle { anchors.verticalCenter: parent.verticalCenter; width: w.px(6); height: w.px(10); color: Qt.alpha(Theme.peri, 0.55) }
            Label { text: "chance of rain" }
        }

        Item {
            id: chart
            y: hL.height + w.px(14)
            width: parent.width; height: parent.height - y
            readonly property int n: w.hourly.length
            readonly property real step: n > 1 ? width / n : width
            // the line's band: temperatures between 26 px from the top and 52 px from the bottom
            readonly property real hi: w.px(26)
            readonly property real lo: height - w.px(52)
            readonly property real tMax: n ? Math.max(...w.hourly.map(h => h.temp)) : 1
            readonly property real tMin: n ? Math.min(...w.hourly.map(h => h.temp)) : 0
            function xAt(i) { return step * (i + 0.5) }
            function yAt(t) { return tMax === tMin ? (hi + lo) / 2 : lo - (t - tMin) / (tMax - tMin) * (lo - hi) }
            readonly property var pts: w.hourly.map((h, i) => Qt.point(xAt(i), yAt(h.temp)))

            // rain bars, from the bottom of the band down to the time labels
            Repeater {
                model: w.hourly
                Rectangle {
                    required property var modelData
                    required property int index
                    readonly property real full: w.px(30)
                    x: chart.xAt(index) - width / 2
                    y: chart.lo + w.px(10) + full - height
                    width: Math.max(2, chart.step * 0.42)
                    height: Math.max(1, full * modelData.rain / 100)
                    color: modelData.rain > 0 ? Qt.alpha(Theme.peri, 0.25 + 0.4 * modelData.rain / 100) : Theme.hairline
                }
            }
            Shape {
                anchors.fill: parent
                visible: chart.n > 1
                preferredRendererType: Shape.CurveRenderer
                ShapePath {   // the faint fill under the line
                    strokeWidth: 0; strokeColor: "transparent"
                    fillGradient: LinearGradient {
                        x1: 0; y1: chart.hi; x2: 0; y2: chart.lo
                        GradientStop { position: 0; color: Qt.alpha(Theme.peri2, 0.22) }
                        GradientStop { position: 1; color: Qt.alpha(Theme.peri2, 0) }
                    }
                    startX: chart.xAt(0); startY: chart.lo
                    PathPolyline { path: chart.pts }
                    PathLine { x: chart.xAt(chart.n - 1); y: chart.lo }
                    PathLine { x: chart.xAt(0); y: chart.lo }
                }
                ShapePath {
                    strokeColor: Theme.lilac; strokeWidth: w.px(2); fillColor: "transparent"
                    joinStyle: ShapePath.RoundJoin; capStyle: ShapePath.RoundCap
                    PathPolyline { path: chart.pts }
                }
            }
            // a dot and the numbers every 3 h (the first one is "now")
            Repeater {
                model: w.hourly
                Item {
                    id: hp
                    required property var modelData
                    required property int index
                    visible: index % 3 === 0
                    x: chart.xAt(index); y: 0
                    Rectangle {
                        x: -width / 2; y: chart.yAt(hp.modelData.temp) - height / 2
                        width: w.px(hp.index === 0 ? 9 : 6); height: width; radius: width / 2
                        color: hp.index === 0 ? Theme.glow : Theme.lilac
                    }
                    Text {
                        x: -width / 2; y: chart.yAt(hp.modelData.temp) - height - w.px(6)
                        text: hp.modelData.temp + "°"
                        font.family: Theme.mono; font.pixelSize: w.px(12)
                        font.weight: hp.index === 0 ? Font.Bold : Font.Normal
                        color: Theme.glow
                    }
                    Text {
                        x: -width / 2; y: chart.height - height
                        text: hp.index === 0 ? "now" : hp.modelData.h
                        font.family: Theme.mono; font.pixelSize: w.px(10.5)
                        color: hp.index === 0 ? Theme.glow : Theme.muted
                    }
                    Text {
                        x: -width / 2; y: chart.lo + w.px(10) + w.px(30) - height - w.px(2) - (hp.modelData.rain > 0 ? w.px(30) * hp.modelData.rain / 100 : 0)
                        visible: hp.modelData.rain >= 10
                        text: hp.modelData.rain + "%"
                        font.family: Theme.mono; font.pixelSize: w.px(10.5)
                        color: Theme.soft
                    }
                }
            }
        }
    }

    // ================= 7 days =================
    Item {
        id: days
        y: hours.y + hours.height + w.px(26)
        width: parent.width; height: parent.height - y
        Label { id: dL; text: "7 DAYS" }
        Row {
            id: dRow
            y: dL.height + w.px(12)
            width: parent.width
            readonly property real wMax: w.week.length ? Math.max(...w.week.map(d => d.max)) : 1
            readonly property real wMin: w.week.length ? Math.min(...w.week.map(d => d.min)) : 0
            Repeater {
                model: w.week
                Item {
                    id: day
                    required property var modelData
                    required property int index
                    width: dRow.width / Math.max(1, w.week.length); height: dCol.height
                    Rectangle { visible: day.index > 0; width: 1; height: parent.height; color: Theme.hairline }
                    Column {
                        id: dCol
                        x: day.index > 0 ? w.px(14) : 0
                        width: parent.width - x - w.px(10)
                        spacing: w.px(6)
                        Row {
                            spacing: w.px(6)
                            Text {
                                text: String(day.modelData.d).toUpperCase()
                                font.family: Theme.mono; font.pixelSize: w.px(11); font.weight: Font.Bold
                                font.letterSpacing: Theme.tracking(0.12, w.px(11))
                                color: day.index === 0 ? Theme.lilac : Theme.glow
                            }
                            Meta { text: day.modelData.day }
                        }
                        Serif {
                            width: parent.width; elide: Text.ElideRight
                            italic: true; size: 17
                            text: String(day.modelData.desc).toLowerCase() || "—"
                        }
                        Row {
                            spacing: w.px(8)
                            Val { id: dMax; text: day.modelData.max + "°" }
                            Text {
                                anchors.baseline: dMax.baseline
                                text: day.modelData.min + "°"
                                font.family: Theme.display; font.pixelSize: w.px(15)
                                color: Theme.muted
                            }
                        }
                        Item {   // the day's range inside the week's
                            width: parent.width; height: w.px(4)
                            Rectangle { width: parent.width; height: parent.height; color: Qt.alpha(Theme.glow, 0.1) }
                            Rectangle {
                                readonly property real span: Math.max(1, dRow.wMax - dRow.wMin)
                                x: parent.width * (day.modelData.min - dRow.wMin) / span
                                width: Math.max(w.px(4), parent.width * (day.modelData.max - day.modelData.min) / span)
                                height: parent.height
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0; color: Theme.peri }
                                    GradientStop { position: 1; color: Theme.glow }
                                }
                            }
                        }
                        Meta {
                            width: parent.width
                            text: "rain " + day.modelData.rain + "%" + (day.modelData.mm > 0 ? " · " + day.modelData.mm + (w.imperial ? " in" : " mm") : "")
                        }
                        Meta { width: parent.width; text: "uv " + day.modelData.uv + " · " + day.modelData.wind + " " + w.speed }
                    }
                }
            }
        }
    }
}
