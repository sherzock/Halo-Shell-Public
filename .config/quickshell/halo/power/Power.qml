// Power (2026-11-24): the power menu. Behaviour ported from the old power-menu/Power.qml:
//   lock (at once) · suspend (music pauses first) · [hibernate, where it works] · log out · reboot · shut down —
//   all but lock ask first:
//   the word turns into "SHUT DOWN?" and only a second ⏎ / click does it.
// Full screen (2026-11-26, the user: "a whole screen instead of a small menu"): not mocked, drawn in the
// lock's language (mockup 09): black + grain over the desktop, mono HUD corners, the breathing eclipse with
// its bubbles and crescent, the chosen action as one very big word with a serif line under it, and the five
// actions along the bottom as [1]…[5] with an orb on the chosen one. Light mode: paper, ink disc (as the lock).
// Keys: ←/→ (h/l, ↑/↓, Tab) choose, 1–5 jump, ⏎ / space do / confirm, Esc cancel then close.
// Mouse: click an action; click anywhere else closes.
// IPC "power" keeps the old contract for qs-menu.sh: toggle(ALIGN[@origin]) → "opened" | "closed"; close().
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
    property int sel: 0
    property string confirm: ""
    property real shown: open ? 1 : 0
    Behavior on shown { NumberAnimation { duration: root.open ? 380 : 260; easing.type: root.open ? Easing.OutCubic : Easing.InQuad } }

    // hibernate (2026-11-26, as caelestia): only where logind says it can (swap big enough, resume set up)
    property bool canHibernate: false
    Process {
        id: hibProc
        command: ["busctl", "call", "org.freedesktop.login1", "/org/freedesktop/login1", "org.freedesktop.login1.Manager", "CanHibernate"]
        stdout: StdioCollector { onStreamFinished: root.canHibernate = text.indexOf('"yes"') !== -1 }
    }
    readonly property var hibernate: ({ id: "hibernate", label: "Hibernate", word: "HIBERNATE", meta: "everything kept on disk, power off", ask: true,
                                        cmd: ["sh", "-c", "playerctl -a pause 2>/dev/null; systemctl hibernate"] })
    readonly property var actions: canHibernate ? all.slice(0, 2).concat([hibernate], all.slice(2)) : all
    readonly property var all: [
        { id: "lock",     label: "Lock",      word: "LOCK",      meta: "the □ love? box, at once", ask: false,
          cmd: [Sys.tools + "/lock.sh"] },
        { id: "suspend",  label: "Suspend",   word: "SUSPEND",   meta: "music pauses first", ask: true,
          cmd: ["sh", "-c", "playerctl -a pause 2>/dev/null; systemctl suspend"] },
        { id: "logout",   label: "Log out",   word: "LOG OUT",   meta: "closes every app", ask: true,
          cmd: ["hyprctl", "dispatch", "hl.dsp.exit()"] },
        { id: "reboot",   label: "Reboot",    word: "REBOOT",    meta: "back in a minute", ask: true, cmd: ["systemctl", "reboot"] },
        { id: "shutdown", label: "Shut down", word: "SHUT DOWN", meta: "good night.", ask: true, cmd: ["systemctl", "poweroff"] }
    ]
    readonly property var cur: actions[sel]
    readonly property bool asking: confirm !== "" && confirm === cur.id

    function choose(i) { sel = Math.max(0, Math.min(actions.length - 1, i)); confirm = "" }
    function activate(i) {
        const a = actions[i]
        if (!a) return
        sel = i
        if (a.ask && confirm !== a.id) { confirm = a.id; return }
        hide()
        Quickshell.execDetached(a.cmd)
    }
    function show() { sel = 0; confirm = ""; open = true; upProc.running = true; hibProc.running = true; Qt.callLater(() => keys.forceActiveFocus()) }
    function hide() { if (!open) return; open = false; confirm = "" }

    property string host: ""
    property string uptime: ""
    Process {
        id: upProc
        command: ["sh", "-c", "cat /etc/hostname; uptime -p | sed -E 's/^up //; s/ weeks?/w/; s/ days?/d/; s/ hours?/h/; s/ minutes?/m/; s/,//g'"]
        stdout: StdioCollector { onStreamFinished: { const l = text.trim().split("\n"); root.host = (l[0] || "").toLowerCase(); root.uptime = l[1] || "" } }
    }
    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property bool clock24: (Sys.cfg("bar") || {}).clock24 === true
    readonly property string timeText: clock24 ? Qt.formatTime(clock.date, "HH:mm")
                                              : ((clock.date.getHours() + 11) % 12 + 1) + ":" + Qt.formatTime(clock.date, "mm")

    Ambient { id: amb; running: root.open }

    // IPC (2026-12-03, memory): the handlers live in shell.qml, which loads this part on its first call; these are
    // the functions it forwards to (the part is on demand: ~11 MB until first opened)
    readonly property QtObject ipc: QtObject {
        function toggle(align: string): string { if (root.open) { root.hide(); return "closed" } root.show(); return "opened" }
        function close(): void { root.hide() }
    }

    PanelWindow {
        id: win
        FitProbe { name: "power"; window: win }   // halo fit (tools/test-screens.sh)
        visible: root.open || root.shown > 0
        screen: root.scr
        WlrLayershell.namespace: "power-menu"
        Cover { name: "power-menu"; on: root.open }   // the desktop steps back meanwhile (2026-12-16)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"

        // 2026-12-24: the mockup (1440×900) fits whichever side is tighter (a 21:9, a 4:3 screen); on a portrait one a
        // 900×1440 frame, the eclipse, word and choices centred in its height (oy), the corners on the edges
        readonly property real u: Sys.mockU(width, height)
        readonly property real oy: Math.max(0, (height - px(900)) / 2)
        function px(v) { return v * u }
        function drift(period, delay) { return -px(8) * amb.wave(period, -delay) }
        readonly property bool l: Theme.light

        Item {
            id: stage
            anchors.fill: parent
            opacity: root.shown

            Rectangle { anchors.fill: parent; color: Theme.inkLock; opacity: 0.95 }
            Grain { anchors.fill: parent; t: amb.t; strength: 0.13 }
            MouseArea { anchors.fill: parent; onClicked: root.hide() }

            FocusScope {
                id: keys
                anchors.fill: parent
                focus: true
                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Escape) { if (root.confirm) root.confirm = ""; else root.hide() }
                    else if ([Qt.Key_Right, Qt.Key_L, Qt.Key_Down, Qt.Key_J, Qt.Key_Tab].includes(e.key)) root.choose(root.sel + 1)
                    else if ([Qt.Key_Left, Qt.Key_H, Qt.Key_Up, Qt.Key_K, Qt.Key_Backtab].includes(e.key)) root.choose(root.sel - 1)
                    else if (e.key >= Qt.Key_1 && e.key < Qt.Key_1 + root.actions.length) root.choose(e.key - Qt.Key_1)
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) root.activate(root.sel)
                    else return
                    e.accepted = true
                }
            }

            // ---------- HUD corners ----------
            Column {
                x: win.px(40); y: win.px(40); spacing: win.px(6)
                Label { text: "POWER"; size: 11 * win.u / Theme.scale; color: Theme.soft2 }
                Label { text: (root.host ? "HOST " + root.host : "") + (root.uptime ? " · UP " + root.uptime : ""); caps: false; size: 11 * win.u / Theme.scale; color: Theme.muted }
            }
            Column {
                anchors { right: parent.right; rightMargin: win.px(40) }
                y: win.px(40); spacing: win.px(6)
                Label { anchors.right: parent.right; text: Qt.locale("en_US").toString(clock.date, "ddd d MMM") + " · " + root.timeText; size: 11 * win.u / Theme.scale; color: Theme.soft2 }
                Label { anchors.right: parent.right; text: "esc · click outside closes"; caps: false; size: 11 * win.u / Theme.scale; color: Theme.muted }
            }

            // ---------- the eclipse and its company ----------
            Item {
                id: sky
                x: parent.width / 2; y: win.oy + win.px(300)
                scale: 0.9 + 0.1 * root.shown
                RingBubble { x: win.px(104); y: -win.px(118) + win.drift(5, 0); size: win.px(14); strokeAlpha: 1 }
                RingBubble { x: -win.px(160); y: -win.px(54) + win.drift(7, 2); size: win.px(42); strokeAlpha: 0.8 }
                Crescent { x: -win.px(140); y: win.px(36) + win.drift(6, 1); size: win.px(34) }
                Orb { x: win.px(136); y: win.px(36) + win.drift(4, 3); size: win.px(8); glowStrength: 0.7 }
                Eclipse {
                    x: -width / 2; y: -height / 2
                    size: win.px(156)
                    breath: amb.wave(root.asking ? Theme.breathe / 2 : Theme.breathe)
                    discColor: win.l ? Theme.glow : Theme.black
                    ringColor: win.l ? Theme.peri : (breath > 0.5 ? Theme.white : Theme.darkGlow)
                    nearColor: win.l ? Theme.lilac : Theme.eclipseNear
                    scale: root.asking ? 1.08 : 1
                    Behavior on scale { NumberAnimation { duration: 420; easing.type: Easing.OutBack } }
                    Label {   // the chosen number inside the disc
                        anchors.centerIn: parent
                        text: "[" + (root.sel + 1) + "]"
                        size: 12 * win.u / Theme.scale
                        color: win.l ? Theme.ink : Theme.darkSoft2
                    }
                }
            }

            // ---------- the chosen action: one very big word ----------
            Display {
                id: word
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.oy + win.px(470) + (Sys.still ? 0 : (1 - root.shown) * win.px(16))   // reduce motion: fade only (2026-12-16)
                text: root.cur.word + (root.asking ? "?" : "")
                size: 132 * win.u / Theme.scale
                trackingEm: -0.06
                color: Theme.glow
                // a short rise each time the choice changes
                property real kick: 0
                onTextChanged: kickAnim.restart()
                transform: Translate { y: word.kick }
                opacity: 1 - word.kick / win.px(24)
                NumberAnimation { id: kickAnim; target: word; property: "kick"; from: win.px(12); to: 0; duration: 260; easing.type: Easing.OutCubic }
            }
            Serif {
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.oy + win.px(605)
                italic: true
                size: 22 * win.u / Theme.scale
                color: Theme.soft
                text: root.asking ? "are you sure? ⏎ again, esc cancels" : root.cur.meta
            }

            // ---------- the five, along the bottom ----------
            Row {
                id: strip
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.oy + win.px(720)
                spacing: win.px(56)
                Repeater {
                    model: root.actions
                    Item {
                        id: opt
                        required property var modelData
                        required property int index
                        readonly property bool on: root.sel === index
                        width: Math.max(lbl.implicitWidth, win.px(60)); height: win.px(64)
                        Item {   // orb on the chosen one, a ring on the rest
                            width: win.px(18); height: width
                            anchors.horizontalCenter: parent.horizontalCenter
                            Orb { anchors.centerIn: parent; size: win.px(16); visible: opt.on; variant: "peri" }
                            Rectangle {
                                anchors.centerIn: parent; visible: !opt.on
                                width: win.px(10); height: width; radius: width / 2
                                color: "transparent"; border.width: Theme.stroke(1.2); border.color: Qt.alpha(Theme.glow, area.containsMouse ? 0.8 : 0.45)
                            }
                        }
                        Label {
                            id: lbl
                            anchors.horizontalCenter: parent.horizontalCenter
                            y: win.px(32)
                            text: "[" + (opt.index + 1) + "] " + opt.modelData.label
                            size: 11.5 * win.u / Theme.scale
                            color: opt.on ? Theme.glow : area.containsMouse ? Theme.soft : Theme.muted
                            Behavior on color { ColorAnimation { duration: 180 } }
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent; anchors.margins: -win.px(10)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: root.activate(opt.index)
                        }
                    }
                }
            }
            Rectangle {   // a hairline under the strip that overshoots both ends (blueprint)
                anchors.horizontalCenter: parent.horizontalCenter
                y: strip.y + win.px(74)
                width: strip.width + win.px(96); height: 1
                color: Theme.hairline
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.oy + win.px(822)
                text: "←→ choose · 1–" + root.actions.length + " · ⏎ do · esc"
                caps: false
                size: 10.5 * win.u / Theme.scale
                color: Theme.muted
            }
        }
    }
}
