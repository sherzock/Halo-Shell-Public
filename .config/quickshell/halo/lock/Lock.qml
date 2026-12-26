// Lock (2026-11-24): the HALO session lock, mockup 09 ("□ love?"). Its own short-lived process, never part
// of the shell: tools/lock.sh runs `quickshell -n -p …/halo/lock/shell.qml`, so restarting the shell can
// never touch a lock. Behaviour and safety ported from the old lock/shell.qml:
//   - auth: PAM service "hyprlock" (auth include login), the same as hyprlock. Nothing here can unlock
//     without PAM saying yes; empty input is ignored.
//   - once the session is really locked (WlSessionLock.secure) it touches $XDG_RUNTIME_DIR/halo-lock.locked;
//     lock.sh waits for that and falls back to hyprlock if it never comes, or if this process ends any way
//     other than an unlock (exit 0). Hyprland has misc.allow_session_lock_restore for that.
//   - the keyboard is taken back every 0.5 s if lost (after resume outputs can be re-created); the cursor
//     hides while idle and shows when the mouse moves.
// Look (Lock.dc.html, every number in mockup px, 1440×900): pure black + grain .12, HUD corners in mono,
// the 120 px clock, the breathing eclipse with its bubbles and crescent, the 600×104 box with the 14 px
// square: "love?" + caret when empty, glowing dots while typing, red border + shake when PAM says no.
// Bottom: next event · playing · notifications held (the shell writes them to hypr-notifications.json).
// Unlock: the box's square fills, the eclipse grows ×14 (.9 s) until it is the whole screen, then a
// white → peri light with "welcome back." fades (1.4 s) into the desktop as it was when you locked
// (lock.sh snapshots it per output: $XDG_RUNTIME_DIR/halo-lock-snap-<output>.jpg, 0600, removed after).
// Motion: one Ambient clock at 30 fps for the breath, drift and grain; nothing else redraws.
// Light mode (2026-11-25, the user: the lock stayed dark): the same screen on paper (Theme.inkLock), ink text,
// the eclipse an ink disc ringed in the accent (as GRUB / SDDM in light), dots and bubbles in the accent.
// Colours live in `pal` below; "welcome back." keeps its white → peri light in both modes.
// LOCK_PREVIEW=SECONDS: the same screen in plain overlay windows (no session lock, no PAM): F5 plays the
// unlock, F6 a wrong password, Esc quits — for screenshots and design work. LOCK_PREVIEW_UNLOCK=SECONDS (with
// LOCK_PREVIEW) plays the unlock by itself after that long — the README video, with no key pressed (2026-11-25).
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pam
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import "../common"

Scope {
    id: root

    readonly property int previewSecs: Number(Quickshell.env("LOCK_PREVIEW") || 0)
    readonly property bool preview: previewSecs > 0
    readonly property string user: Sys.demo ? Sys.demoUser : Quickshell.env("USER") || ""
    // settings (2026-11-26): lock.text replaces "love?" (10 characters at most, the box is fixed); lock.show_user
    // false hides the user name in the top-left corner (PAM still gets it)
    readonly property string prompt: String((Sys.settings.lock || {}).text || "").trim().slice(0, 10) || "love?"
    readonly property bool showUser: (Sys.settings.lock || {}).show_user !== false
    property string host: ""
    Process {
        running: true
        command: ["cat", "/etc/hostname"]
        stdout: StdioCollector { onStreamFinished: root.host = text.trim().toLowerCase() }
    }

    Ambient { id: amb; running: !root.done }

    // ================= auth =================
    property string pass: ""
    // Stray keys (2026-11-26, the user: keys in the password they never typed). Keys pressed to wake the
    // screen (screen off, screensaver, dim) reach the lock too, and a key still held when it appears repeats.
    // So: no text from auto-repeat or with Super held; nothing in the first 0.4 s; and when hypridle sees you
    // back after ≥ 15 s idle (tools/idle-resume.sh writes halo-idle-resume) whatever was typed is cleared and
    // keys are ignored for 0.4 s more. Backspace and Enter are never filtered.
    property real dropUntil: Date.now() + 400
    function wake() {
        if (phase === "ok" || busy) return
        pass = ""
        if (phase === "bad") phase = "idle"
        dropUntil = Date.now() + 400
    }
    property bool busy: false
    property int attempts: 0
    property string phase: "idle"      // idle | bad | ok
    signal failed()

    function submit() {
        if (busy || phase === "ok" || pass === "") return
        busy = true
        if (preview) { previewCheck.restart(); return }
        pam.start()
    }
    function fail(msg) {
        busy = false
        pass = ""
        attempts++
        phase = "bad"
        failMsg = msg || ""
        failed()
    }
    property string failMsg: ""
    PamContext {
        id: pam
        config: "hyprlock"
        user: root.user
        onPamMessage: if (responseRequired) respond(root.pass)
        onCompleted: (result) => {
            if (result === PamResult.Success) { root.busy = false; root.unlock(); return }
            root.fail(message && messageIsError ? message.toLowerCase() : "")
        }
        onError: (err) => root.fail("pam error: " + PamError.toString(err))
    }
    // Fingerprint (2026-11-26, as caelestia): when fprintd has a finger enrolled for this user, a second PAM
    // context (lock/pam/halo-fprint: pam_fprintd only) listens beside the password one; either unlocks.
    // A miss or a timeout starts it again (up to 6 times, then the password only). Nothing without a reader.
    property bool fprint: false
    property int fprintTries: 0
    Process {
        id: fprintCheck
        running: !root.preview
        command: ["sh", "-c", "command -v fprintd-list >/dev/null && fprintd-list \"$1\" 2>/dev/null | grep -q '#[0-9]'", "sh", root.user]
        onExited: (code) => { if (code === 0) { root.fprint = true; fprintPam.start() } }
    }
    PamContext {
        id: fprintPam
        config: "halo-fprint"
        configDirectory: Qt.resolvedUrl("pam").toString().replace("file://", "")
        user: root.user
        onCompleted: (result) => {
            if (result === PamResult.Success) { if (root.phase !== "ok") root.unlock(); return }
            if (root.phase !== "ok" && ++root.fprintTries < 6) fprintRetry.restart()
            else root.fprint = false
        }
        onError: root.fprint = false
    }
    Timer { id: fprintRetry; interval: 800; onTriggered: if (root.phase !== "ok") fprintPam.start() }
    Timer { id: previewCheck; interval: 600; onTriggered: { root.busy = false; root.unlock() } }

    // ---------- unlock: 0 → 1 drive every screen ----------
    property bool done: false
    property real open: 0          // eclipse ×1 → ×14, the text goes
    property real light: 0         // the welcome light
    property real reveal: 0        // the light gives way to the desktop
    // ---------- lock: the desktop dissolves into the lock (2026-12-11) ----------
    // the snapshot lock.sh took a moment ago is shown first and the black ground comes in over it through a
    // burst of grain (heaviest halfway) — no hard cut from the desktop to black. Reduce motion: a short fade.
    // 2026-12-11 (the user: not smooth at the start, the grain wants colour): it starts once the snapshot is
    // decoded (it used to start on a timer and the picture could pop in mid-fade), the grain is loaded from the
    // first frame (it was created as the burst began: a hitch), it flickers at 24 steps/s instead of 8, and it
    // is tinted in the accent over a haze of the wallpaper's light, like the rest of HALO.
    property real enter: 0
    NumberAnimation {
        id: intro
        target: root; property: "enter"; to: 1; duration: Sys.still ? 250 : 1100
        easing.type: Easing.BezierSpline; easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1]
    }
    function begin() { if (enter === 0 && !intro.running) Qt.callLater(() => intro.start()) }
    Timer { interval: 500; running: true; onTriggered: root.begin() }   // no snapshot: start anyway
    function unlock() {
        if (phase === "ok") return
        phase = "ok"
        pass = ""
        Sys.sound("unlock")   // 2026-11-26: timed to this outro (tools/make-sounds.py), so it starts with it
        outro.start()
    }
    function release() {
        done = true
        if (preview) { Qt.quit(); return }
        lock.locked = false
        Qt.quit()                       // exit 0 = unlocked on purpose (lock.sh reads it)
    }
    SequentialAnimation {
        id: outro
        PauseAnimation { duration: 200 }                 // the square fills first
        NumberAnimation { target: root; property: "open"; to: 1; duration: 900; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.6, 0, 0.2, 1, 1, 1] }
        NumberAnimation { target: root; property: "light"; to: 1; duration: 220; easing.type: Easing.OutQuad }
        PauseAnimation { duration: 450 }
        NumberAnimation { target: root; property: "reveal"; to: 1; duration: 1400; easing.type: Easing.InOutQuad }
        ScriptAction { script: root.release() }
    }

    // ================= data =================
    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property bool clock24: (Sys.cfg("bar") || {}).clock24 === true
    readonly property string timeText: clock24 ? Qt.formatTime(clock.date, "HH:mm")
                                              : ((clock.date.getHours() + 11) % 12 + 1) + ":" + Qt.formatTime(clock.date, "mm")
    readonly property string dateText: Qt.locale("en_US").toString(clock.date, "dddd, MMMM d")

    readonly property var batt: UPower.displayDevice
    readonly property string battText: {
        if (!batt || !batt.ready || batt.isLaptopBattery === false || !(batt.percentage > 0)) return ""
        const st = batt.state === UPowerDeviceState.Charging ? "charging"
                 : batt.state === UPowerDeviceState.FullyCharged || !UPower.onBattery ? "on AC" : "on battery"
        return "BAT " + Math.round(batt.percentage * 100) + "% · " + st
    }
    // lock-info.sh prints `<span alpha="58%">LABEL</span> value` (hyprlock markup): keep the value
    function infoValue(t) {
        const m = /<span[^>]*>[^<]*<\/span>\s*(.*)/.exec((t || "").trim())
        return m ? m[1].replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, "\"").replace(/&#x27;/g, "'").replace(/&amp;/g, "&").trim() : ""
    }
    property string weather: ""
    property string next: ""
    Proc { part: "lock"; quietExit: true;
        id: weatherProc
        command: [Sys.hyprScripts + "/lock-info.sh", "weather"]
        stdout: StdioCollector { onStreamFinished: { const v = root.infoValue(text); root.weather = v ? "WEATHER " + v.toLowerCase() : "" } }
    }
    Proc { part: "lock"; quietExit: true;
        id: nextProc
        command: [Sys.hyprScripts + "/lock-info.sh", "next"]
        stdout: StdioCollector { onStreamFinished: root.next = root.infoValue(text) }
    }
    Timer {
        interval: 60000; running: !root.done; repeat: true; triggeredOnStart: true
        onTriggered: { if (!weatherProc.running) weatherProc.running = true; if (!nextProc.running) nextProc.running = true }
    }
    // music: the playing player, else the first paused one
    readonly property var player: {
        let paused = null
        for (const p of Mpris.players.values) {
            if (p.isPlaying) return p
            if (!paused && p.playbackState === MprisPlaybackState.Paused) paused = p
        }
        return paused
    }
    readonly property string music: player && player.trackTitle ? player.trackTitle + (player.trackArtist ? " — " + player.trackArtist : "") : ""
    // notifications: the shell keeps $XDG_RUNTIME_DIR/hypr-notifications.json {count, dnd, held}
    FileView { path: Sys.run + "/halo-idle-resume"; watchChanges: true; printErrors: false; onFileChanged: root.wake() }
    FileView { id: notifFile; path: Sys.run + "/hypr-notifications.json"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    readonly property var notif: { try { return JSON.parse(notifFile.text()) } catch (e) { return {} } }
    readonly property string notifText: notif.held > 0 ? notif.held + " held" : notif.count > 0 ? notif.count + " in the centre" : ""

    // ================= the lock =================
    WlSessionLock {
        id: lock
        locked: !root.preview
        onSecureChanged: if (secure) Quickshell.execDetached(["touch", Sys.run + "/halo-lock.locked"])
        WlSessionLockSurface {
            id: surf
            color: "black"
            Face { anchors.fill: parent; screenRef: surf.screen }
        }
    }
    Variants {
        model: root.preview ? Quickshell.screens : []
        PanelWindow {
            id: pv
            required property var modelData
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "halo-lock-preview"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            color: "black"
            Face { anchors.fill: parent; screenRef: pv.modelData }
        }
    }
    Timer { running: root.preview; interval: root.previewSecs * 1000; onTriggered: Qt.quit() }
    Timer {
        running: root.preview && Number(Quickshell.env("LOCK_PREVIEW_UNLOCK") || 0) > 0
        interval: Number(Quickshell.env("LOCK_PREVIEW_UNLOCK") || 0) * 1000
        onTriggered: root.unlock()
    }

    // ================= one screen =================
    // the lock's colours per mode (see the header). The dark side's own tones (mockup 09) live only here, on purpose:
    // they are the lock's, not the theme's (2026-12-03)
    readonly property QtObject pal: QtObject {
        readonly property bool l: Theme.light
        readonly property color ground: l ? Theme.inkLock : Theme.black
        readonly property color fg: l ? Theme.glow : Theme.darkGlow
        readonly property color date: l ? Theme.soft : Theme.darkSoft
        readonly property color hint: l ? Qt.alpha(Theme.glow, 0.42) : "#8e8ba8"   // "love?", the safety line
        readonly property color meta: l ? Theme.muted : "#a8a6c4"       // status line, ⏎ unlock
        readonly property color caret: l ? Theme.peri : "#b9b4ff"
        readonly property color dotA: l ? Theme.peri : Theme.white
        readonly property color dotB: l ? Theme.haze : "#9a95ff"
        readonly property color bubble: l ? Theme.peri : Theme.bubble
        readonly property color orbDeep: "#2a2650"    // the "welcome back" orb's outer edge
    }
    component Face: Item {
        id: face
        property var screenRef: null
        // 2026-12-24: fitted to the tighter side (a 21:9 screen, a 4:3 one); on a portrait screen a 900×1440 frame,
        // the clock, eclipse and field centred in its height (oy) and the corners on the screen's edges
        readonly property real u: Sys.mockU(width, height)
        readonly property real oy: Math.max(0, (height - px(900)) / 2)
        function px(v) { return v * u }
        readonly property real cx: width / 2
        function drift(period, delay) { return -px(8) * amb.wave(period, -delay) }

        // the desktop as it was, under everything: what the welcome light fades into
        Image {
            anchors.fill: parent
            onStatusChanged: if (status === Image.Ready) root.begin()
            visible: root.reveal > 0 || root.enter < 1
            source: face.screenRef ? "file://" + Sys.run + "/halo-lock-snap-" + face.screenRef.name + ".jpg" : ""
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
        }
        // the lock's entrance: a burst of grain over the snapshot as the ground comes in (above everything)
        Item {
            anchors.fill: parent
            z: 100
            visible: root.enter < 1 && !Sys.still
            opacity: Math.sin(Math.PI * root.enter)
            // the wallpaper's light: the accent from the top, fading down
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.alpha(Theme.peri, 0.45) }
                    GradientStop { position: 0.55; color: Qt.alpha(Theme.haze, 0.22) }
                    GradientStop { position: 1; color: Qt.alpha(Theme.haze, 0.05) }
                }
            }
            Grain {
                anchors.fill: parent
                t: amb.t * 3
                strength: 0.6
                layer.enabled: true
                layer.effect: MultiEffect { colorization: 1; colorizationColor: Theme.peri2 }
            }
        }
        Item {
            id: dark
            anchors.fill: parent
            opacity: root.enter * (1 - root.reveal)
            Rectangle { anchors.fill: parent; color: root.pal.ground }
            Grain { anchors.fill: parent; t: amb.t; strength: 0.12 }

            // ---------- everything readable: goes when the eclipse opens ----------
            Item {
                id: ui
                anchors.fill: parent
                opacity: 1 - Math.min(1, root.open * 2.2)

                Column {   // top left
                    x: face.px(40); y: face.px(36)
                    Repeater {
                        model: ["SESSION LOCK", "HOST " + (root.host || "—") + (root.showUser ? " · USER " + root.user : "")]
                        Text { required property string modelData; text: modelData; font.family: Theme.mono; font.pixelSize: face.px(11); lineHeightMode: Text.FixedHeight; lineHeight: face.px(18.7); color: Theme.soft2 }
                    }
                }
                Column {   // top right
                    anchors { right: parent.right; rightMargin: face.px(40) }
                    y: face.px(36)
                    Repeater {
                        model: [root.weather, root.battText].filter(s => s)
                        Text { required property string modelData; anchors.right: parent.right; text: modelData; font.family: Theme.mono; font.pixelSize: face.px(11); lineHeightMode: Text.FixedHeight; lineHeight: face.px(18.7); color: Theme.soft2 }
                    }
                }

                // clock + date
                Text {
                    id: clockText
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: face.oy + face.px(96) - face.px(120) * 0.12
                    text: root.timeText
                    font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: face.px(120)
                    font.letterSpacing: -face.px(120) * 0.06
                    color: root.pal.fg
                    lineHeight: 0.9
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: face.oy + face.px(96) + face.px(108) + face.px(10)
                    text: root.dateText
                    font.family: Theme.serif; font.pixelSize: face.px(24); color: root.pal.date
                }

                // ---------- the box ----------
                Item {
                    id: boxWrap
                    x: face.cx - face.px(300); y: face.oy + face.px(610)
                    width: face.px(600); height: face.px(104)
                    transform: Translate { id: shakeT }
                    Connections { target: root; function onFailed() { shake.restart() } }
                    SequentialAnimation {   // lk-shake .4s
                        id: shake
                        NumberAnimation { target: shakeT; property: "x"; to: -face.px(10); duration: 80 }
                        NumberAnimation { target: shakeT; property: "x"; to: face.px(9); duration: 80 }
                        NumberAnimation { target: shakeT; property: "x"; to: -face.px(6); duration: 80 }
                        NumberAnimation { target: shakeT; property: "x"; to: face.px(4); duration: 80 }
                        NumberAnimation { target: shakeT; property: "x"; to: 0; duration: 80 }
                    }
                    Rectangle {
                        anchors.fill: parent
                        color: "transparent"
                        border.width: 1
                        border.color: root.phase === "bad" ? (root.pal.l ? Theme.alarm : Theme.alarmSoft) : root.pal.fg
                        Behavior on border.color { ColorAnimation { duration: 200 } }
                    }
                    Row {
                        anchors.centerIn: parent
                        spacing: face.px(22)
                        Rectangle {   // the square: fills when PAM says yes
                            anchors.verticalCenter: parent.verticalCenter
                            width: face.px(14); height: width
                            color: root.phase === "ok" ? root.pal.fg : "transparent"
                            border.width: face.px(1.5); border.color: root.pal.fg
                            Behavior on color { ColorAnimation { duration: 200 } }
                        }
                        Row {   // empty: love? + caret
                            visible: root.pass === "" && !root.busy && root.phase !== "ok"
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: face.px(6)
                            Text {
                                id: love
                                text: root.prompt
                                font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: face.px(44)
                                font.letterSpacing: -face.px(44) * 0.03
                                color: root.pal.hint
                            }
                            Rectangle {   // caret (the mockup's −12 px margin overlaps the "?" in Inter Tight: kept clear)
                                anchors.verticalCenter: parent.verticalCenter
                                width: face.px(2); height: face.px(34)
                                color: root.pal.caret
                                // blinks with opacity, not visible: a Row drops invisible children from its
                                // layout, so "love?" jumped sideways every second (2026-11-25)
                                opacity: Math.floor(amb.t) % 2 === 0 ? 1 : 0     // lk-caret 1 s steps
                            }
                        }
                        Row {   // typing: the dots (max 16 shown)
                            visible: root.pass !== "" || root.busy
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: face.px(8)
                            Repeater {
                                model: Math.min(root.pass.length, 16)
                                Rectangle {
                                    width: face.px(12); height: width; radius: width / 2
                                    opacity: root.busy ? 0.45 + 0.55 * amb.wave(1.2) : 1
                                    gradient: Gradient {
                                        GradientStop { position: 0; color: root.pal.dotA }
                                        GradientStop { position: 0.85; color: root.pal.dotB }
                                    }
                                    scale: 0
                                    Component.onCompleted: scale = 1
                                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutQuad } }
                                }
                            }
                        }
                    }
                    // status line under the box
                    Text {
                        y: parent.height + face.px(14)
                        text: root.phase === "bad" ? "not quite · " + root.attempts + (root.attempts === 1 ? " attempt" : " attempts") + (root.failMsg ? " · " + root.failMsg : "")
                            : root.phase === "ok" ? "PAM says yes · unlocking…"
                            : root.busy ? "checking…"
                            : root.pass ? root.pass.length + " chars" : root.fprint ? "type, or touch the sensor" : "type to begin"
                        font.family: Theme.mono; font.pixelSize: face.px(11)
                        color: root.phase === "bad" ? (root.pal.l ? Theme.alarm : Theme.alarmSoft) : root.pal.meta
                    }
                    Text {
                        anchors.right: parent.right
                        y: parent.height + face.px(14)
                        text: "⏎ unlock"
                        font.family: Theme.mono; font.pixelSize: face.px(11); color: root.pal.meta
                    }
                }

                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    y: face.oy + face.px(770)
                    text: "if this lock ever dies, hyprlock takes over · nothing unlocks without PAM"
                    font.family: Theme.mono; font.pixelSize: face.px(10); color: root.pal.hint
                }

                // ---------- bottom corners: what is waiting ----------
                Corner { anchors.left: parent.left; anchors.leftMargin: face.px(40); label: "Next"; value: root.next; delay: 100 }
                Corner { anchors.horizontalCenter: parent.horizontalCenter; align: Text.AlignHCenter; label: "Playing"; value: root.music; delay: 150 }
                Corner { anchors.right: parent.right; anchors.rightMargin: face.px(40); align: Text.AlignRight; label: "Notifications"; value: root.notifText; delay: 200 }
            }

            // ---------- the eclipse and its company ----------
            Item {
                id: sky
                x: face.cx; y: face.oy + face.px(455)
                RingBubble { x: face.px(112); y: -face.px(130) + face.drift(5, 0); size: face.px(14); strokeAlpha: 1; tone: root.pal.bubble; opacity: ui.opacity }
                RingBubble { x: -face.px(170); y: -face.px(60) + face.drift(7, 2); size: face.px(46); strokeAlpha: 0.8; tone: root.pal.bubble; opacity: ui.opacity }
                Crescent { x: -face.px(150); y: face.px(40) + face.drift(6, 1); size: face.px(38); opacity: ui.opacity }
                Rectangle {
                    x: face.px(150); y: face.px(40) + face.drift(4, 3)
                    width: face.px(8); height: width; radius: width / 2
                    opacity: ui.opacity
                    gradient: Gradient {
                        GradientStop { position: 0; color: root.pal.dotA }
                        GradientStop { position: 0.85; color: root.pal.dotB }
                    }
                }
                Eclipse {
                    x: -width / 2; y: -height / 2
                    discColor: root.pal.l ? Theme.glow : Theme.black
                    ringColor: root.pal.l ? Theme.peri : (breath > 0.5 ? Theme.white : Theme.darkGlow)
                    nearColor: root.pal.l ? Theme.lilac : Theme.eclipseNear
                    size: face.px(168)
                    breath: amb.wave(Theme.breathe)
                    scale: 1 + 13 * root.open
                }
            }

            // ---------- welcome back: lk unlocked overlay, radial white → #d4d0ff 30% → peri 70% → #2a2650 ----------
            Item {
                anchors.fill: parent
                opacity: root.light
                visible: opacity > 0
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeWidth: 0; strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: face.width / 2; centerY: face.height / 2; focalX: centerX; focalY: centerY
                            centerRadius: Math.hypot(face.width, face.height) / 2; focalRadius: 0
                            GradientStop { position: 0; color: Theme.white }
                            GradientStop { position: 0.3; color: Theme.orbMid }
                            GradientStop { position: 0.7; color: Theme.orbEdge }
                            GradientStop { position: 1; color: root.pal.orbDeep }
                        }
                        PathRectangle { width: face.width; height: face.height }
                    }
                }
                Text {
                    anchors.centerIn: parent
                    text: "welcome back."
                    font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: face.px(72)
                    font.letterSpacing: -face.px(72) * 0.05
                    color: Theme.onOrb
                }
            }
        }

        // cursor hidden while idle; any move or click takes the keyboard back
        MouseArea {
            id: pointer
            anchors.fill: parent
            hoverEnabled: true
            property bool moving: false
            cursorShape: moving ? Qt.ArrowCursor : Qt.BlankCursor
            onPositionChanged: { moving = true; cursorIdle.restart(); if (!keys.activeFocus) keys.forceActiveFocus() }
            onPressed: keys.forceActiveFocus()
            Timer { id: cursorIdle; interval: 3000; onTriggered: pointer.moving = false }
        }

        // keyboard: the password is typed anywhere, on any screen (it is shared)
        Item {
            id: keys
            anchors.fill: parent
            focus: true
            Component.onCompleted: forceActiveFocus()
            Timer { interval: 500; repeat: true; running: !keys.activeFocus && !root.done; onTriggered: keys.forceActiveFocus() }
            Connections {
                target: keys.Window.window
                ignoreUnknownSignals: true
                function onActiveChanged() { if (keys.Window.window && keys.Window.window.active) keys.forceActiveFocus() }
            }
            Keys.onPressed: (e) => {
                e.accepted = true
                if (root.phase === "ok") return
                if (root.preview && e.key === Qt.Key_F5) { root.pass = "preview"; root.submit(); return }
                if (root.preview && e.key === Qt.Key_F6) { root.fail(""); return }
                if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) root.submit()
                else if (root.busy) { /* PAM is checking */ }
                else if (e.key === Qt.Key_Backspace) {
                    root.pass = (e.modifiers & Qt.ControlModifier) ? "" : root.pass.slice(0, -1)
                    if (root.phase === "bad") root.phase = "idle"
                } else if (e.key === Qt.Key_Escape) {
                    if (root.preview && root.pass === "") Qt.quit()
                    root.pass = ""
                    root.phase = "idle"
                } else if (e.key === Qt.Key_U && (e.modifiers & Qt.ControlModifier)) {
                    root.pass = ""
                } else if (e.isAutoRepeat || (e.modifiers & Qt.MetaModifier) || Date.now() < root.dropUntil) {
                    /* a stray key: see dropUntil */
                } else if (e.text && e.text.length > 0 && e.text.charCodeAt(0) >= 32 && !(e.modifiers & Qt.ControlModifier)) {
                    root.pass += e.text
                    if (root.phase === "bad") root.phase = "idle"
                }
            }
        }
    }

    // a bottom corner: label + bold value, rises in (lk-in .6 s, staggered); hidden when empty
    component Corner: Column {
        id: cn
        property string label
        property string value
        property int align: Text.AlignLeft
        property int delay: 0
        readonly property real u: parent ? Math.min(parent.height / 900, parent.width / 1440) : 1
        visible: value !== ""
        anchors.bottom: parent ? parent.bottom : undefined
        anchors.bottomMargin: 34 * u
        opacity: 0
        transform: Translate { id: rise; y: 10 * cn.u }
        Component.onCompleted: enter.start()
        SequentialAnimation {
            id: enter
            PauseAnimation { duration: cn.delay }
            ParallelAnimation {
                NumberAnimation { target: cn; property: "opacity"; to: 1; duration: 600; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0.8, 0.2, 1, 1, 1] }
                NumberAnimation { target: rise; property: "y"; to: 0; duration: 600; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0.8, 0.2, 1, 1, 1] }
            }
        }
        Text {
            anchors.right: cn.align === Text.AlignRight ? parent.right : undefined
            anchors.horizontalCenter: cn.align === Text.AlignHCenter ? parent.horizontalCenter : undefined
            text: cn.label; font.family: Theme.display; font.pixelSize: 12 * cn.u; color: Theme.soft2
        }
        Text {
            anchors.right: cn.align === Text.AlignRight ? parent.right : undefined
            anchors.horizontalCenter: cn.align === Text.AlignHCenter ? parent.horizontalCenter : undefined
            text: cn.value.length > 64 ? cn.value.slice(0, 63) + "…" : cn.value
            font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: 12 * cn.u; color: root.pal.fg
        }
    }
}
