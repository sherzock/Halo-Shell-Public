// SDDM greeter "halo" (2026-11-25, phase 8): the HALO lock (mockup 09, lock/Lock.qml) as the login screen —
// the end of the boot chain (GRUB's point of light → Plymouth's eclipse → this eclipse, same place, same black).
// Self-contained: SDDM runs it as its own user with plain QtQuick (no Quickshell, no common/), so colours are
// literal (the dark tokens of common/Theme.qml) and the fonts are files next to it (make-boot.py copies them).
// Instead of weather / battery / next event / music: host + user (top), session · power · user (bottom).
// Keys: type the password anywhere · ⏎ log in · Esc clears · F2 next session · Tab next user ·
//   F10 suspend · F11 reboot · F12 power off.
// theme.conf (make-boot.py): mode (dark | light: the theme's, 2026-11-25 — the user wants the login to follow it,
// like the lock does: paper ground, ink text, ink disc with an accent ring and accent light), peri, lilac
// (the theme's accent), clock24.
// Preview: halo/boot/preview-sddm.sh (sddm-greeter-qt6 --test-mode; nothing logs in).
import QtQuick
import QtQuick.Shapes

Rectangle {
    id: root
    width: 1600; height: 1000
    color: light ? "#e9e9ee" : "#000000"

    function cs(k, d) { const v = config.stringValue(k); return v !== undefined && v !== "" ? v : d }
    readonly property bool light: cs("mode", "dark") === "light"
    readonly property color glow: light ? "#141418" : "#f4f2ff"
    readonly property color soft: light ? "#2a2a33" : "#d6d3f0"
    readonly property color soft2: light ? "#33333d" : "#c9c6e6"
    readonly property color dim: light ? "#3c3c46" : "#a8a6c4"
    readonly property color faint: light ? "#6b6b79" : "#8e8ba8"
    readonly property color alarmSoft: light ? "#c4342c" : "#ffb4ae"
    readonly property color disc: light ? "#141418" : "#000000"
    readonly property color peri: cs("peri", "#6b6ef5")
    readonly property color lilac: cs("lilac", "#c9c4ff")
    readonly property bool clock24: cs("clock24", "false") === "true"

    readonly property real u: Math.min(width / 1440, height / 900)     // 1 mockup px
    function px(v) { return v * u }
    readonly property real ox: (width - px(1440)) / 2
    readonly property real oy: (height - px(900)) / 2

    FontLoader { id: fDisplay; source: "fonts/InterTight-ExtraBold.ttf" }
    FontLoader { id: fBold; source: "fonts/InterTight-Bold.ttf" }
    FontLoader { id: fMono; source: "fonts/JetBrainsMono-Regular.ttf" }
    FontLoader { id: fSerif; source: "fonts/InstrumentSerif-Regular.ttf" }
    readonly property string display: fDisplay.status === FontLoader.Ready ? fDisplay.name : "Inter Tight"
    readonly property string mono: fMono.status === FontLoader.Ready ? fMono.name : "monospace"
    readonly property string serif: fSerif.status === FontLoader.Ready ? fSerif.name : "serif"

    // ---- users / sessions ----
    Repeater { id: users; model: userModel; delegate: Item { required property string name; readonly property string n: name } }
    Repeater { id: sessions; model: sessionModel; delegate: Item { required property string name; readonly property string n: name } }
    property int userIdx: -1
    // demoUser (theme.conf, 2026-11-25): preview-sddm.sh with HALO_DEMO=1 sets it for the README's captures
    readonly property string user: cs("demoUser", "") || (userIdx >= 0 && users.count > userIdx ? users.itemAt(userIdx).n
                                  : (userModel.lastUser || (users.count > 0 ? users.itemAt(0).n : "")))
    function nextUser() {
        if (users.count < 2) return
        let i = userIdx >= 0 ? userIdx : 0
        for (let k = 0; k < users.count; k++) if (users.itemAt(k).n === user) i = k
        userIdx = (i + 1) % users.count
        pass = ""; failMsg = ""
    }
    property int session: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0
    readonly property string sessionName: {
        const it = sessions.count > session ? sessions.itemAt(session) : null
        return it ? it.n.toLowerCase().replace(/\s*\(.*\)$/, "") : ""
    }
    function nextSession() { if (sessions.count > 0) session = (session + 1) % sessions.count }

    // ---- auth ----
    property string pass: ""
    property bool busy: false
    property int attempts: 0
    property string failMsg: ""
    property string phase: ""          // "" | bad | ok
    signal failed()
    function submit() {
        if (busy || phase === "ok" || pass === "") return
        busy = true; failMsg = ""; phase = ""
        sddm.login(user, pass, session)
    }
    Connections {
        target: sddm
        function onLoginFailed() { root.busy = false; root.pass = ""; root.attempts++; root.phase = "bad"; root.failed() }
        function onLoginSucceeded() { root.busy = false; root.phase = "ok"; out.start() }
    }
    Timer { running: root.busy; interval: 20000; onTriggered: { root.busy = false; root.pass = ""; root.failMsg = "no answer"; root.phase = "bad"; root.failed() } }

    // ---- time: the breath (4 s) and the caret, at 30 fps at most ----
    property real t: 0
    NumberAnimation on t { from: 0; to: 4000; duration: 4000000; loops: Animation.Infinite }
    readonly property real breath: 0.5 - 0.5 * Math.cos(2 * Math.PI * t / 4)
    property date now: new Date()
    Timer { interval: 1000; running: true; repeat: true; onTriggered: root.now = new Date() }
    readonly property string timeText: Qt.formatTime(now, clock24 ? "HH:mm" : "h:mm")
    readonly property string dateText: Qt.locale("en_US").toString(now, "dddd, MMMM d")

    // ---- leaving: the eclipse grows over everything ----
    property real open: 0
    NumberAnimation { id: out; target: root; property: "open"; to: 1; duration: 900; easing.type: Easing.InCubic }

    Item {
        x: root.ox; y: root.oy; width: root.px(1440); height: root.px(900)

        Item {
            id: ui
            anchors.fill: parent
            opacity: 1 - Math.min(1, root.open * 2.2)

            Column {   // top left
                x: root.px(40); y: root.px(36)
                Text { text: "SESSION LOGIN"; font.family: root.mono; font.pixelSize: root.px(11); lineHeightMode: Text.FixedHeight; lineHeight: root.px(18.7); color: root.soft2 }
                Text { text: "HOST " + ((sddm.hostName || "").toLowerCase() || "—") + " · USER " + root.user; font.family: root.mono; font.pixelSize: root.px(11); lineHeightMode: Text.FixedHeight; lineHeight: root.px(18.7); color: root.soft2 }
            }
            Column {   // top right
                anchors.right: parent.right; anchors.rightMargin: root.px(40); y: root.px(36)
                Text { anchors.right: parent.right; text: "SESSION " + (root.sessionName || "—"); font.family: root.mono; font.pixelSize: root.px(11); lineHeightMode: Text.FixedHeight; lineHeight: root.px(18.7); color: root.soft2 }
                Text { anchors.right: parent.right; text: "F2 session" + (users.count > 1 ? " · TAB user" : ""); font.family: root.mono; font.pixelSize: root.px(11); lineHeightMode: Text.FixedHeight; lineHeight: root.px(18.7); color: root.soft2 }
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.px(96) - root.px(120) * 0.12
                text: root.timeText
                font.family: root.display; font.weight: Font.ExtraBold; font.pixelSize: root.px(120); font.letterSpacing: -root.px(120) * 0.06
                lineHeight: 0.9
                color: root.glow
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                y: root.px(96) + root.px(108) + root.px(10)
                text: root.dateText
                font.family: root.serif; font.pixelSize: root.px(24); color: root.soft
            }

            // the box
            Item {
                id: box
                x: root.px(420); y: root.px(610); width: root.px(600); height: root.px(104)
                transform: Translate { id: shakeT }
                Connections { target: root; function onFailed() { shake.restart() } }
                SequentialAnimation {
                    id: shake
                    NumberAnimation { target: shakeT; property: "x"; to: -root.px(10); duration: 80 }
                    NumberAnimation { target: shakeT; property: "x"; to: root.px(9); duration: 80 }
                    NumberAnimation { target: shakeT; property: "x"; to: -root.px(6); duration: 80 }
                    NumberAnimation { target: shakeT; property: "x"; to: root.px(4); duration: 80 }
                    NumberAnimation { target: shakeT; property: "x"; to: 0; duration: 80 }
                }
                Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: root.phase === "bad" ? root.alarmSoft : root.glow }
                Row {
                    anchors.centerIn: parent
                    spacing: root.px(22)
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter
                        width: root.px(14); height: width
                        color: root.phase === "ok" ? root.glow : "transparent"
                        border.width: Math.max(1, root.px(1.5)); border.color: root.glow
                    }
                    Row {
                        visible: root.pass === "" && !root.busy && root.phase !== "ok"
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: root.px(6)
                        Text { text: "love?"; font.family: root.display; font.weight: Font.Bold; font.pixelSize: root.px(44); font.letterSpacing: -root.px(44) * 0.03; color: root.faint }
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: root.px(2); height: root.px(34); color: root.lilac; visible: Math.floor(root.t) % 2 === 0 }
                    }
                    Row {
                        visible: root.pass !== "" || root.busy
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: root.px(8)
                        Repeater {
                            model: Math.min(root.pass.length, 16)
                            Rectangle {
                                width: root.px(12); height: width; radius: width / 2
                                opacity: root.busy ? 0.45 + 0.55 * root.breath : 1
                                gradient: Gradient { GradientStop { position: 0; color: root.light ? root.peri : "#ffffff" } GradientStop { position: 0.85; color: root.light ? root.glow : root.lilac } }
                            }
                        }
                    }
                }
                Text {
                    y: parent.height + root.px(14)
                    text: root.phase === "bad" ? "not quite · " + root.attempts + (root.attempts === 1 ? " attempt" : " attempts") + (root.failMsg ? " · " + root.failMsg : "")
                        : root.phase === "ok" ? "welcome back." : root.busy ? "checking…"
                        : root.pass ? root.pass.length + " chars" : "type to begin"
                    font.family: root.mono; font.pixelSize: root.px(11); color: root.phase === "bad" ? root.alarmSoft : root.dim
                }
                Text { anchors.right: parent.right; y: parent.height + root.px(14); text: "enter · log in"; font.family: root.mono; font.pixelSize: root.px(11); color: root.dim }
            }

            // bottom: session · power · user
            Repeater {
                model: [["Session", (root.sessionName || "—") + " · F2", "left"],
                        ["Power", [sddm.canSuspend ? "F10 suspend" : "", sddm.canReboot ? "F11 reboot" : "", sddm.canPowerOff ? "F12 off" : ""].filter(s => s).join(" · "), "center"],
                        ["User", root.user + (users.count > 1 ? " · TAB" : ""), "right"]]
                Column {
                    id: bc
                    required property var modelData
                    y: root.px(834)
                    x: bc.modelData[2] === "left" ? root.px(40) : bc.modelData[2] === "right" ? parent.width - width - root.px(40) : (parent.width - width) / 2
                    Text { anchors.horizontalCenter: bc.modelData[2] === "center" ? parent.horizontalCenter : undefined; anchors.right: bc.modelData[2] === "right" ? parent.right : undefined; text: bc.modelData[0]; font.family: root.display; font.pixelSize: root.px(13); color: root.soft }
                    Text { anchors.horizontalCenter: bc.modelData[2] === "center" ? parent.horizontalCenter : undefined; anchors.right: bc.modelData[2] === "right" ? parent.right : undefined; text: bc.modelData[1]; font.family: root.display; font.weight: Font.Bold; font.pixelSize: root.px(13); color: root.glow }
                }
            }
        }

        // the eclipse (Eclipse.qml's two glows + ring), breathing; it opens over everything on success
        Item {
            id: ecl
            readonly property real r: root.px(85) * (1 + 13 * root.open)
            x: root.px(720) - width / 2; y: root.px(455) - height / 2
            width: 2 * (r + root.px(220)); height: width
            Shape {
                anchors.fill: parent
                ShapePath {
                    strokeColor: "transparent"
                    fillGradient: RadialGradient {
                        centerX: ecl.width / 2; centerY: ecl.height / 2; centerRadius: ecl.width / 2
                        focalX: ecl.width / 2; focalY: ecl.height / 2
                        GradientStop { position: 0; color: "transparent" }   // inside: under the disc
                        GradientStop { position: ecl.r / (ecl.width / 2); color: root.light ? Qt.alpha(root.peri, 0.45 + 0.15 * root.breath) : Qt.rgba(0.92, 0.91, 1, 0.6 + 0.2 * root.breath) }
                        GradientStop { position: Math.min(1, (ecl.r + root.px(32 + 18 * root.breath)) / (ecl.width / 2)); color: Qt.alpha(root.peri, (root.light ? 0.16 : 0.28) + 0.12 * root.breath) }
                        GradientStop { position: 1; color: "transparent" }
                    }
                    startX: 0; startY: 0
                    PathLine { x: ecl.width; y: 0 }
                    PathLine { x: ecl.width; y: ecl.height }
                    PathLine { x: 0; y: ecl.height }
                    PathLine { x: 0; y: 0 }
                }
            }
            Rectangle {
                anchors.centerIn: parent
                width: 2 * ecl.r; height: width; radius: width / 2
                color: root.disc
                border.width: Math.max(1, root.px(1.5)); border.color: root.light ? root.peri : (root.breath > 0.5 ? "#ffffff" : root.glow)
                antialiasing: true
            }
        }
    }

    // ---- keyboard: typed anywhere ----
    Item {
        id: keys
        anchors.fill: parent
        focus: true
        Component.onCompleted: forceActiveFocus()
        Timer { interval: 500; repeat: true; running: !keys.activeFocus && root.phase !== "ok"; onTriggered: keys.forceActiveFocus() }
        Keys.onPressed: (e) => {
            if (e.key === Qt.Key_F10 && sddm.canSuspend) sddm.suspend()
            else if (e.key === Qt.Key_F11 && sddm.canReboot) sddm.reboot()
            else if (e.key === Qt.Key_F12 && sddm.canPowerOff) sddm.powerOff()
            else if (e.key === Qt.Key_F2) root.nextSession()
            else if (e.key === Qt.Key_Tab) root.nextUser()
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) root.submit()
            else if (root.busy || root.phase === "ok") { }
            else if (e.key === Qt.Key_Backspace) { root.pass = (e.modifiers & Qt.ControlModifier) ? "" : root.pass.slice(0, -1); root.phase = "" }
            else if (e.key === Qt.Key_Escape) { root.pass = ""; root.phase = "" }
            else if (e.text && e.text.length > 0 && e.text.charCodeAt(0) >= 32 && !(e.modifiers & Qt.ControlModifier)) { root.pass += e.text; root.phase = "" }
            e.accepted = true
        }
    }
    MouseArea { anchors.fill: parent; z: -1; onPressed: keys.forceActiveFocus() }
}
