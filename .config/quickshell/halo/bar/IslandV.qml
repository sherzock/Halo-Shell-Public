// IslandV (2026-12-03, was VIsland inside Bar.qml; 2026-11-30): the island on a side bar. It stands up instead of
// lying turned: the same black capsule, its faces stacked — the time as hours over minutes (display face), then
// the day over the month; volume / mic / brightness as an upright level filling from the bottom; REC and the timer
// with their time; the charger with its bolt. Only long words (a track, a mode's title) run turned inside the
// capsule (VWords, a quarter the bar's way: `turn`). Same state, hover and clicks as Island.qml.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import "../common"

Item {
    id: vis
    required property QtObject st      // BarState
    property real islandH: Theme.s(Theme.islandHeight)
    property real turn: 90               // -90 on a left bar
    component VT: Text {   // a line of the upright island, centred
        property real size: 9
        property bool big: false
        property bool bright: false
        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
        horizontalAlignment: Text.AlignHCenter
        font.family: big ? Theme.display : Theme.mono
        font.weight: big ? Font.ExtraBold : Font.Normal
        font.pixelSize: Theme.s(big ? 15 : size)
        font.letterSpacing: big ? Theme.tracking(-0.02, Theme.s(15)) : 0
        color: big || bright ? Theme.darkGlow : Theme.darkSoft
    }
    component VFace: Column {
        anchors.centerIn: parent
        spacing: Theme.s(4)
    }
    component VWords: Item {   // long words, turned a quarter (the bar's way), inside the capsule
        id: vw
        property string text: ""
        property bool bright: false
        property bool bold: false
        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
        implicitWidth: vwT.height; implicitHeight: vwT.width
        Text {
            id: vwT
            anchors.centerIn: parent
            rotation: vis.turn
            text: vw.text
            width: Math.min(implicitWidth, Theme.s(170)); elide: Text.ElideRight
            textFormat: Text.PlainText; maximumLineCount: 1
            font.family: Theme.mono; font.pixelSize: Theme.s(Theme.fsMeta)
            font.weight: vw.bold ? Font.Bold : Font.Normal
            color: vw.bright ? Theme.darkGlow : Theme.darkSoft
        }
    }
    readonly property string mode: vis.st.islandMode
    readonly property Item face: mode === "music" ? vMusic : mode === "level" ? vLevel : mode === "charge" ? vCharge
                               : mode === "mode" ? vMode : mode === "rec" ? vRec : mode === "timer" ? vTimer
                               : mode === "lofi" ? vLofi : vClock
    readonly property bool alarm: mode === "rec" || (mode === "mode" && !!vis.st.flashData.alarm)
    readonly property var months: ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
    width: vis.islandH
    height: Math.max(Theme.s(90), face.implicitHeight + Theme.s(30))
    Behavior on height { NumberAnimation { duration: Theme.durIsland; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeIsland } }
    onFaceChanged: { vcontent.opacity = 0; venter.restart() }
    NumberAnimation { id: venter; target: vcontent; property: "opacity"; to: 1; duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }

    RectangularShadow { anchors.fill: vpill; radius: vpill.radius; blur: Theme.s(22); color: Qt.alpha(Theme.peri, vis.alarm ? 0 : 0.3) }
    Shape {   // the outline as a path, as the island's (even stroke at fractional scales)
        z: 1
        anchors.fill: vpill
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "transparent"; strokeWidth: 1
            strokeColor: vis.alarm ? Qt.alpha(Theme.alarm, 0.7) : Qt.alpha(Theme.darkGlow, 0.3)
            PathRectangle { x: 0.5; y: 0.5; width: vpill.width - 1; height: vpill.height - 1; radius: (vpill.width - 1) / 2 }
        }
    }
    Rectangle {
        id: vpill
        anchors.fill: parent
        radius: width / 2
        color: Theme.black     // always black, also on paper (mockup 06)
        clip: true
        Item {
            id: vcontent
            anchors.fill: parent
            VFace {
                id: vClock
                visible: vis.face === vClock
                readonly property var hm: Sys.hm(vis.st.clock.date).split(":")
                VT { big: true; text: vClock.hm[0] || "" }
                VT { big: true; text: vClock.hm[1] || ""; topPadding: -Theme.s(5) }
                VT { text: Sys.ampm(vis.st.clock.date); size: 8; bright: true; visible: text !== "" }
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: Theme.s(10); height: 1; color: Qt.alpha(Theme.darkGlow, 0.3) }
                VT { text: String(vis.st.clock.date.getDate()).padStart(2, "0"); size: 10; bright: true }
                VT { text: vis.months[vis.st.clock.date.getMonth()]; size: 8 }
            }
            VFace {
                id: vMusic
                visible: vis.face === vMusic
                spacing: Theme.s(8)
                Orb { anchors.horizontalCenter: parent.horizontalCenter; size: Theme.s(14); glowReach: 0.5; variant: "peri" }
                VWords { bright: true; text: vis.st.player ? (vis.st.player.isPlaying ? "" : "❚❚  ") + Sys.oneLine(vis.st.player.trackTitle) : "" }
            }
            VFace {
                id: vLevel
                visible: vis.face === vLevel
                spacing: Theme.s(6)
                readonly property var d: vis.st.flashData
                VT { bright: true; size: 8; text: ({ volume: "VOL", mic: "MIC", brightness: "BRI" })[vLevel.d.kind] || "" }
                Rectangle {   // fills from the bottom
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Theme.s(4); height: Theme.s(64)
                    color: Qt.alpha(Theme.darkGlow, 0.18)
                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: parent.height * Math.max(0, Math.min(1, (vLevel.d.value || 0) / 100))
                        Behavior on height { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.darkGlow }
                            GradientStop { position: 1; color: Theme.peri }
                        }
                    }
                }
                VT { size: 9; text: vLevel.d.label || ""; color: vLevel.d.muted ? Theme.alarmSoft : Theme.darkSoft }
            }
            VFace {
                id: vCharge
                visible: vis.face === vCharge
                Shape {   // bolt (mockup svg 10×14)
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Theme.s(10); height: Theme.s(14)
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        scale: Qt.size(Theme.scale, Theme.scale)
                        strokeWidth: -1; strokeColor: "transparent"
                        fillColor: vis.st.plugged ? Theme.lilac : Theme.darkMuted
                        PathSvg { path: "M6 0L0 8h4l-1 6l7-9H6z" }
                    }
                }
                VT { bright: true; size: 10; text: vis.st.battPct + "%" }
                VT { size: 8; text: vis.st.plugged ? "AC" : "BAT" }
            }
            VFace {
                id: vMode
                visible: vis.face === vMode
                spacing: Theme.s(8)
                Rectangle {
                    visible: !!vis.st.flashData.alarm
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Theme.s(8); height: width; radius: width / 2
                    color: Theme.alarm
                }
                VWords { bright: true; bold: true; text: vis.st.flashData.title || "" }
            }
            VFace {
                id: vRec
                visible: vis.face === vRec
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Theme.s(9); height: width; radius: width / 2
                    color: Theme.alarm
                    opacity: vis.st.pulse.on ? 1 : 0.25
                    Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutSine } }
                }
                VT { bright: true; size: 9; text: "REC" }
                VT { size: 8.5; text: Sys.mmss(vis.st.recStart > 0 ? vis.st.nowS - vis.st.recStart : 12) }
            }
            VFace {
                id: vTimer
                visible: vis.face === vTimer
                readonly property real total: vis.st.timerState ? vis.st.timerState.total || 1 : 1500
                readonly property real remain: vis.st.timerState ? vis.st.timerLeft : 1453
                Shape {   // ring that drains
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Theme.s(16); height: width
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Qt.alpha(Theme.darkGlow, 0.25); strokeWidth: Theme.stroke(1.5); fillColor: "transparent"
                        PathAngleArc { centerX: Theme.s(8); centerY: Theme.s(8); radiusX: Theme.s(6.5); radiusY: Theme.s(6.5); startAngle: 0; sweepAngle: 360 }
                    }
                    ShapePath {
                        strokeColor: Theme.lilac; strokeWidth: Theme.stroke(1.5); fillColor: "transparent"; capStyle: ShapePath.FlatCap
                        PathAngleArc {
                            centerX: Theme.s(8); centerY: Theme.s(8); radiusX: Theme.s(6.5); radiusY: Theme.s(6.5)
                            startAngle: -90; sweepAngle: 360 * Math.max(0, Math.min(1, vTimer.remain / vTimer.total))
                        }
                    }
                }
                VT { bright: true; size: 8.5; font.weight: Font.Bold; text: Sys.mmss(vTimer.remain) }
                VT { size: 8; visible: !!vis.st.timerState && vis.st.timerState.paused !== null && vis.st.timerState.paused !== undefined; text: "❚❚" }
            }
            VFace {
                id: vLofi
                visible: vis.face === vLofi
                spacing: Theme.s(8)
                Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: Theme.s(8); height: width; radius: width / 2; color: Theme.warm }
                VWords { bright: true; text: vis.st.lofiRadio ? "LOFI RADIO" : "LOFI" }
            }
        }
    }
    HoverHandler { onHoveredChanged: vis.st.islandHovered = hovered }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: vis.mode === "music" ? vis.st.openMusic() : Sys.script("calendar-menu.sh")
        onWheel: (w) => Sys.sh("pactl set-sink-volume @DEFAULT_SINK@ " + (w.angleDelta.y > 0 ? "+5%" : "-5%"))
    }
}
