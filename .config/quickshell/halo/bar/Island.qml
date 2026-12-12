// Island (2026-12-03, was an inline component of Bar.qml): the black capsule in the middle of a top / bottom bar.
// One face at a time (clock, music, level, charge, mode, rec, timer, lofi), picked by st.islandMode (BarState);
// its width glides to the face (.55 s overshoot), a new face enters from +4 px. Hover keeps a flash open; click
// = the music panel on a music face (a plugin that handles island-music), the calendar otherwise; scroll = volume.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland
import Quickshell.Services.UPower
import "../common"

Item {
    id: isl
    required property QtObject st      // BarState
    property real islandH: Theme.s(Theme.islandHeight)
// island faces: only one visible; each is a Row centred in the pill
    component Face: Row {
        anchors.horizontalCenter: parent ? parent.horizontalCenter : undefined
        height: parent ? parent.height : 0
        spacing: Theme.s(10)
    }
    component IT: Text {   // island text: soft mono on black (the island stays black on paper too)
        property real size: Theme.fsMeta
        property bool bright: false
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        font.family: Theme.mono; font.pixelSize: Theme.s(size)
        color: bright ? Theme.darkGlow : Theme.darkSoft
        elide: Text.ElideRight
        textFormat: Text.PlainText; maximumLineCount: 1   // a title is never markup, never two lines
    }
    readonly property string mode: isl.st.islandMode
    readonly property Item face: mode === "music" ? musicF : mode === "level" ? levelF : mode === "charge" ? chargeF
                               : mode === "mode" ? modeF : mode === "rec" ? recF : mode === "timer" ? timerF
                               : mode === "lofi" ? lofiF : clockF
    height: isl.islandH
    width: Math.max(Theme.s(160), face.implicitWidth + Theme.s(36))
    Behavior on width { NumberAnimation { duration: Theme.durIsland; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeIsland } }

    // entrance of a new face: from +4 px and transparent (isl-in .45 s)
    onFaceChanged: { content.opacity = 0; content.y = Theme.s(4); enter.restart() }
    ParallelAnimation {
        id: enter
        NumberAnimation { target: content; property: "opacity"; to: 1; duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
        NumberAnimation { target: content; property: "y"; to: 0; duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
    }

    RectangularShadow {
        anchors.fill: pill
        radius: pill.radius
        blur: Theme.s(22)
        color: Qt.alpha(Theme.peri, isl.mode === "rec" || (isl.mode === "mode" && isl.st.flashData.alarm) ? 0 : 0.3)
    }
    // the outline as a vector path (2026-11-25): Rectangle's border at the 1.25 output scale fell between
    // device pixels on the straight runs (dimmer, spread over two rows) but not on the round ends, which
    // looked brighter. The curve renderer antialiases the whole stroke the same way.
    Shape {
        z: 1
        anchors.fill: pill
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: "transparent"
            strokeWidth: 1
            strokeColor: isl.mode === "rec" || (isl.mode === "mode" && isl.st.flashData.alarm) ? Qt.alpha(Theme.alarm, 0.7) : Qt.alpha(Theme.darkGlow, 0.3)
            PathRectangle { x: 0.5; y: 0.5; width: pill.width - 1; height: pill.height - 1; radius: (pill.height - 1) / 2 }
        }
    }
    Rectangle {
        id: pill
        anchors.fill: parent
        radius: height / 2
        color: Theme.black     // the island is always black, also on paper (mockup 06)
        clip: true
        Item {
            id: content
            width: parent.width; height: parent.height
            Face {
                id: clockF
                visible: isl.face === clockF
                // time, am/pm and date on ONE baseline (2026-11-25: centring each box left the mono date
                // lower than the display-face time)
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.s(4)
                    Text {
                        id: hmT
                        anchors.verticalCenter: parent.verticalCenter
                        text: Sys.hm(isl.st.clock.date)
                        font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: Theme.s(15)
                        font.letterSpacing: Theme.tracking(-0.02, Theme.s(15))
                        color: Theme.darkGlow
                    }
                    IT { anchors.verticalCenter: undefined; anchors.baseline: hmT.baseline; text: Sys.ampm(isl.st.clock.date); size: 10; bright: true; font.weight: Font.Medium; visible: text !== "" }
                    Item { width: Theme.s(6); height: 1 }
                    IT { anchors.verticalCenter: undefined; anchors.baseline: hmT.baseline; text: Sys.isoDate(isl.st.clock.date) }
                }
            }
            Face {
                id: musicF
                visible: isl.face === musicF
                Orb { size: Theme.s(16); anchors.verticalCenter: parent.verticalCenter; glowReach: 0.5; variant: "peri" }
                IT {
                    bright: true
                    text: isl.st.player ? (isl.st.player.isPlaying ? "" : "❚❚  ") + Sys.oneLine(isl.st.player.trackTitle) : ""
                    width: Math.min(implicitWidth, Theme.s(200))
                }
                IT { text: isl.st.player ? Sys.oneLine(isl.st.player.trackArtist) : ""; width: Math.min(implicitWidth, Theme.s(120)) }
            }
            Face {
                id: levelF
                visible: isl.face === levelF
                readonly property var d: isl.st.flashData
                IT { bright: true; text: ({ volume: "VOL", mic: "MIC", brightness: "BRI" })[levelF.d.kind] || "" }
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.s(120); height: Theme.s(4)
                    color: Qt.alpha(Theme.darkGlow, 0.18)
                    Rectangle {
                        height: parent.height
                        width: parent.width * Math.max(0, Math.min(1, (levelF.d.value || 0) / 100))
                        Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Theme.peri }
                            GradientStop { position: 1; color: Theme.darkGlow }
                        }
                    }
                }
                IT { text: levelF.d.label || ""; color: levelF.d.muted ? Theme.alarmSoft : Theme.darkSoft }
            }
            Face {
                id: chargeF
                visible: isl.face === chargeF
                readonly property var mon: Hyprland.focusedMonitor
                Shape {   // bolt (mockup svg 10×14)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.s(10); height: Theme.s(14)
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        scale: Qt.size(Theme.scale, Theme.scale)
                        strokeWidth: -1; strokeColor: "transparent"
                        fillColor: isl.st.plugged ? Theme.lilac : Theme.darkMuted
                        PathSvg { path: "M6 0L0 8h4l-1 6l7-9H6z" }
                    }
                }
                IT { bright: true; text: isl.st.battPct + "%" }
                IT {
                    readonly property var hz: chargeF.mon && chargeF.mon.lastIpcObject ? Math.round(chargeF.mon.lastIpcObject.refreshRate || 0) : 0
                    text: (isl.st.plugged ? "AC" : "battery") + (hz ? " · " + hz + " Hz" : "")
                          + " · " + (["power-saver", "balanced", "performance"][PowerProfiles.profile] || "")
                }
            }
            Face {
                id: modeF
                visible: isl.face === modeF
                Rectangle {
                    visible: !!isl.st.flashData.alarm
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.s(8); height: width; radius: width / 2
                    color: Theme.alarm
                }
                IT { bright: true; text: isl.st.flashData.title || ""; font.weight: Font.Bold }
                IT { text: isl.st.flashData.sub || ""; width: Math.min(implicitWidth, Theme.s(260)) }
            }
            Face {
                id: recF
                visible: isl.face === recF
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.s(9); height: width; radius: width / 2
                    color: Theme.alarm
                    opacity: isl.st.pulse.on ? 1 : 0.25
                    Behavior on opacity { NumberAnimation { duration: 700; easing.type: Easing.InOutSine } }
                }
                IT { bright: true; text: "REC" }
                IT { text: Sys.mmss(isl.st.recStart > 0 ? isl.st.nowS - isl.st.recStart : 12) + (isl.st.recRegion ? " · region" : " · screen") }
            }
            Face {
                id: timerF
                visible: isl.face === timerF
                readonly property real total: isl.st.timerState ? isl.st.timerState.total || 1 : 1500
                readonly property real remain: isl.st.timerState ? isl.st.timerLeft : 1453
                Shape {   // ring that drains
                    anchors.verticalCenter: parent.verticalCenter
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
                            startAngle: -90; sweepAngle: 360 * Math.max(0, Math.min(1, timerF.remain / timerF.total))
                        }
                    }
                }
                IT { bright: true; text: (isl.st.timerState && isl.st.timerState.label ? isl.st.timerState.label : "TIMER").toUpperCase() }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Sys.mmss(timerF.remain) + (isl.st.timerState && isl.st.timerState.paused !== null && isl.st.timerState.paused !== undefined ? " ❚❚" : "")
                    font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: Theme.s(14)
                    color: Theme.darkGlow
                }
            }
            Face {
                id: lofiF
                visible: isl.face === lofiF
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.s(8); height: width; radius: width / 2
                    color: Theme.warm
                }
                IT { bright: true; text: isl.st.lofiRadio ? "LOFI RADIO" : "LOFI" }
                IT { text: "focus · warm light" }
            }
        }
    }
    HoverHandler { onHoveredChanged: isl.st.islandHovered = hovered }
    MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: isl.mode === "music" ? isl.st.openMusic() : Sys.script("calendar-menu.sh")
        onWheel: (w) => Sys.sh("pactl set-sink-volume @DEFAULT_SINK@ " + (w.angleDelta.y > 0 ? "+5%" : "-5%"))
    }
}
