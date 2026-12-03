// cookie-clicker (2026-12-02): a small autoclicker app. Since 2026-12-03 the "clicker" HALO plugin's app (was the
// standalone config ~/.config/quickshell/cookie-clicker): run.sh starts it (`quickshell -n -p …/clicker/shell.qml`),
// $MOD + F9 starts / stops the clicking (run.sh toggle), the launcher has it while the plugin is on.
//
// Why a layer-shell surface and not a normal window: the user wants it *above* the tiling grid, never tiled.
// An Overlay layer stays on top of every window (fullscreen included) and Hyprland never tiles it. Dragging the
// header moves it (it changes the layer margins); the position is saved.
//
// The clicking itself is clicker.py (virtual mouse on /dev/uinput + Hyprland socket), talking JSON lines on
// stdin/stdout. The GUI owns no click logic, only settings and display. When the GUI quits, the backend reads EOF,
// destroys the virtual mouse and exits.
//
// Safety: the backend only clicks while the focused window's title matches the filter and while the pointer is
// NOT over this panel (HoverHandler → "hover"), or it would press our own buttons.
//
// Keys (panel focused): F6 start/stop · Esc compact · Ctrl+Q quit · Tab moves between controls.
// Keys:   plugin.json ($MOD + F9 → run.sh toggle); the GlobalShortcuts below still work with a `global` bind
// IPC:    quickshell ipc -p …/clicker/shell.qml call clicker toggle|start|stop|panel|quit
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "ui"

ShellRoot {
    id: root

    // ---------- state from the backend ----------
    property var cfg: ({ cps: 30, jitter: 0, button: "left", double: false, mode: "cursor", points: [],
                         stopAfter: "never", stopClicks: 1000, stopSeconds: 60, startDelay: 0,
                         filterOn: true, filter: "Cookie Clicker", x: 40, y: 120, compact: false, allTime: 0 })
    property var st: ({ running: false, state: "idle", reason: "", clicks: 0, elapsed: 0, rate: 0, allTime: 0,
                        title: "", focusOk: false, capture: -1 })
    property bool loaded: false
    property bool panelShown: true
    property string error: ""
    property real px: 40
    property real py: 120

    function send(o) { if (backend.running) backend.write(JSON.stringify(o) + "\n") }
    function setCfg(patch) {
        cfg = Object.assign({}, cfg, patch)
        send(Object.assign({ cmd: "set" }, patch))
    }
    function onMsg(line) {
        let m
        try { m = JSON.parse(line) } catch (e) { return }
        if (m.type === "config") {
            delete m.type
            cfg = m
            if (!loaded) { px = m.x; py = m.y; loaded = true }
        } else if (m.type === "status") {
            st = m
        } else if (m.type === "error") {
            showError(m.msg)
        }
    }
    function showError(msg) { error = msg; errTimer.restart() }
    function fmt(n) { return Number(n).toLocaleString(Qt.locale("en_US"), "f", 0) }
    function clock(s) {
        s = Math.floor(s)
        const m = Math.floor(s / 60), r = s % 60
        return (m < 10 ? "0" : "") + m + ":" + (r < 10 ? "0" : "") + r
    }
    readonly property color stateColor: st.state === "clicking" ? Theme.peri2
                                      : st.state === "paused" || st.state === "delay" ? Theme.warm : Theme.muted
    readonly property string stateWord: st.state === "clicking" ? "CLICKING"
                                      : st.state === "paused" ? "PAUSED"
                                      : st.state === "delay" ? "STARTING" : "READY"

    // drag: the window follows the pointer by moving its layer margins
    component DragArea: MouseArea {
        property real ox: 0
        property real oy: 0
        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
        onPressed: (m) => { ox = m.x; oy = m.y }
        onPositionChanged: (m) => {
            if (!pressed) return
            root.px += m.x - ox; root.py += m.y - oy
            panel.clampPos()
        }
        onReleased: root.setCfg({ x: Math.round(root.px), y: Math.round(root.py) })
    }

    Timer { id: errTimer; interval: 4000; onTriggered: root.error = "" }

    // ---------- backend ----------
    property int restarts: 0
    Process {
        id: backend
        command: ["python3", "-I", Quickshell.shellDir + "/clicker.py"]
        running: true
        stdinEnabled: true
        stdout: SplitParser { onRead: (data) => root.onMsg(data) }
        stderr: SplitParser { onRead: (data) => console.warn("[clicker.py]", data) }
        onRunningChanged: if (running) root.send({ cmd: "hello" })
        onExited: (code) => {
            root.st = Object.assign({}, root.st, { running: false, state: "idle" })
            if (root.restarts < 3) { root.restarts++; root.showError("Backend stopped (" + code + "), restarting…"); restartTimer.start() }
            else root.showError("Backend keeps failing — see `quickshell log -p " + Quickshell.shellDir + "/shell.qml`")
        }
    }
    Timer { id: restartTimer; interval: 1500; onTriggered: backend.running = true }

    // ---------- outside control ----------
    IpcHandler {
        target: "clicker"
        function toggle(): void { root.send({ cmd: "toggle" }) }
        function start(): void { root.send({ cmd: "start" }) }
        function stop(): void { root.send({ cmd: "stop" }) }
        function panel(): void { root.panelShown = !root.panelShown }
        function fold(): void { root.setCfg({ compact: !root.cfg.compact }) }
        function quit(): void { Qt.quit() }
    }
    GlobalShortcut { appid: "cookieclicker"; name: "toggle"; description: "Start / stop the autoclicker"; onPressed: root.send({ cmd: "toggle" }) }
    GlobalShortcut { appid: "cookieclicker"; name: "panel"; description: "Show / hide the autoclicker panel"; onPressed: root.panelShown = !root.panelShown }

    // ---------- the panel ----------
    PanelWindow {
        id: panel
        visible: root.panelShown
        screen: Quickshell.screens[0]
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "cookie-clicker"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; left: true }
        margins { left: root.px; top: root.py }
        implicitWidth: card.width
        implicitHeight: card.height
        color: "transparent"

        function clampPos() {
            const sw = panel.screen ? panel.screen.width : 1920, sh = panel.screen ? panel.screen.height : 1080
            root.px = Math.max(0, Math.min(sw - card.width, root.px))
            root.py = Math.max(0, Math.min(sh - card.height, root.py))
        }

        FocusScope {
            id: card
            focus: true
            width: root.cfg.compact ? compact.implicitWidth : Theme.s(300)
            height: root.cfg.compact ? compact.implicitHeight : full.implicitHeight + Theme.s(36)

            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_F6) { root.send({ cmd: "toggle" }); e.accepted = true }
                else if (e.key === Qt.Key_Escape) { root.setCfg({ compact: !root.cfg.compact }); card.forceActiveFocus(); e.accepted = true }
                else if (e.key === Qt.Key_Q && (e.modifiers & Qt.ControlModifier)) { Qt.quit(); e.accepted = true }
            }

            HoverHandler {
                onHoveredChanged: root.send({ cmd: "hover", v: hovered })
            }

            Rectangle {
                anchors.fill: parent
                color: Theme.panelFill
                border.width: 1; border.color: Theme.panelBorder
            }

            // ======== compact: one line ========
            Item {
                id: compact
                visible: root.cfg.compact
                implicitWidth: crow.implicitWidth + Theme.s(20)
                implicitHeight: Theme.s(40)
                DragArea { anchors.fill: parent }
                Row {
                    id: crow
                    anchors.centerIn: parent
                    spacing: Theme.s(10)
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Theme.s(7); height: width; radius: width / 2; color: root.stateColor
                    }
                    Mono {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.st.rate + "/s · " + root.fmt(root.st.clicks)
                        color: Theme.glow; size: 11.5
                    }
                    Btn {
                        anchors.verticalCenter: parent.verticalCenter
                        text: root.st.running ? "■ STOP" : "▶ START"
                        active: root.st.running; accent: true
                        onClicked: root.send({ cmd: "toggle" })
                    }
                    Btn {
                        anchors.verticalCenter: parent.verticalCenter
                        text: "⤢"; width: Theme.s(26)
                        onClicked: root.setCfg({ compact: false })
                    }
                }
            }

            // ======== full panel ========
            Column {
                id: full
                visible: !root.cfg.compact
                x: Theme.s(18); y: Theme.s(14)
                width: card.width - Theme.s(36)
                spacing: Theme.s(10)

                // header — drag handle
                Item {
                    width: parent.width; height: Theme.s(24)
                    DragArea { anchors.fill: parent }
                    Mono { anchors.verticalCenter: parent.verticalCenter; text: "AUTOCLICKER · COOKIE"; color: Theme.soft }
                    Row {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s(6)
                        Btn { text: "—"; width: Theme.s(24); height: Theme.s(22); onClicked: root.setCfg({ compact: true }) }
                        Btn { text: "×"; width: Theme.s(24); height: Theme.s(22); onClicked: Qt.quit() }
                    }
                }

                // status
                Item {
                    width: parent.width; height: Theme.s(62)
                    Row {
                        id: stateRow
                        spacing: Theme.s(10)
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.s(9); height: width; radius: width / 2; color: root.stateColor
                            // blink at 1.6 Hz with a Timer, not a Qt animation (those redraw at the 240 Hz refresh)
                            property bool dim: false
                            opacity: dim ? 0.35 : 1
                            Timer {
                                interval: 600; repeat: true
                                running: root.st.state === "clicking" && panel.visible && !root.cfg.compact
                                onTriggered: parent.dim = !parent.dim
                                onRunningChanged: if (!running) parent.dim = false
                            }
                        }
                        Text {
                            text: root.stateWord
                            font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: Theme.s(26)
                            font.letterSpacing: -0.02 * Theme.s(26)
                            color: Theme.glow
                        }
                    }
                    Text {
                        anchors.right: parent.right; anchors.top: parent.top; anchors.topMargin: Theme.s(4)
                        text: root.st.rate + "<font size='2'> /s</font>"
                        textFormat: Text.RichText
                        font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: Theme.s(22)
                        color: root.st.state === "clicking" ? Theme.peri2 : Theme.muted
                    }
                    Text {
                        anchors.left: parent.left; anchors.bottom: parent.bottom
                        width: parent.width
                        elide: Text.ElideRight
                        text: root.error !== "" ? root.error
                            : root.st.capture >= 0 ? "Capturing the pointer in " + Math.max(0, root.st.capture).toFixed(1) + " s…"
                            : root.st.reason !== "" ? root.st.reason
                            : root.st.running ? "Clicking for " + root.clock(root.st.elapsed)
                            : "F6 to start · Esc to fold"
                        font.family: Theme.serif; font.italic: true; font.pixelSize: Theme.s(17)
                        color: root.error !== "" ? Theme.alarm : Theme.soft
                    }
                }

                Btn {
                    width: parent.width; height: Theme.s(34); fontSize: 12
                    text: root.st.running ? "■  STOP  ·  F6" : "▶  START  ·  F6"
                    active: root.st.running; accent: true
                    onClicked: root.send({ cmd: "toggle" })
                }

                // [01] speed
                Section { width: parent.width; num: "01"; title: "Speed" }
                Grid {
                    columns: 2; columnSpacing: Theme.s(12); rowSpacing: Theme.s(8)
                    verticalItemAlignment: Grid.AlignVCenter
                    Mono { text: "CLICKS / S"; width: Theme.s(78) }
                    Row {
                        spacing: Theme.s(8)
                        Stepper {
                            value: root.cfg.cps; from: 0.5; to: 200; step: root.cfg.cps < 5 ? 0.5 : 1; decimals: 1
                            onMoved: (v) => root.setCfg({ cps: v })
                        }
                        Mono { anchors.verticalCenter: parent.verticalCenter; text: Math.round(1000 / root.cfg.cps) + " ms" }
                    }
                    Mono { text: "PRESET" }
                    Seg {
                        value: root.cfg.cps
                        model: [{ v: 5, label: "5" }, { v: 15, label: "15" }, { v: 30, label: "30" }, { v: 60, label: "60" }, { v: 120, label: "120" }]
                        onPicked: (v) => root.setCfg({ cps: v })
                    }
                    Mono { text: "RANDOM ±" }
                    Stepper {
                        value: root.cfg.jitter; from: 0; to: 60; step: 5; suffix: "%"
                        onMoved: (v) => root.setCfg({ jitter: v })
                    }
                }

                // [02] click
                Section { width: parent.width; num: "02"; title: "Click" }
                Grid {
                    columns: 2; columnSpacing: Theme.s(12); rowSpacing: Theme.s(8)
                    verticalItemAlignment: Grid.AlignVCenter
                    Mono { text: "BUTTON"; width: Theme.s(78) }
                    Seg {
                        value: root.cfg.button
                        model: [{ v: "left", label: "LEFT" }, { v: "middle", label: "MIDDLE" }, { v: "right", label: "RIGHT" }]
                        onPicked: (v) => root.setCfg({ button: v })
                    }
                    Mono { text: "TYPE" }
                    Seg {
                        value: root.cfg.double
                        model: [{ v: false, label: "SINGLE" }, { v: true, label: "DOUBLE" }]
                        onPicked: (v) => root.setCfg({ double: v })
                    }
                }

                // [03] where
                Section { width: parent.width; num: "03"; title: "Where" }
                Seg {
                    value: root.cfg.mode
                    model: [{ v: "cursor", label: "AT POINTER" }, { v: "fixed", label: "FIXED POINT" }, { v: "sequence", label: "SEQUENCE" }]
                    onPicked: (v) => root.setCfg({ mode: v })
                }
                Column {
                    visible: root.cfg.mode !== "cursor"
                    width: parent.width
                    spacing: Theme.s(6)
                    Mono {
                        width: parent.width; wrapMode: Text.WordWrap; size: 10
                        text: root.cfg.mode === "fixed"
                            ? "Clicks the first point. Moving the mouse stops it."
                            : "Clicks each point in turn. Moving the mouse stops it."
                    }
                    Repeater {
                        model: root.cfg.points
                        Row {
                            id: prow
                            required property var modelData
                            required property int index
                            spacing: Theme.s(8)
                            Mono {
                                anchors.verticalCenter: parent.verticalCenter; width: Theme.s(118)
                                text: (prow.index < 9 ? "0" : "") + (prow.index + 1) + "   " + prow.modelData.x + ", " + prow.modelData.y
                                color: root.cfg.mode === "fixed" && prow.index > 0 ? Theme.muted : Theme.glow
                            }
                            Btn { text: "SHOW"; height: Theme.s(22); onClicked: root.send({ cmd: "goto", i: prow.index }) }
                            Btn { text: "×"; width: Theme.s(22); height: Theme.s(22); onClicked: root.send({ cmd: "delpoint", i: prow.index }) }
                        }
                    }
                    Row {
                        spacing: Theme.s(8)
                        Btn {
                            text: root.st.capture >= 0 ? "CAPTURING…" : "+ CAPTURE (3 s)"
                            enabled: root.st.capture < 0 && !root.st.running
                            onClicked: root.send({ cmd: "capture", delay: 3 })
                        }
                        Btn {
                            text: "CLEAR"; enabled: root.cfg.points.length > 0 && !root.st.running
                            onClicked: root.send({ cmd: "clearpoints" })
                        }
                    }
                }

                // [04] stop
                Section { width: parent.width; num: "04"; title: "Run" }
                Grid {
                    columns: 2; columnSpacing: Theme.s(12); rowSpacing: Theme.s(8)
                    verticalItemAlignment: Grid.AlignVCenter
                    Mono { text: "STOP AFTER"; width: Theme.s(78) }
                    Seg {
                        value: root.cfg.stopAfter
                        model: [{ v: "never", label: "NEVER" }, { v: "clicks", label: "CLICKS" }, { v: "time", label: "TIME" }]
                        onPicked: (v) => root.setCfg({ stopAfter: v })
                    }
                    Mono { text: root.cfg.stopAfter === "time" ? "SECONDS" : "CLICKS"; visible: root.cfg.stopAfter !== "never" }
                    Stepper {
                        visible: root.cfg.stopAfter !== "never"
                        fieldWidth: 70
                        value: root.cfg.stopAfter === "time" ? root.cfg.stopSeconds : root.cfg.stopClicks
                        from: 1; to: root.cfg.stopAfter === "time" ? 86400 : 10000000
                        step: root.cfg.stopAfter === "time" ? 10 : 100
                        onMoved: (v) => root.setCfg(root.cfg.stopAfter === "time" ? { stopSeconds: v } : { stopClicks: v })
                    }
                    Mono { text: "START DELAY" }
                    Stepper {
                        value: root.cfg.startDelay; from: 0; to: 10; step: 1; suffix: " s"
                        onMoved: (v) => root.setCfg({ startDelay: v })
                    }
                }

                // [05] safety
                Section { width: parent.width; num: "05"; title: "Only in the game" }
                Check {
                    text: "Only when the window title has"
                    checked: root.cfg.filterOn
                    onToggled: (v) => root.setCfg({ filterOn: v })
                }
                Rectangle {
                    width: parent.width; height: Theme.s(26)
                    color: "transparent"; border.width: 1
                    border.color: filterInput.activeFocus ? Theme.lilac : Theme.btnBorder
                    opacity: root.cfg.filterOn ? 1 : 0.4
                    TextInput {
                        id: filterInput
                        anchors.fill: parent; anchors.leftMargin: Theme.s(8); anchors.rightMargin: Theme.s(8)
                        verticalAlignment: TextInput.AlignVCenter
                        activeFocusOnTab: true
                        text: root.cfg.filter
                        font.family: Theme.mono; font.pixelSize: Theme.s(11.5)
                        color: Theme.glow; selectionColor: Theme.peri; selectByMouse: true; clip: true
                        onEditingFinished: if (text !== root.cfg.filter) root.setCfg({ filter: text })
                        Keys.onEscapePressed: (e) => { card.forceActiveFocus(); e.accepted = true }
                    }
                }
                Mono {
                    width: parent.width; elide: Text.ElideRight; size: 10
                    visible: root.cfg.filterOn && root.st.title !== ""
                    text: (root.st.focusOk ? "✓ " : "✗ ") + root.st.title
                    color: root.st.focusOk ? Theme.peri2 : Theme.muted
                }

                // stats
                Rectangle { width: parent.width; height: 1; color: Theme.hairline }
                Item {
                    width: parent.width; height: Theme.s(26)
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.s(14)
                        Column {
                            Mono { text: "SESSION"; size: 9 }
                            Mono { text: root.fmt(root.st.clicks); color: Theme.glow; size: 11.5 }
                        }
                        Column {
                            Mono { text: "ALL TIME"; size: 9 }
                            Mono { text: root.fmt(root.st.allTime); color: Theme.glow; size: 11.5 }
                        }
                        Column {
                            Mono { text: "TIME"; size: 9 }
                            Mono { text: root.clock(root.st.elapsed); color: Theme.glow; size: 11.5 }
                        }
                    }
                    Btn {
                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                        text: "RESET"; height: Theme.s(22)
                        onClicked: root.send({ cmd: "resetstats" })
                    }
                }
            }
        }
    }
}
