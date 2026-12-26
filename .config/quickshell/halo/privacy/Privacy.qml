// Privacy (2026-11-24): its own screen (mockup 05; Privacy.dc.html, mockup px 1440×900, y from the screen top —
// Light mode (2026-11-25): text and lines use Theme.glow (ink on paper), not the fixed darkGlow — they were white on paper.
// the window starts under the real 44 px bar). Behaviour ported from the old privacy-menu/View.qml, logic
// in halo/backends/privacy-backend.py (state | mic | cam on/off | dns on/off/allow/update | set key val),
// hypr/scripts/ghost-mode.sh and panic.sh (go | clear):
//   [A] right now — microphone (mute), camera (unplug from USB / plug back), screen (share mode = armed)
//   [B] DNS shield — blocked today, blocks per hour today (read from /run/dnscrypt-proxy/blocked.log, which
//       only holds this boot), most blocked (allow lets one through), update the list
//   [C] ghost mode — the four steps of ghost-mode.sh
//   [D] clipboard guard — on / off (clip-guard.py wipes password-looking text after N s)
//   PANIC — the red eclipse; while panic lasts it becomes ALL CLEAR and lists what was silenced.
// The mockup's glitch on ghost is not ported (screen-fx glitch dropped by the user).
// Keys: M mic · C camera · S share mode · G ghost · K clip guard · D DNS shield · U update list · T trust usb ·
// ↑/↓ choose a blocked domain, A or ⏎ allow it · P panic / all clear · Esc close.
// IPC "privacy": toggle(ALIGN) → opened | closed, close(). The hub sends its old "privacy" tab here.
// Polls the backend every 2 s while open; nothing runs while closed except the IPC handler.
// 2026-11-28: light theme — the ghost / panic lists were near-white on paper, ON / ARMED lilac on paper; each
// now has its light-mode colour (Theme.glow / alarm / peri).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../common"

Scope {
    id: root
    property bool open: false
    // opens on the monitor with focus (2026-11-26), and stays there while open
    property var scr: Quickshell.screens[0]
    Connections { target: root; function onOpenChanged() { if (root.open) root.scr = Sys.focusedScreen } }
    readonly property string backend: Sys.backends + "/privacy-backend.py"
    property var st: ({})
    property var usb: ({})            // usb-watch.py state (2026-11-26, panel [E])
    readonly property var usage: st.usage || {}
    readonly property var dns: st.dns || {}
    readonly property var ghost: st.ghost || {}
    readonly property var panic: st.panic || null
    property var hours: []
    property int sel: 0
    property string busy: ""

    Ambient { id: amb; running: root.open }

    function show() { open = true; sel = 0; refresh(); Sys.sound("open"); Qt.callLater(() => keys.forceActiveFocus()) }
    function hide() { if (!open) return; open = false; Sys.sound("close") }
    IpcHandler {
        target: "privacy"
        function toggle(align: string): string { if (root.open) { root.hide(); return "closed" } root.show(); return "opened" }
        function close(): void { root.hide() }
    }
    Connections { target: Shared; function onPrivacyRequest() { if (root.open) root.hide(); else root.show() } }

    function refresh() {
        if (!stateP.running) stateP.running = true
        if (!hoursP.running) hoursP.running = true
        if (!usbP.running) usbP.running = true
    }
    function run(label, cmd) { if (actP.running) return; busy = label; actP.command = cmd; actP.running = true }
    readonly property var usbNew: (usb.devices || []).filter(d => !d.known)
    function trustUsb() { if (usbNew.length) run("trusting usb", ["python3", Sys.hyprScripts + "/usb-watch.py", "remember"]) }
    function back(args) { return ["python3", backend].concat(args) }
    function panicGo() { run(panic ? "all clear" : "panic", [Sys.hyprScripts + "/panic.sh", panic ? "clear" : "go"]) }
    function ago(t) {
        const s = (st.now || Date.now() / 1000) - t
        return s < 60 ? "just now" : s < 3600 ? Math.floor(s / 60) + " min ago" : s < 86400 ? Math.floor(s / 3600) + " h ago" : Math.floor(s / 86400) + " d ago"
    }
    function since(t) {
        const s = Math.max(0, Math.floor((st.now || Date.now() / 1000) - t))
        return String(Math.floor(s / 3600)).padStart(2, "0") + ":" + String(Math.floor(s / 60) % 60).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0")
    }
    Proc { part: "privacy"; id: stateP; command: ["python3", root.backend, "state"]; stdout: StdioCollector { onStreamFinished: { try { root.st = JSON.parse(text) } catch (e) { stateP.bad(e, text) } } } }
    Process {
        id: hoursP
        command: ["sh", "-c", "awk -F'\\t' -v d=\"[$(date +%F)\" 'index($1,d)==1 { c[substr($1,13,2)+0]++ } END { for (i=0;i<24;i++) printf \"%d \", c[i] }' /run/dnscrypt-proxy/blocked.log 2>/dev/null"]
        stdout: StdioCollector { onStreamFinished: root.hours = text.trim() ? text.trim().split(/\s+/).map(Number) : [] }
    }
    Proc { part: "privacy"; id: usbP; command: ["python3", Sys.hyprScripts + "/usb-watch.py", "state"]; stdout: StdioCollector { onStreamFinished: { try { root.usb = JSON.parse(text) } catch (e) { usbP.bad(e, text) } } } }
    Proc { part: "privacy"; id: actP; onExited: { root.busy = ""; root.refresh() } }
    Timer { interval: 2000; repeat: true; running: root.open; onTriggered: root.refresh() }
    readonly property var top: (dns.top || []).slice(0, 5)

    PanelWindow {
        id: win
        FitProbe { name: "privacy"; window: win }   // halo fit (tools/test-screens.sh)
        visible: root.open || stage.opacity > 0
        screen: root.scr
        WlrLayershell.namespace: "privacy-menu"
        Cover { name: "privacy-menu"; on: root.open }   // the desktop steps back meanwhile (2026-12-16)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore   // full screen, over the bar (2026-11-25, the user's call)
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        // 2026-12-24: the mockup (1440×900) fits whichever side is tighter (a 21:9 screen); on a portrait screen
        // the frame turns to 900×1440: [A] and [B] side by side, the clip guard, USB and PANIC under them
        readonly property bool portrait: width < height * 1.15
        readonly property real u: portrait ? Math.min(width / 900, height / 1440) : Math.min(height / 900, width / 1440)
        function at(land, port) { return px(portrait ? port : land) }
        function px(v) { return v * u }
        function py(v) { return v * u }   // mockup y (the bar strip is empty backdrop now)

        Item {
            id: stage
            anchors.fill: parent
            opacity: root.open ? 1 : 0
            // closing: the content leaves first (Enter's exit, .3 s), the veil follows a beat later (2026-11-25)
            Behavior on opacity { NumberAnimation { duration: root.open ? 250 : 380; easing.type: root.open ? Easing.Linear : Easing.InQuad } }

            // background: the wallpaper darkened toward ink, a peri pool low-left and a faint red one under PANIC
            Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.ink, 0.86) }
            Glow { x: win.px(576) - width / 2; y: win.py(630) - height / 2; width: win.px(1100); color: Theme.peri; strength: 0.22; falloff: 1 }
            Glow { x: win.px(1123) - width / 2; y: win.py(540) - height / 2; width: win.px(900); color: Theme.alarm; strength: root.panic ? 0.3 : 0.08; falloff: 1
                   Behavior on strength { NumberAnimation { duration: 1000 } } }
            Grain { anchors.fill: parent; t: amb.t; strength: 0.15 }
            MouseArea { anchors.fill: parent; onClicked: root.hide() }
            // the content, revealed by Enter on every open (2026-11-25); the veil, glow and grain above just fade
            Item {
                id: content
                // 2026-12-24: the mockup stage, centred — on a 21:9 screen it hugged the left and left a third empty
                width: win.px(win.portrait ? 900 : 1440); height: win.px(win.portrait ? 1440 : 900); anchors.centerIn: parent

                // ---------- header ----------
                Text { x: win.px(64); y: win.py(64); text: Sys.key("Privacy: Menu (mic, camera, DNS shield)", "SUPER + O") + " · PRIVACY MENU" + (root.busy ? "  ·  " + root.busy + "…" : ""); font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.soft2 }
                Text {
                    x: win.px(60); y: win.py(64 + 14 + 10) - win.px(118) * 0.16
                    text: "PRIVACY"
                    font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(118); font.letterSpacing: -win.px(118) * 0.065
                    color: Theme.glow
                }
                Text {
                    x: win.at(560, 64); y: win.at(96, 214); width: win.at(420, 772)
                    text: "who is listening, what got blocked, and one key to go dark."
                    wrapMode: Text.Wrap; lineHeight: 1.1
                    font.family: Theme.serif; font.pixelSize: win.px(30); color: Theme.glow
                }
                Column {
                    anchors.right: parent.right; anchors.rightMargin: win.px(64); y: win.at(104, 64)
                    Repeater {
                        model: ["privacy-watch.py · dnscrypt-proxy", "clip-guard.py · usb-watch.py"]
                        Text { required property string modelData; anchors.right: parent.right; text: modelData; font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.muted; lineHeight: 1.3 }
                    }
                }
                Text {   // one-time root setup missing
                    visible: root.st.setup === false
                    x: win.at(560, 64); y: win.at(180, 286)
                    text: "one-time setup needed: sudo ~/.config/hypr/scripts/privacy-root-setup.sh"
                    // the accent, not red (2026-12-16, the design review): a step to take isn't a danger, and the red
                    // belongs to PANIC and to a mic / camera in use on this screen
                    font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.light ? Theme.peri : Theme.lilac
                }

                // ================= [A] right now + [C] ghost =================
                Panel {
                    x: win.at(64, 40); y: win.at(250, 320); width: win.at(420, 400); height: win.px(508)
                    padding: win.px(18)
                    MouseArea { anchors.fill: parent }
                    Column {
                        width: parent.width
                        Head { text: "[A] RIGHT NOW" }
                        Item { width: 1; height: win.px(14) }
                        Who {
                            title: "Microphone"
                            live: (root.usage.mic || []).length > 0 && !root.st.mic_muted
                            mark: "dot"
                            meta: root.st.mic_muted ? "muted · nobody can hear you"
                                : (root.usage.mic || []).length ? "in use by " + root.usage.mic.join(", ") + (root.usage.since && root.usage.since.mic ? " · " + root.since(root.usage.since.mic) : "")
                                : "idle · not in use"
                            action: root.st.mic_muted ? "unmute" : "mute"
                            onAct: root.run("mic", root.back(["mic"]))
                        }
                        Who {
                            title: "Camera"
                            live: (root.usage.cam || []).length > 0
                            mark: "ring"
                            meta: root.st.cam_off ? "unplugged from the USB bus"
                                : (root.usage.cam || []).length ? "in use by " + root.usage.cam.join(", ") : "idle · on the USB bus"
                            action: root.st.cam_off ? "plug in" : "unplug"
                            onAct: root.run("camera", root.back(["cam", root.st.cam_off ? "on" : "off"]))
                        }
                        Who {
                            title: "Screen"
                            live: (root.usage.screen || []).length > 0
                            mark: "square"
                            last: true
                            meta: (root.usage.screen || []).length ? "shared with " + root.usage.screen.join(", ") : "not shared · share mode hides notifications"
                            action: root.st.share_mode ? "armed" : "off"
                            quiet: true
                            onAct: root.run("share mode", root.back(["set", "share_mode", root.st.share_mode ? "false" : "true"]))
                        }
                        Item { width: 1; height: win.px(26) }
                        Head { text: "[C] GHOST MODE · " + Sys.key("Privacy: Ghost mode (VPN, encrypted DNS, new MAC/hostname)", "SUPER + SHIFT + G", true) }
                        Item { width: 1; height: win.px(12) }
                        Pressable {
                            id: ghostBtn
                            width: parent.width; height: win.px(56)
                            border.width: 1; border.color: hovered || root.ghost.on ? Theme.lilac : Qt.alpha(Theme.glow, 0.6)
                            color: root.ghost.on ? Qt.alpha(Theme.peri, 0.16) : "transparent"
                            enabled: root.st.setup !== false
                            onClicked: root.run("ghost mode", [Sys.hyprScripts + "/ghost-mode.sh"])
                            Text { x: win.px(16); anchors.verticalCenter: parent.verticalCenter; text: root.ghost.on ? "Ghost: on" : "Ghost: off"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(22); font.letterSpacing: -win.px(22) * 0.03; color: Theme.glow }
                            Text { anchors { right: parent.right; rightMargin: win.px(16); verticalCenter: parent.verticalCenter }
                                   text: root.ghost.on && root.ghost.since ? "since " + root.ago(root.ghost.since) : "for public wifi"
                                   font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.soft2 }
                        }
                        Item { width: 1; height: win.px(12) }
                        Repeater {
                            model: ["DNS shield on · encrypted + blocklist",
                                    "hostname → " + (root.ghost.hostname || "random"),
                                    "Wi‑Fi reconnected · new random MAC",
                                    "Proton VPN connected"]
                            Text {
                                required property string modelData
                                text: (root.ghost.on ? "✓  " : "○  ") + modelData
                                font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeightMode: Text.FixedHeight; lineHeight: win.px(20)
                                color: root.ghost.on ? (Theme.light ? Theme.glow : Theme.darkBright) : Theme.muted
                            }
                        }
                    }
                }

                // ================= [B] DNS shield =================
                Panel {
                    x: win.at(516, 460); y: win.at(250, 320); width: win.at(440, 400); height: win.px(508)
                    padding: win.px(18)
                    MouseArea { anchors.fill: parent }
                    Item {
                        width: parent.width; height: win.px(14)
                        Head { text: "[B] DNS SHIELD · ENCRYPTED + HAGEZI" }
                        Pressable {
                            anchors.right: parent.right
                            width: onT.width + win.px(8); height: parent.height
                            enabled: root.st.setup !== false
                            onClicked: root.run("dns", root.back(["dns", root.dns.on ? "off" : "on"]))
                            Text { id: onT; anchors.centerIn: parent; text: root.dns.on ? "ON" : "OFF"; font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: win.px(10.5); color: root.dns.on ? (Theme.light ? Theme.peri : Theme.lilac) : Theme.muted }
                        }
                    }
                    Row {
                        y: win.px(30)
                        spacing: win.px(10)
                        Text {
                            id: big
                            text: root.dns.on ? (root.dns.today || 0) : "off"
                            font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(78); font.letterSpacing: -win.px(78) * 0.06
                            color: Theme.glow
                        }
                        Text { anchors.baseline: big.baseline; text: root.dns.on ? "blocked today" : "network DNS · D turns it on"; font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(26); color: Theme.soft }
                    }
                    // per hour, today
                    Item {
                        id: chart
                        y: win.px(132); width: parent.width; height: win.px(52)
                        readonly property real mx: Math.max(1, ...root.hours)
                        readonly property int hourNow: new Date().getHours()
                        Row {
                            anchors.bottom: parent.bottom
                            spacing: win.px(3)
                            Repeater {
                                model: 24
                                Rectangle {
                                    required property int index
                                    readonly property real v: root.hours[index] || 0
                                    anchors.bottom: parent.bottom
                                    width: (chart.width - 23 * win.px(3)) / 24
                                    height: Math.max(win.px(2), chart.height * v / chart.mx)
                                    color: index === chart.hourNow ? Theme.glow : Qt.alpha(Theme.peri2, index > chart.hourNow ? 0.18 : 0.6)
                                }
                            }
                        }
                    }
                    Item {
                        y: win.px(190); width: parent.width; height: win.px(12)
                        Repeater {
                            model: [["00", 0], ["06", 6], ["12", 12], ["18", 18]]
                            Text { required property var modelData; x: modelData[1] * (chart.width + win.px(3)) / 24; text: modelData[0]; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.muted }
                        }
                        Text { anchors.right: parent.right; text: "now"; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.muted }
                    }
                    Head { y: win.px(218); text: "MOST BLOCKED · ⏎ / click lets it through" }
                    Column {
                        y: win.px(236); width: parent.width
                        Repeater {
                            model: root.top
                            Item {
                                id: dom
                                required property var modelData
                                required property int index
                                readonly property bool on: root.sel === index
                                width: parent.width; height: win.px(39)
                                Rectangle { anchors.fill: parent; color: dom.on ? Qt.alpha(Theme.peri, 0.14) : "transparent" }
                                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.12) }
                                Text { x: win.px(dom.on ? 6 : 0); anchors.verticalCenter: parent.verticalCenter; width: parent.width - win.px(140); elide: Text.ElideMiddle
                                       text: dom.modelData[0]; font.family: Theme.mono; font.pixelSize: win.px(12); color: Theme.glow
                                       Behavior on x { NumberAnimation { duration: 160 } } }
                                Text { anchors { right: allowBtn.left; rightMargin: win.px(12); verticalCenter: parent.verticalCenter }
                                       text: dom.modelData[1]; font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft2 }
                                Btn { id: allowBtn; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                       text: "allow"; active: dom.on
                                      onClicked: root.run("allowing " + dom.modelData[0], root.back(["dns", "allow", dom.modelData[0]])) }
                            }
                        }
                    }
                    Item {
                        anchors.bottom: parent.bottom; width: parent.width; height: win.px(30)
                        Text { anchors.verticalCenter: parent.verticalCenter
                               text: root.dns.list && root.dns.list.updated ? "list: " + Math.round(root.dns.list.size / 1000) + "k domains · updated " + root.ago(root.dns.list.updated) : "list: empty"
                               font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted }
                        Btn { anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                       text: root.busy === "updating list" ? "updating…" : "↻ update list"
                              onClicked: root.run("updating list", root.back(["dns", "update"])) }
                    }
                }

                // ================= [D] clipboard guard =================
                Panel {
                    id: clipP
                    x: win.at(988, 40); y: win.at(250, 860); width: win.at(388, 400)
                    height: clipCol.implicitHeight + 2 * padding
                    padding: win.px(18)
                    MouseArea { anchors.fill: parent }
                    Column {
                        id: clipCol
                        width: parent.width
                        spacing: win.px(12)
                        Head { text: "[D] CLIPBOARD GUARD · " + ((Sys.cfg("privacy") || {}).clipguard_secs || 30) + " S" }
                        Rectangle {
                            width: parent.width; height: win.px(90)
                            color: "transparent"
                            Dashed { anchors.fill: parent }
                            Text { x: win.px(12); y: win.px(14); text: root.st.clipguard ? "nothing sensitive" : "guard is off"; font.family: Theme.mono; font.pixelSize: win.px(13); color: Theme.glow }
                            Text { anchors { right: parent.right; rightMargin: win.px(12) }
                       y: win.px(15); text: root.st.clipguard ? "WATCHING" : "OFF"; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft2 }
                            Rectangle {   // the 30 s bar: idle (a slow shimmer while watching)
                                x: win.px(12); y: win.px(40); width: parent.width - win.px(24); height: win.px(2); color: Qt.alpha(Theme.glow, 0.15)
                                Rectangle { visible: !!root.st.clipguard; height: parent.height; width: parent.width * 0.18; x: (parent.width - width) * amb.wave(6); color: Qt.alpha(Theme.lilac, 0.6) }
                            }
                            Text { x: win.px(12); y: win.px(52); width: parent.width - win.px(24); wrapMode: Text.Wrap
                                   text: "looks random → wiped from clipboard + cliphist. code and words are left alone."
                                   font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.soft2; lineHeight: 1.2 }
                        }
                        Btn { text: root.st.clipguard ? "turn the guard off" : "turn the guard on"; active: !!root.st.clipguard
                              onClicked: root.run("clip guard", root.back(["set", "clipguard", root.st.clipguard ? "false" : "true"])) }
                    }
                }
                // ================= [E] USB guard (2026-11-26) =================
                // usb-watch.py + hypr-usb-guard: while locked, new external USB devices get no driver (a "USB stick"
                // that types like a keyboard can't). Here: is it armed, and what external is plugged in now, trusted
                // or not. In the gap between [D] and PANIC (two lines, so it stays clear of the eclipse); hidden while panic
                // lists what it silenced there.
                Panel {
                    id: usbPanel
                    visible: !root.panic
                    x: win.at(988, 40); y: clipP.y + clipP.height + win.px(14); width: win.at(388, 400)
                    height: usbCol.implicitHeight + 2 * padding
                    padding: win.px(12)
                    MouseArea { anchors.fill: parent }
                    readonly property bool armed: !!root.usb.installed && !!root.usb.watching
                    readonly property var devs: root.usb.devices || []
                    // two lines only (2026-11-26): a device list ran into PANIC's eclipse below
                    Column {
                        id: usbCol
                        width: parent.width
                        spacing: win.px(7)
                        Item {
                            width: parent.width; height: win.px(14)
                            Head { text: "[E] USB GUARD · WHILE LOCKED" }
                            Text { anchors.right: parent.right; text: root.usb.installed === undefined ? "" : usbPanel.armed ? "ARMED" : !root.usb.installed ? "SETUP" : "OFF"
                                   font.family: Theme.mono; font.pixelSize: win.px(10); font.weight: Font.Bold; color: usbPanel.armed ? (Theme.light ? Theme.peri : Theme.lilac) : Theme.muted }   // off / setup: not red (2026-12-16)
                        }
                        Item {
                            width: parent.width; height: win.px(14)
                            Text {
                                width: parent.width - (trustT.visible ? trustT.width + win.px(12) : 0); elide: Text.ElideRight
                                anchors.verticalCenter: parent.verticalCenter
                                text: !root.usb.installed ? "one-time setup: usb-guard-root-setup.sh"
                                    : root.usbNew.length ? "new: " + root.usbNew.map(d => d.name).join(", ")
                                    : usbPanel.devs.length ? usbPanel.devs.length + " external · all trusted"
                                    : "nothing external plugged in"
                                font.family: Theme.mono; font.pixelSize: win.px(10.5); color: root.usbNew.length ? Theme.alarmSoft : Theme.soft2
                            }
                            Text {
                                id: trustT
                                visible: root.usbNew.length > 0 && !!root.usb.installed
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                text: "T · trust"
                                font.family: Theme.mono; font.pixelSize: win.px(10); color: tra.containsMouse ? Theme.lilac : Theme.soft2
                                MouseArea { id: tra; anchors.fill: parent; anchors.margins: -win.px(6); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.trustUsb() }
                            }
                        }
                    }
                }
                // what panic silenced (while it lasts)
                Column {
                    visible: !!root.panic
                    x: win.at(988, 40); y: win.at(466, 1130)
                    Repeater {
                        model: root.panic ? [
                            "microphones muted" + (root.panic.muted && root.panic.muted.length ? " (" + root.panic.muted.length + ")" : ""),
                            root.panic.cam ? "webcam unplugged from USB" : "webcam not touched (needs root setup)",
                            "clipboard + history + shelf wiped",
                            "desktop notes hidden",
                            "locked · " + root.ago(root.panic.t)
                        ] : []
                        Text { required property string modelData; text: "✓ " + modelData; font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.5; color: Theme.light ? Theme.alarm : Theme.alarmPale }
                    }
                }

                // ================= PANIC =================
                Item {
                    x: win.at(1182, 660); y: win.at(673, 1030)
                    Rectangle {   // the ring that keeps leaving (ring 2.4 s ease-out)
                        readonly property real k: amb.phase(2.4)
                        anchors.centerIn: parent
                        width: win.px(170) * (1 + 0.75 * (1 - Math.pow(1 - k, 2))); height: width; radius: width / 2
                        color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.alarmMid, 0.6 * (1 - k))
                    }
                    Eclipse {
                        x: -width / 2; y: -height / 2
                        size: win.px(170)
                        red: true
                        breath: amb.wave(2.4)
                        discColor: Theme.alarmDeep
                        Pressable {
                            id: panicBtn
                            anchors.fill: parent
                            radius: width / 2
                            onClicked: root.panicGo()
                            Column {
                                anchors.centerIn: parent
                                spacing: win.px(4)
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.panic ? "ALL CLEAR" : "PANIC"; font.family: Theme.display; font.weight: Font.ExtraBold
                                       font.pixelSize: win.px(root.panic ? 24 : 34); font.letterSpacing: -win.px(34) * 0.05; color: panicBtn.hovered ? Theme.white : Theme.alarmPale }
                                Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.panic ? "restore mic, cam, notes" : "SUPER + ESC"; font.family: Theme.mono
                                       font.pixelSize: win.px(10); font.letterSpacing: win.px(1.8); color: Theme.alarmSoft }
                            }
                        }
                    }
                }

                Text {
                    x: win.px(64); anchors.bottom: parent.bottom; anchors.bottomMargin: win.px(40)
                    text: "M mic · C camera · S share · G ghost · K clip guard · D dns · ↑↓ ⏎ allow · U update · T trust usb · P panic · esc"
                    font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted
                }
            }
            Enter { target: content; when: root.open }
        }

        FocusScope {
            id: keys
            anchors.fill: parent
            Keys.onPressed: (e) => {
                const k = e.key
                if (k === Qt.Key_Escape) root.hide()
                else if (k === Qt.Key_M) root.run("mic", root.back(["mic"]))
                else if (k === Qt.Key_C) root.run("camera", root.back(["cam", root.st.cam_off ? "on" : "off"]))
                else if (k === Qt.Key_S) root.run("share mode", root.back(["set", "share_mode", root.st.share_mode ? "false" : "true"]))
                else if (k === Qt.Key_G) root.run("ghost mode", [Sys.hyprScripts + "/ghost-mode.sh"])
                else if (k === Qt.Key_K) root.run("clip guard", root.back(["set", "clipguard", root.st.clipguard ? "false" : "true"]))
                else if (k === Qt.Key_D) root.run("dns", root.back(["dns", root.dns.on ? "off" : "on"]))
                else if (k === Qt.Key_U) root.run("updating list", root.back(["dns", "update"]))
                else if (k === Qt.Key_T) root.trustUsb()
                else if (k === Qt.Key_Down || k === Qt.Key_J) root.sel = Math.min(root.top.length - 1, root.sel + 1)
                else if (k === Qt.Key_Up) root.sel = Math.max(0, root.sel - 1)
                else if ((k === Qt.Key_A || k === Qt.Key_Return || k === Qt.Key_Enter) && root.top[root.sel]) root.run("allowing " + root.top[root.sel][0], root.back(["dns", "allow", root.top[root.sel][0]]))
                else if (k === Qt.Key_P) root.panicGo()
                else return
                e.accepted = true
            }
        }
    }

    // ---------- pieces ----------
    component Head: Text {
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        font.family: Theme.mono; font.pixelSize: 10 * u; font.letterSpacing: 2 * u; color: Theme.soft2
    }
    component Who: Item {
        id: who
        property string title
        property string meta
        property string action
        property string mark: "dot"
        property bool live: false
        property bool last: false
        property bool quiet: false            // the action is a tag, not a button (still clickable)
        signal act()
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        width: parent ? parent.width : 0; height: 59 * u
        Item {
            id: mk
            width: 12 * who.u; height: width; anchors.verticalCenter: parent.verticalCenter; x: who.u
            Rectangle {
                visible: who.mark !== "square"
                anchors.centerIn: parent
                width: who.live ? 10 * who.u : 11 * who.u; height: width; radius: width / 2
                color: who.live ? Theme.alarm : "transparent"
                border.width: who.live ? 0 : 1.3 * who.u; border.color: Theme.glow
                opacity: who.live ? 0.55 + 0.45 * amb.wave(1.4) : 1
            }
            Rectangle { visible: who.mark === "square"; anchors.centerIn: parent; width: 11 * who.u; height: width; color: who.live ? Theme.alarm : "transparent"; border.width: 1.3 * who.u; border.color: Theme.glow }
        }
        Column {
            x: 30 * who.u; anchors.verticalCenter: parent.verticalCenter
            Text { text: who.title; font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: 17 * who.u; font.letterSpacing: -0.3 * who.u; color: Theme.glow }
            Text { text: who.meta; font.family: Theme.mono; font.pixelSize: 10.5 * who.u; color: Theme.soft2 }
        }
        Btn { visible: !who.quiet; anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                   text: who.action; onClicked: who.act() }
        Text {
            visible: who.quiet
            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
            text: who.action; font.family: Theme.mono; font.pixelSize: 10 * who.u; color: tma.containsMouse ? Theme.lilac : Theme.soft2
            MouseArea { id: tma; anchors.fill: parent; anchors.margins: -6 * who.u; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: who.act() }
        }
        Rectangle { visible: !who.last; anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.12) }
    }
    // a 1 px dashed frame (mockup: border 1px dashed rgba(240,238,255,.4))
    component Dashed: Item {
        id: dz
        readonly property real dash: 4
        Repeater { model: Math.max(0, Math.ceil(dz.width / (2 * dz.dash)))
            Item { id: hd; required property int index
                Rectangle { x: hd.index * 2 * dz.dash; width: dz.dash; height: 1; color: Qt.alpha(Theme.glow, 0.4) }
                Rectangle { x: hd.index * 2 * dz.dash; y: dz.height - 1; width: dz.dash; height: 1; color: Qt.alpha(Theme.glow, 0.4) } } }
        Repeater { model: Math.max(0, Math.ceil(dz.height / (2 * dz.dash)))
            Item { id: vd; required property int index
                Rectangle { y: vd.index * 2 * dz.dash; width: 1; height: dz.dash; color: Qt.alpha(Theme.glow, 0.4) }
                Rectangle { x: dz.width - 1; y: vd.index * 2 * dz.dash; width: 1; height: dz.dash; color: Qt.alpha(Theme.glow, 0.4) } } }
    }
}
