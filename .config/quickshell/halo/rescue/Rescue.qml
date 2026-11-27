// Rescue (2026-11-24): the screen for a shell that won't stay up, mockup 14 / 14b (Rescue.dc.html).
// Its own process (tools/rescue.sh starts it as a transient unit when systemd gives up on the shell) and
// deliberately self-contained: no ../common imports, no parts, no Theme singleton — whatever broke the shell
// can't break this. That is also why the colours and fonts below are literals: the exception to the
// "Theme tokens only" rule, on purpose (they copy the dark tokens of common/Theme.qml).
// Behaviour ported from the old quickshell/rescue banner:
//   R Retry      reset the failure, start the unit again
//   S Safe mode  same, with the safe-mode file in place (only bar, notifications, launcher, OSD load)
//   L Log        the last 40 journal lines of the unit, inline (K there opens them in kitty)
//   It closes by itself once the unit has stayed active for 3 s (started from here or from anywhere).
//   ← → pick a card, ⏎ runs it, Esc closes the log, then the screen.
// Env: RESCUE_UNIT (halo.service) · RESCUE_SAFE_FILE (~/.local/state/halo/safe-mode) · RESCUE_LOG (the line to
// show; default = the last error-looking journal line) · RESCUE_COUNT / RESCUE_SPAN (crashes, seconds; default
// from systemd) · RESCUE_PREVIEW=1 runs nothing and never closes by itself (screenshots, tests).
// RESCUE_FALLBACK (2026-11-24, transition only): a unit that is a working shell (rice.service while the old rice
// is still installed); B starts it — halo.service Conflicts= with it — and the screen closes. rescue.sh sets it
// only if that unit exists, so after the cut-over the line is gone.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Scope {
    id: root
    readonly property string unit: Quickshell.env("RESCUE_UNIT") || "halo.service"
    readonly property string unitName: unit.replace(/\.service$/, "")
    readonly property string safeFile: Quickshell.env("RESCUE_SAFE_FILE") || (Quickshell.env("HOME") + "/.local/state/halo/safe-mode")
    readonly property bool preview: Quickshell.env("RESCUE_PREVIEW") === "1"
    property int count: Number(Quickshell.env("RESCUE_COUNT")) || 0
    property int span: Number(Quickshell.env("RESCUE_SPAN")) || 0
    property string lastLine: Quickshell.env("RESCUE_LOG") || ""
    readonly property string fallback: Quickshell.env("RESCUE_FALLBACK") || ""
    function toFallback() {
        if (!fallback) return
        if (preview) { note = "preview · would start " + fallback; return }
        Quickshell.execDetached(["systemctl", "--user", "start", fallback]); Qt.quit()
    }
    property var logLines: []
    property string state: "idle"        // idle · starting · failed
    property string note: ""
    property int sel: 1                  // the card in focus: 0 retry · 1 safe mode · 2 log
    property bool showLog: false

    // literal palette (see header)
    readonly property color ink: "#040406"
    readonly property color night: "#0b0a16"
    readonly property color glow: "#f4f2ff"
    readonly property color soft: "#d6d3f0"
    readonly property color muted: "#a9a6c8"
    readonly property color haze: "#2e2a63"
    readonly property color peri: "#6b6ef5"
    readonly property color alarm: "#ff5f57"
    readonly property color alarmSoft: "#ffb4ae"
    readonly property string display: "Inter Tight"
    readonly property string mono: "JetBrains Mono"

    function run(cmd) { Quickshell.execDetached(["sh", "-c", cmd, "sh", unit, safeFile]) }
    function retry(safe) {
        if (preview) { note = "preview · would start " + unit + (safe ? " in safe mode" : ""); return }
        state = "starting"
        run((safe ? 'mkdir -p "$(dirname "$2")" && touch "$2"; ' : 'rm -f "$2"; ')
            + 'systemctl --user reset-failed "$1"; systemctl --user start "$1"')
        watchdog.restart()
    }
    function act(i) { if (i === 0) retry(false); else if (i === 1) retry(true); else showLog = !showLog }
    function kitty() { Quickshell.execDetached([Quickshell.env("HOME") + "/.config/hypr/scripts/app.sh", "run", "--hold", "journalctl", "--user", "-u", unit, "-n", "80", "--no-pager"]) }

    // ---- data from systemd / the journal ----
    Process {
        running: root.count === 0
        command: ["systemctl", "--user", "show", root.unit, "-p", "NRestarts", "--value"]
        stdout: StdioCollector { onStreamFinished: root.count = Number(text.trim()) || root.count }
    }
    Process {
        running: true
        command: ["sh", "-c", 'journalctl --user -u "$1" -n 40 --no-pager -o short --no-hostname 2>/dev/null | sed -E "s/^[^ ]+ +[^ ]+ +//"', "sh", root.unit]
        stdout: StdioCollector {
            onStreamFinished: {
                root.logLines = text.split("\n").filter(l => l.trim() && !/^-- /.test(l))
                if (!root.lastLine) {
                    // a real error beats a warning, a warning beats the plain last line
                    // only this crash loop: from its first start (the last NRestarts + 1 "Started" lines) on
                    const starts = root.logLines.map((l, i) => /systemd\[\d+\]: (Started|Starting) /.test(l) ? i : -1).filter(i => i >= 0)
                    const from = starts.length ? starts[Math.max(0, starts.length - (root.count + 1))] : 0
                    const loop = root.logLines.slice(from)
                    const own = loop.filter(l => !/systemd\[/.test(l))
                    const errs = own.filter(l => /error|fail|abort|segfault|fatal/i.test(l))
                    const warns = own.filter(l => /warn/i.test(l))
                    // the shell said nothing (died before printing): systemd's line on how the process ended
                    const exits = loop.filter(l => /Main process exited|code=(exited|killed|dumped)/.test(l))
                    const pick = (errs.length ? errs : warns.length ? warns : own.length ? own : exits.length ? exits : loop).slice(-1)[0] || ""
                    root.lastLine = pick.replace(/^\d\d:\d\d:\d\d\s+[^:]+:\s*/, "")
                }
            }
        }
    }

    // ---- closes itself once the unit stays up ----
    Process { id: check; command: ["systemctl", "--user", "is-active", "-q", root.unit]; onExited: (code) => { if (code === 0) { if (!up.running) up.start() } else up.stop() } }
    Timer { interval: 1500; running: !root.preview; repeat: true; onTriggered: check.running = true }
    Timer { id: up; interval: 3000; onTriggered: confirm.running = true }
    Process { id: confirm; command: ["systemctl", "--user", "is-active", "-q", root.unit]; onExited: (code) => { if (code === 0) Qt.quit() } }
    Timer { id: watchdog; interval: 12000; onTriggered: if (root.state === "starting") root.state = "failed" }

    // ≤ 15 fps breathing of the broken eclipse (a Timer, not a Qt animation — see common/Ambient.qml)
    property real t: 0
    Timer { interval: 66; running: true; repeat: true; onTriggered: root.t += 0.066 }

    PanelWindow {
        id: win
        WlrLayershell.namespace: "halo-rescue"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: root.ink
        readonly property real u: Math.min(width / 1440, height / 900)
        function px(v) { return v * u }
        readonly property real ox: (width - px(1440)) / 2
        readonly property real oy: (height - px(900)) / 2

        // background: a faint violet lens + the horizon arc
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: 0; color: root.ink }
                GradientStop { position: 0.55; color: Qt.rgba(0.16, 0.14, 0.32, 1) }
                GradientStop { position: 1; color: root.ink }
            }
            opacity: 0.8
        }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                strokeColor: Qt.alpha(root.glow, 0.45); strokeWidth: 1
                fillGradient: LinearGradient {
                    x1: 0; y1: win.oy + win.px(600); x2: 0; y2: win.height
                    GradientStop { position: 0; color: Qt.alpha(root.haze, 0.95) }
                    GradientStop { position: 1; color: Qt.alpha(root.night, 0.9) }
                }
                startX: -win.px(40); startY: win.oy + win.px(632)
                PathQuad { x: win.width + win.px(40); y: win.oy + win.px(632); controlX: win.width / 2; controlY: win.oy + win.px(568) }
                PathLine { x: win.width + win.px(40); y: win.height + 2 }
                PathLine { x: -win.px(40); y: win.height + 2 }
                PathLine { x: -win.px(40); y: win.oy + win.px(632) }
            }
        }

        Item {
            x: win.ox; y: win.oy; width: win.px(1440); height: win.px(900)

            // corners
            Text { x: win.px(40); y: win.px(34); text: "[!]"; font.family: root.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(20); color: root.alarmSoft }
            Text { x: win.px(36); y: win.px(46); text: "SHELL"; font.family: root.display; font.weight: Font.Black; font.pixelSize: win.px(96); font.letterSpacing: -win.px(96) * 0.06; color: root.glow }
            Text { anchors.right: parent.right; anchors.rightMargin: win.px(40); y: win.px(34); text: "[!]"; font.family: root.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(20); color: root.alarmSoft }
            Text { anchors.right: parent.right; anchors.rightMargin: win.px(38); y: win.px(46); text: "DOWN."; font.family: root.display; font.weight: Font.Black; font.pixelSize: win.px(96); font.letterSpacing: -win.px(96) * 0.06; color: root.glow }
            Column {
                x: win.px(40); y: win.px(186)
                Text { text: "RESCUE · its own quickshell process"; font.family: root.mono; font.pixelSize: win.px(11); lineHeight: 1.45; color: root.soft }
                Text { text: "it cannot break with the shell"; font.family: root.mono; font.pixelSize: win.px(11); lineHeight: 1.45; color: root.soft }
            }
            Column {
                anchors.right: parent.right; anchors.rightMargin: win.px(40); y: win.px(186)
                Text { anchors.right: parent.right; text: root.unit + " · " + (root.state === "starting" ? "starting…" : "failed"); font.family: root.mono; font.pixelSize: win.px(11); lineHeight: 1.45; color: root.soft }
                Text {
                    anchors.right: parent.right
                    text: root.count ? "systemd gave up after " + root.count + " crashes" + (root.span ? " in " + root.span + " s" : "") : "systemd gave up restarting it"
                    font.family: root.mono; font.pixelSize: win.px(11); lineHeight: 1.45; color: root.soft
                }
            }

            // the broken eclipse
            Item {
                id: ecl
                x: win.px(720) - width / 2; y: win.px(360) - height / 2
                width: win.px(260); height: width
                readonly property real b: 0.5 + 0.5 * Math.sin(root.t * 2 * Math.PI / 4)
                Shape {   // dashed outer ring
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Qt.alpha(root.alarmSoft, 0.45); strokeWidth: 1; fillColor: "transparent"
                        strokeStyle: ShapePath.DashLine; dashPattern: [2, 3]
                        PathAngleArc { centerX: ecl.width / 2; centerY: ecl.height / 2; radiusX: win.px(126); radiusY: win.px(126); startAngle: 0; sweepAngle: 360 }
                    }
                }
                Shape {   // red light around the disc
                    anchors.fill: parent
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: ecl.width / 2; centerY: ecl.height / 2; centerRadius: win.px(122)
                            focalX: ecl.width / 2; focalY: ecl.height / 2
                            GradientStop { position: 0.72; color: Qt.alpha(root.alarm, 0.0) }
                            GradientStop { position: 0.76; color: Qt.alpha(root.alarm, 0.35 + 0.15 * ecl.b) }
                            GradientStop { position: 1.0; color: Qt.alpha(root.alarm, 0) }
                        }
                        PathAngleArc { centerX: ecl.width / 2; centerY: ecl.height / 2; radiusX: win.px(122); radiusY: win.px(122); startAngle: 0; sweepAngle: 360 }
                    }
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: win.px(186); height: width; radius: width / 2
                    color: "#000000"; border.width: Math.max(1, win.px(1.5)); border.color: root.alarmSoft
                    Text { anchors.horizontalCenter: parent.horizontalCenter; y: win.px(46); text: root.count || "!"; font.family: root.display; font.weight: Font.Black; font.pixelSize: win.px(66); color: root.glow }
                    Text { anchors.horizontalCenter: parent.horizontalCenter; y: win.px(118); text: root.count === 1 ? "CRASH" : "CRASHES"; font.family: root.mono; font.pixelSize: win.px(10); font.letterSpacing: win.px(2.4); color: root.alarmSoft }
                }
            }

            // last line in the journal
            Text { anchors.horizontalCenter: parent.horizontalCenter; y: win.px(513); text: "LAST LINE IN THE JOURNAL"; font.family: root.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: root.soft }
            Rectangle {
                x: win.px(310); y: win.px(536); width: win.px(820); height: win.px(54)
                color: Qt.alpha(root.night, 0.85); border.width: 1; border.color: Qt.alpha(root.alarmSoft, 0.55)
                Rectangle { x: win.px(23); anchors.verticalCenter: parent.verticalCenter; width: win.px(12); height: width; color: "transparent"; border.width: 1; border.color: root.alarmSoft }
                Text {
                    x: win.px(51); anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - win.px(20); elide: Text.ElideRight
                    text: root.lastLine || "(the journal has nothing for " + root.unit + ")"
                    font.family: root.mono; font.pixelSize: win.px(12.5); color: root.glow
                }
            }

            // the three actions
            Row {
                x: win.px(310); y: win.px(640)
                spacing: win.px(12)
                Repeater {
                    model: [["R", "Retry", "reset the failure and start the shell again"],
                            ["S", "Safe mode", "only bar, notifications, launcher and OSD · `halo safe off` later"],
                            ["L", root.showLog ? "Hide log" : "Log", "the journal here, K in kitty · SUPER+CTRL+ALT+R restarts from anywhere"]]
                    Rectangle {
                        id: card
                        required property var modelData
                        required property int index
                        width: win.px(265); height: win.px(148)
                        color: cm.containsMouse ? Qt.alpha(root.peri, 0.14) : Qt.alpha(root.night, 0.75)
                        border.width: 1; border.color: root.sel === card.index ? root.glow : Qt.alpha(root.glow, 0.35)
                        Text { x: win.px(20); y: win.px(20); text: "[" + card.modelData[0] + "]"; font.family: root.mono; font.pixelSize: win.px(10.5); color: root.soft }
                        Text { x: win.px(19); y: win.px(38); text: card.modelData[1]; font.family: root.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(30); font.letterSpacing: -win.px(30) * 0.05; color: root.glow }
                        Text { x: win.px(20); y: win.px(82); width: parent.width - win.px(36); wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight; text: card.modelData[2]; font.family: root.mono; font.pixelSize: win.px(11); lineHeight: 1.4; color: root.soft }
                        MouseArea { id: cm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { root.sel = card.index; root.act(card.index) } }
                    }
                }
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter; y: win.px(857)
                text: root.note || (root.state === "starting" ? "starting " + root.unit + "… this closes by itself once it stays up for 3 s"
                                    : root.state === "failed" ? "it crashed again · try safe mode, or read the log"
                                    : "closes by itself once the shell stays up for 3 s · the lock screen is a separate process and still works")
                font.family: root.mono; font.pixelSize: win.px(11); color: root.state === "failed" ? root.alarmSoft : root.soft
            }
            Text {
                visible: !!root.fallback
                anchors.horizontalCenter: parent.horizontalCenter; y: win.px(812)
                text: "B · back to the old shell (" + root.fallback.replace(".service", "") + ") for now"
                font.family: root.mono; font.pixelSize: win.px(11); color: root.muted
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.toFallback() }
            }

            // the log (14b)
            Rectangle {
                visible: root.showLog
                x: win.px(815); y: win.px(251); width: win.px(600); height: win.px(264)
                color: root.night; border.width: 1; border.color: Qt.alpha(root.glow, 0.45)
                Text { x: win.px(13); y: win.px(8); text: "journalctl --user -u " + root.unitName + " -n 40 · ↑ ↓ scroll · k kitty · esc"; font.family: root.mono; font.pixelSize: win.px(10); color: root.soft }
                Rectangle { y: win.px(27); width: parent.width; height: 1; color: Qt.alpha(root.glow, 0.2) }
                ListView {
                    id: logList
                    x: win.px(13); y: win.px(36); width: parent.width - win.px(26); height: parent.height - y - win.px(10)
                    clip: true; boundsBehavior: Flickable.StopAtBounds
                    model: root.logLines
                    Component.onCompleted: positionViewAtEnd()
                    onCountChanged: positionViewAtEnd()
                    delegate: Text {
                        required property string modelData
                        width: logList.width; wrapMode: Text.WrapAnywhere
                        text: modelData
                        font.family: root.mono; font.pixelSize: win.px(11); lineHeight: 1.35
                        color: /error|fail|abort|segfault/i.test(modelData) ? root.alarmSoft : root.glow
                    }
                }
            }
        }

        Item {
            anchors.fill: parent
            focus: true
            Keys.onPressed: (e) => {
                const k = e.key
                if (k === Qt.Key_R) { root.sel = 0; root.act(0) }
                else if (k === Qt.Key_S) { root.sel = 1; root.act(1) }
                else if (k === Qt.Key_L) { root.sel = 2; root.act(2) }
                else if (k === Qt.Key_K && root.showLog) root.kitty()
                else if (k === Qt.Key_B) root.toFallback()
                else if (k === Qt.Key_Left || k === Qt.Key_Backtab) root.sel = (root.sel + 2) % 3
                else if (k === Qt.Key_Right || k === Qt.Key_Tab) root.sel = (root.sel + 1) % 3
                else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) root.act(root.sel)
                else if (k === Qt.Key_Down && root.showLog) logList.flick(0, -800)
                else if (k === Qt.Key_Up && root.showLog) logList.flick(0, 800)
                else if (k === Qt.Key_Escape) { if (root.showLog) root.showLog = false; else Qt.quit() }
                else return
                e.accepted = true
            }
        }
    }
}
