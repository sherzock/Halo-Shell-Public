// Today (2026-11-24): hub tab 01 (mockup 04). Ported from the old calendar-menu/View.qml:
//   calendar of the month with a dot on days that have events; the agenda of the chosen day; "18:30 Title"
//   + Enter adds a local event to it (agenda-backend.py add; .ics events are read only, local ones get ×);
//   weather (weather-backend.py, Open-Meteo, 20 min cache; click or W refreshes); timer / pomodoro
//   (timer.sh — keeps running with the hub closed, the bar island shows it); quick access (DND, night
//   light, game mode, power profile); system usage with settings · btop.
// Keys: ←/→ a day, ↑/↓ a week (the month follows), PgUp/PgDn a month, Home today, A or Enter → the add
// field (Esc leaves it), P start/pause the timer, W weather. Tab walks every control.
// The weather orb breathes (5 s, Ambient at 30 fps), nothing else moves.
// 2026-12-14 (the user: more times for the timer, more weather behind the card):
//   the weather card opens a detail page (hub/Weather.qml) over the whole tab — click, Enter or W; Esc / W back,
//   R refreshes. Reset to the calendar each time the hub opens.
//   TIMER takes any length from 1 min to 3 h: chips 5 · 10 · 15 · 30 · 60 and − / + (1 min steps under 10 min,
//   5 under an hour, 15 above; the mouse wheel on the ring too; keys - / +, T picks the timer). While a plain
//   timer runs, − / + take or add time to it (timer.sh add). The length lives on the hub, so it outlasts the tab.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import "../common"
import "../common/Logic.js" as Logic

FocusScope {
    id: v
    property var hub
    property var amb
    function px(n) { return Theme.s(n) }
    component Link: Text {
        id: lk
        signal clicked()
        font.family: Theme.mono; font.pixelSize: Theme.t(10.5)
        font.letterSpacing: Theme.tracking(0.12, Theme.s(10.5))
        color: lkma.containsMouse ? Theme.glow : Theme.muted
        MouseArea { id: lkma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: lk.clicked() }
    }

    // ---------- dates ----------
    readonly property var monthNames: ["January", "February", "March", "April", "May", "June", "July", "August",
                                       "September", "October", "November", "December"]
    readonly property var dayNames: ["SUNDAY", "MONDAY", "TUESDAY", "WEDNESDAY", "THURSDAY", "FRIDAY", "SATURDAY"]
    property date today: new Date()
    property date sel: new Date()
    property int viewY: sel.getFullYear()
    property int viewM: sel.getMonth()
    function iso(d) { return Sys.isoDate(d).replace(/\./g, "-") }
    function same(a, b) { return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate() }
    function pick(d) { sel = d; viewY = d.getFullYear(); viewM = d.getMonth() }
    function moveDays(n) { const d = new Date(sel); d.setDate(d.getDate() + n); pick(d) }
    function moveMonth(n) {
        const d = new Date(viewY, viewM + n, 1)
        viewY = d.getFullYear(); viewM = d.getMonth()
        sel = new Date(viewY, viewM, Math.min(sel.getDate(), new Date(viewY, viewM + 1, 0).getDate()))
    }
    function goToday() { today = new Date(); pick(today) }
    readonly property var cells: {
        const first = new Date(viewY, viewM, 1)
        const lead = (first.getDay() + 6) % 7                 // weeks start on Monday
        const out = []
        for (let i = 0; i < 42; i++) out.push(new Date(viewY, viewM, 1 - lead + i))
        return out
    }
    readonly property string monthKey: viewY + "-" + String(viewM + 1).padStart(2, "0")
    onMonthKeyChanged: loadAgenda()
    // midnight: today moves on
    Timer { interval: 60000; repeat: true; running: v.visible; onTriggered: { const n = new Date(); if (!v.same(n, v.today)) v.today = n } }

    // ---------- agenda ----------
    property var days: ({})
    function loadAgenda() { agendaProc.command = ["python3", Sys.backends + "/agenda-backend.py", "month", monthKey]; agendaProc.running = true }
    Proc { part: "hub";
        id: agendaProc
        stdout: StdioCollector { onStreamFinished: { try { v.days = JSON.parse(text).days || {} } catch (e) { agendaProc.bad(e, text) } } }
    }
    readonly property var events: (days[iso(sel)] || []).slice().sort((a, b) => (a.time || "").localeCompare(b.time || ""))
    function addEvent(t) {
        t = t.trim()
        if (!t) return
        Quickshell.execDetached(["sh", "-c", 'python3 "$1" add "$2" "$3"', "sh", Sys.backends + "/agenda-backend.py", iso(sel), t])
        addField.text = ""
        reload.restart()
    }
    function removeEvent(id) {
        Quickshell.execDetached(["python3", Sys.backends + "/agenda-backend.py", "remove", id])
        reload.restart()
    }
    Timer { id: reload; interval: 400; onTriggered: v.loadAgenda() }

    // ---------- weather ----------
    property var weather: null
    property bool wxOpen: false
    function openWeather(on) {
        wxOpen = on
        v.forceActiveFocus()
        if (on) loadWeather(false)
    }
    function loadWeather(force) {
        if (weatherProc.running) return
        weatherProc.command = ["python3", Sys.backends + "/weather-backend.py"].concat(force ? ["--force"] : [])
        weatherProc.running = true
    }
    Proc { part: "hub";
        id: weatherProc
        stdout: StdioCollector { onStreamFinished: { try { const w = JSON.parse(text); if (!w.error) v.weather = w } catch (e) { weatherProc.bad(e, text) } } }
    }

    // ---------- timer ----------
    readonly property var presets: [
        { id: "focus", label: "FOCUS 25", secs: 1500, cmd: "pomodoro" },
        { id: "break", label: "BREAK 5",  secs: 300,  cmd: "start 300 Break" },
        { id: "timer", label: "TIMER " + Math.round(timerSecs / 60), secs: timerSecs, cmd: "start " + timerSecs + " Timer" }
    ]
    readonly property int timerSecs: hub ? hub.timerSecs : 600
    readonly property var timerChips: [5, 10, 15, 30, 60]
    // the next length up / down: 1 min steps under 10 min, 5 under an hour, 15 above; 1 min … 3 h
    function stepSecs(s, dir) { return Logic.stepSecs(s, dir) }   // common/Logic.js (tested)
    function setTimer(secs) { if (hub) hub.timerSecs = secs; preset = "timer" }
    // − / +: a running plain timer gets time taken or added; otherwise the length to start changes
    function nudge(dir) {
        if (running === "timer") {
            if (dir > 0) timerCmd("add 60")
            else if (hub.timerLeft > 70) timerCmd("add -60")
        } else setTimer(stepSecs(timerSecs, dir))
    }
    property string preset: "focus"
    readonly property var ts: hub ? hub.timerState : null
    readonly property string running: !ts ? "" : ts.mode === "pomodoro" ? "focus" : ts.label === "Break" ? "break" : "timer"
    readonly property var curPreset: presets.find(p => p.id === (running || preset))
    function timerCmd(c) { hub.sh(v.hub.q(Sys.backends + "/timer.sh") + " " + c) }
    function startPreset(id) { preset = id; timerCmd(presets.find(p => p.id === id).cmd) }
    function primary() {
        if (!ts) startPreset(preset)
        else timerCmd(hub.timerPaused ? "resume" : "pause")
    }

    // ---------- quick access ----------
    readonly property var ctl: hub ? hub.ctl : ({})
    readonly property var profiles: ["power-saver", "balanced", "performance"]
    readonly property var quick: [
        { label: "DND", on: !!ctl.dnd, state: ctl.dnd ? "ON" : "OFF", act: () => { Shared.notifRequest("toggleDnd"); hub.flip(["dnd"]) } },
        { label: "Night light", on: !!ctl.night, state: ctl.night ? "ON" : "OFF", act: () => { hub.flip(["night"]); hub.sh(Sys.backends + "/nightlight.sh toggle") } },
        { label: "Game mode", on: !!ctl.game, state: ctl.game ? "ON" : "OFF", act: () => { hub.flip(["game"]); hub.sh(Sys.backends + "/game-mode.sh toggle") } },
        { label: ctl.profile || "…", on: false, state: "PROFILE ↻", act: () => {
            const n = v.profiles[(v.profiles.indexOf(v.ctl.profile) + 1) % 3]
            hub.ctl = Object.assign({}, v.ctl, { profile: n }); hub.sh("powerprofilesctl set " + n) } }
    ]

    function opened() { wxOpen = false; goToday(); loadAgenda(); loadWeather(false) }
    function key(e) {
        if (wxOpen) {
            if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return false
            if (e.key === Qt.Key_Escape || e.key === Qt.Key_W || e.key === Qt.Key_Backspace) openWeather(false)
            else if (e.key === Qt.Key_R) loadWeather(true)
            else return false
            return true
        }
        if (addField.input.activeFocus) {
            if (e.key === Qt.Key_Escape) { addField.text = ""; v.forceActiveFocus(); return true }
            return false
        }
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return false
        if (e.key === Qt.Key_Left) moveDays(-1)
        else if (e.key === Qt.Key_Right) moveDays(1)
        else if (e.key === Qt.Key_Up) moveDays(-7)
        else if (e.key === Qt.Key_Down) moveDays(7)
        else if (e.key === Qt.Key_PageUp) moveMonth(-1)
        else if (e.key === Qt.Key_PageDown) moveMonth(1)
        else if (e.key === Qt.Key_Home) goToday()
        else if (e.key === Qt.Key_A || ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && v.activeFocus)) addField.input.forceActiveFocus()
        else if (e.key === Qt.Key_P) primary()
        else if (e.key === Qt.Key_W) openWeather(true)
        else if (e.key === Qt.Key_T) preset = "timer"
        else if (e.key === Qt.Key_Minus || e.key === Qt.Key_Underscore) nudge(-1)
        else if (e.key === Qt.Key_Plus || e.key === Qt.Key_Equal) nudge(1)
        else return false
        return true
    }

    // ================= left: calendar + agenda =================
    Item {
        id: left
        x: v.px(26); y: v.px(24)
        visible: opacity > 0
        opacity: v.wxOpen ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Sys.still ? 0 : 220 } }
        width: v.px(500); height: parent.height - y - v.px(20)

        Row {
            id: monthRow
            spacing: v.px(10)
            Serif { id: monthT; text: v.monthNames[v.viewM]; size: 52 }
            Text {
                anchors.baseline: monthT.baseline
                text: v.viewY
                font.family: Theme.mono; font.pixelSize: v.px(12)
                color: Theme.muted
            }
        }
        Row {
            anchors { right: parent.right; bottom: monthRow.bottom; bottomMargin: v.px(6) }
            spacing: v.px(6)
            Btn { text: "‹"; onClicked: v.moveMonth(-1) }
            Btn { text: "today"; onClicked: v.goToday() }
            Btn { text: "›"; onClicked: v.moveMonth(1) }
        }
        Row {
            id: wk
            anchors { top: monthRow.bottom; topMargin: v.px(16) }
            Repeater {
                model: ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
                Label {
                    required property string modelData
                    width: grid.cellW + v.px(2)
                    horizontalAlignment: Text.AlignHCenter
                    text: modelData
                }
            }
        }
        Grid {
            id: grid
            anchors { top: wk.bottom; topMargin: v.px(6) }
            columns: 7; spacing: v.px(2)
            readonly property real cellW: (left.width - 6 * spacing) / 7
            Repeater {
                model: v.cells
                delegate: Rectangle {
                    id: cell
                    required property var modelData
                    readonly property bool inMonth: modelData.getMonth() === v.viewM
                    readonly property bool isToday: v.same(modelData, v.today)
                    readonly property bool isSel: v.same(modelData, v.sel)
                    readonly property bool hasEv: inMonth && (v.days[v.iso(modelData)] || []).length > 0
                    width: grid.cellW; height: v.px(46)
                    opacity: inMonth ? 1 : 0.35
                    color: isToday ? "transparent" : isSel ? Qt.alpha(Theme.peri, 0.18) : cma.containsMouse ? Theme.hover : "transparent"
                    border.width: 1
                    // light mode: the white → orb fill is near the paper itself; an accent edge marks today (2026-12-16)
                    border.color: isSel ? Theme.lilac : isToday && Theme.light ? Theme.peri : Theme.hairline
                    gradient: isToday ? orbFill : null
                    Gradient {
                        id: orbFill
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: Theme.white }
                        GradientStop { position: 1; color: Theme.orbMid }
                    }
                    Text {
                        anchors.centerIn: parent
                        text: cell.modelData.getDate()
                        font.family: Theme.display; font.weight: Font.DemiBold; font.pixelSize: v.px(16)
                        color: cell.isToday ? Theme.darkInk : Theme.glow
                    }
                    Rectangle {
                        visible: cell.hasEv
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: v.px(6) }
                        width: v.px(4); height: width; radius: width / 2
                        color: cell.isToday ? Theme.darkInk : Theme.lilac
                    }
                    MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: v.pick(cell.modelData) }
                }
            }
        }

        Label {
            id: agLabel
            anchors { top: grid.bottom; topMargin: v.px(22) }
            text: "AGENDA · " + v.dayNames[v.sel.getDay()] + ", " + v.monthNames[v.sel.getMonth()].slice(0, 3).toUpperCase()
                  + " " + v.sel.getDate() + (v.same(v.sel, v.today) ? " · TODAY" : "")
        }
        ListView {
            id: agenda
            anchors { top: agLabel.bottom; topMargin: v.px(8); left: parent.left; right: parent.right }
            height: Math.min(contentHeight, addField.y - y - v.px(10), Math.max(1, v.events.length) * v.px(38))
            clip: true
            interactive: contentHeight > height
            model: v.events
            delegate: Item {
                id: ev
                required property var modelData
                width: agenda.width; height: v.px(38)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: ev.modelData.time || "all day"
                    font.family: Theme.mono; font.pixelSize: v.px(12)
                    color: Theme.lilac
                }
                Text {
                    x: v.px(66); anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - v.px(34); elide: Text.ElideRight
                    text: ev.modelData.title
                    font.family: Theme.display; font.weight: Font.DemiBold; font.pixelSize: v.px(16)
                    color: Theme.glow
                }
                Pressable {
                    visible: ev.modelData.local && ev.modelData.id !== ""
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    width: v.px(30); height: v.px(30)
                    color: "transparent"
                    Text { anchors.centerIn: parent; text: "×"; font.pixelSize: v.px(16); color: parent.lit ? Theme.glow : Theme.muted }
                    onClicked: v.removeEvent(ev.modelData.id)
                    Keys.onDeletePressed: v.removeEvent(ev.modelData.id)
                }
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.1) }
            }
        }
        Serif {
            visible: v.events.length === 0
            anchors { top: agLabel.bottom; topMargin: v.px(8) }
            height: v.px(38); verticalAlignment: Text.AlignVCenter
            italic: true; color: Theme.muted
            text: "a free day."
        }
        // add: "18:30 Title" + Enter, dashed box
        Field {
            id: addField
            y: (v.events.length ? agenda.y + agenda.height : agLabel.y + agLabel.height + v.px(46)) + v.px(10)
            width: parent.width; height: v.px(36)
            border.color: "transparent"
            placeholder: "18:30 Title + Enter"
            onAccepted: (t) => v.addEvent(t)
            Shape {
                anchors.fill: parent
                ShapePath {
                    strokeColor: addField.input.activeFocus ? Theme.lilac : Qt.alpha(Theme.glow, 0.35)
                    strokeWidth: 1; fillColor: "transparent"
                    strokeStyle: ShapePath.DashLine; dashPattern: [3, 3]
                    startX: 0.5; startY: 0.5
                    PathLine { x: addField.width - 0.5; y: 0.5 }
                    PathLine { x: addField.width - 0.5; y: addField.height - 0.5 }
                    PathLine { x: 0.5; y: addField.height - 0.5 }
                    PathLine { x: 0.5; y: 0.5 }
                }
            }
        }
    }

    // ================= right =================
    Column {
        id: right
        x: v.px(560); y: v.px(24)
        visible: opacity > 0
        opacity: v.wxOpen ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: Sys.still ? 0 : 220 } }
        width: parent.width - x - v.px(26)
        spacing: v.px(18)

        // weather
        Pressable {
            width: parent.width; height: v.px(106)
            color: lit ? Theme.hover : "transparent"
            border.width: 1; border.color: lit ? Theme.lilac : Qt.alpha(Theme.glow, 0.22)
            onClicked: v.openWeather(true)
            Orb {
                x: v.px(18); anchors.verticalCenter: parent.verticalCenter
                size: v.px(70); mid: 0.5; glowReach: 0.5; glowStrength: 0.55
                scale: 1 + 0.05 * (v.amb ? v.amb.wave(5) : 0)
            }
            Column {
                x: v.px(108); anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - v.px(18)
                Row {
                    spacing: v.px(12)
                    Display {
                        id: temp
                        size: 56; trackingEm: -0.05
                        text: v.weather ? v.weather.now.temp + "°" : "—"
                    }
                    Serif {
                        anchors.baseline: temp.baseline
                        italic: true; size: 24
                        text: v.weather ? String(v.weather.now.desc).toLowerCase() : "weather…"
                    }
                }
                Text {
                    topPadding: v.px(6)
                    text: v.weather ? "feels " + v.weather.now.feels + "° · ↑" + v.weather.now.max + "° ↓" + v.weather.now.min
                                      + "° · wind " + v.weather.now.wind + (v.weather.units === "f" ? " mph" : " km/h") : "W · details"
                    font.family: Theme.mono; font.pixelSize: v.px(11)
                    color: Theme.muted
                }
            }
        }

        // timer / pomodoro
        Rectangle {
            width: parent.width; height: v.px(184)
            color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.22)
            Item {
                id: ring
                x: v.px(18); anchors.verticalCenter: parent.verticalCenter
                width: v.px(150); height: width
                readonly property real frac: v.ts ? Math.max(0, Math.min(1, v.hub.timerLeft / Math.max(1, v.ts.total))) : 1
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Qt.alpha(Theme.glow, 0.12); strokeWidth: v.px(2); fillColor: "transparent"
                        PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.width * 0.44; radiusY: radiusX; startAngle: 0; sweepAngle: 360 }
                    }
                    ShapePath {
                        strokeColor: Theme.lilac; strokeWidth: v.px(3); fillColor: "transparent"; capStyle: ShapePath.FlatCap
                        PathAngleArc { centerX: ring.width / 2; centerY: ring.height / 2; radiusX: ring.width * 0.44; radiusY: radiusX; startAngle: -90; sweepAngle: 360 * ring.frac }
                    }
                }
                Glow { anchors.centerIn: parent; width: parent.width * 1.15; color: Theme.peri2; strength: 0.18; hole: 0.72; falloff: 1 }
                WheelHandler {
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    property real acc: 0
                    onWheel: (ev) => {
                        acc += ev.angleDelta.y
                        while (Math.abs(acc) >= 120) { const d = acc > 0 ? 1 : -1; acc -= d * 120; v.nudge(d) }
                    }
                }
                Column {
                    anchors.centerIn: parent
                    Label {
                        anchors.horizontalCenter: parent.horizontalCenter
                        size: 10; trackingEm: 0.2
                        text: v.ts ? String(v.ts.label).toUpperCase() + (v.hub.timerPaused ? " · ❚❚" : "") : v.curPreset.id.toUpperCase()
                    }
                    // the time shrinks to stay inside the ring from an hour up ("1:00:00", 2026-12-14); its slot
                    // keeps the full size's height and the digits sit in its middle, so they don't climb
                    Item {
                        id: tSlot
                        anchors.horizontalCenter: parent.horizontalCenter
                        readonly property string t: Sys.mmss(v.ts ? v.hub.timerLeft : v.curPreset.secs)
                        width: ring.width * 0.62; height: tRef.implicitHeight
                        Display { id: tRef; visible: false; size: 38; trackingEm: -0.04; text: tSlot.t }
                        Display {
                            anchors.centerIn: parent
                            size: 38 * Math.min(1, tSlot.width / Math.max(1, tRef.implicitWidth)); trackingEm: -0.04
                            text: tSlot.t
                        }
                    }
                }
            }
            Column {
                x: v.px(188); anchors.verticalCenter: parent.verticalCenter
                spacing: v.px(8)
                Label { text: "TIMER · POMODORO" }
                Row {
                    spacing: v.px(6)
                    Repeater {
                        model: v.presets
                        Btn {
                            required property var modelData
                            text: modelData.label
                            active: (v.running || v.preset) === modelData.id
                            onClicked: v.ts ? (v.preset = modelData.id) : v.startPreset(modelData.id)
                        }
                    }
                }
                // the timer's length: − chips + (a running timer: − / + take or add a minute)
                Row {
                    spacing: v.px(4)
                    Btn {
                        width: v.px(28); text: "−"
                        enabled: v.running !== "timer" || v.hub.timerLeft > 70
                        onClicked: v.nudge(-1)
                    }
                    Repeater {
                        model: v.timerChips
                        Btn {
                            required property int modelData
                            width: v.px(30); text: modelData
                            active: !v.ts && v.preset === "timer" && v.timerSecs === modelData * 60
                            onClicked: v.setTimer(modelData * 60)
                        }
                    }
                    Btn { width: v.px(28); text: "+"; onClicked: v.nudge(1) }
                }
                Row {
                    spacing: v.px(6)
                    Btn {
                        height: v.px(40); width: implicitWidth + v.px(16)
                        active: true
                        text: !v.ts ? "start" : v.hub.timerPaused ? "resume" : "pause"
                        onClicked: v.primary()
                    }
                    Btn { height: v.px(40); text: "reset"; enabled: !!v.ts; onClicked: v.timerCmd("stop") }
                }
                Text {
                    text: v.running === "timer" ? "− / + a minute less / more" : "focus also turns on focus mode"
                    font.family: Theme.mono; font.pixelSize: v.px(10.5)
                    color: Theme.muted
                }
            }
        }

        // quick access
        Column {
            width: parent.width
            spacing: v.px(8)
            Label { text: "QUICK ACCESS" }
            Row {
                spacing: v.px(6)
                Repeater {
                    model: v.quick
                    Pressable {
                        id: qa
                        required property var modelData
                        width: (right.width - 3 * v.px(6)) / 4; height: v.px(64)
                        color: modelData.on ? Theme.glow : lit ? Theme.hover : "transparent"
                        border.width: 1; border.color: modelData.on ? Theme.glow : lit ? Theme.lilac : Qt.alpha(Theme.glow, 0.3)
                        onClicked: modelData.act()
                        Text {
                            x: v.px(10); y: v.px(9)
                            text: qa.modelData.state
                            font.family: Theme.mono; font.pixelSize: v.px(10)
                            color: qa.modelData.on ? Theme.night : Theme.soft
                        }
                        Text {
                            x: v.px(10); anchors.bottom: parent.bottom; anchors.bottomMargin: v.px(9)
                            width: parent.width - v.px(20); elide: Text.ElideRight
                            text: qa.modelData.label
                            font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: v.px(14)
                            color: qa.modelData.on ? Theme.night : Theme.glow
                        }
                    }
                }
            }
        }

        // system usage
        Column {
            width: parent.width
            spacing: v.px(7)
            Item {
                width: parent.width; height: sysL.height
                Label { id: sysL; text: "SYSTEM" }
                Row {
                    anchors.right: parent.right
                    spacing: v.px(4)
                    Link { text: "system"; onClicked: v.hub.go("system") }
                    Link { text: "·" }
                    Link { text: "btop"; onClicked: { v.hub.run(Sys.backends + "/btop-toggle.sh"); v.hub.hide() } }
                }
            }
            Repeater {
                model: {
                    const s = v.hub ? v.hub.sm : null, d = v.hub ? v.hub.disk : null
                    return [
                        { k: "CPU", f: s ? s.cpu / 100 : 0, t: s ? Math.round(s.cpu) + "%" : "…" },
                        { k: "RAM", f: s ? s.memUsed / s.memTotal : 0, t: s ? (s.memUsed / 1073741824).toFixed(1) + " G" : "…" },
                        { k: "DISK", f: d ? d.pct / 100 : 0, t: d ? d.pct + "%" : "…" }
                    ]
                }
                Item {
                    id: us
                    required property var modelData
                    width: right.width; height: v.px(14)
                    Text { anchors.verticalCenter: parent.verticalCenter; text: us.modelData.k; font.family: Theme.mono; font.pixelSize: v.px(11); color: Theme.glow }
                    Rectangle {
                        id: track
                        x: v.px(56); anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - v.px(80); height: v.px(6)
                        color: Qt.alpha(Theme.glow, 0.1)
                        Rectangle {
                            height: parent.height
                            width: parent.width * Math.max(0, Math.min(1, us.modelData.f))
                            Behavior on width { NumberAnimation { duration: 800; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
                            gradient: Gradient {
                                orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Theme.peri }
                                GradientStop { position: 1; color: Theme.glow }
                            }
                        }
                    }
                    Text {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: us.modelData.t
                        font.family: Theme.mono; font.pixelSize: v.px(11)
                        color: Theme.soft2
                    }
                }
            }
        }
    }

    // ================= the weather detail (hub/Weather.qml) =================
    Loader {
        id: wxPage
        x: v.px(26); y: v.px(24)
        width: parent.width - 2 * v.px(26); height: parent.height - y - v.px(20)
        active: v.wxOpen || opacity > 0
        visible: opacity > 0
        opacity: v.wxOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Sys.still ? 0 : 260 } }
        transform: Translate { y: v.wxOpen || Sys.still ? 0 : v.px(10); Behavior on y { NumberAnimation { duration: Sys.still ? 0 : 320; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } } }
        sourceComponent: Weather {
            weather: v.weather
            amb: v.amb
            busy: weatherProc.running
            onBack: v.openWeather(false)
            onRefresh: v.loadWeather(true)
        }
    }
}
