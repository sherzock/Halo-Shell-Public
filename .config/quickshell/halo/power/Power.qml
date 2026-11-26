// Power (2026-11-24): the power menu, dropped under [go] (not mocked: the hub's language — Panel, list rows
// with the gliding highlight, mono meta). Behaviour ported from the old power-menu/Power.qml:
//   lock (at once) · suspend (music pauses first) · log out · reboot · shut down — those four ask first:
//   the row turns into "⏎ again to …" and only a second ⏎ / click does it.
// Header: host and uptime. Keys: ↑/↓ (j/k) choose, 1–5 jump, ⏎ do / confirm, Esc cancel then close.
// Mouse: click a row, click outside closes.
// IPC "power" keeps the old contract for qs-menu.sh: toggle(ALIGN[@origin]) → "opened" | "closed"; close().
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../common"
import "../hub"

Scope {
    id: root
    property bool open: false
    property int sel: 0
    property string confirm: ""

    readonly property var actions: [
        { id: "lock",     glyph: "1", label: "Lock",      meta: "the □ love? box · at once", ask: false,
          cmd: [Sys.home + "/.config/quickshell/halo/tools/lock.sh"] },
        { id: "suspend",  glyph: "2", label: "Suspend",   meta: "music pauses first", ask: true,
          cmd: ["sh", "-c", "playerctl -a pause 2>/dev/null; systemctl suspend"] },
        { id: "logout",   glyph: "3", label: "Log out",   meta: "closes every app", ask: true,
          cmd: ["hyprctl", "dispatch", "hl.dsp.exit()"] },
        { id: "reboot",   glyph: "4", label: "Reboot",    meta: "back in a minute", ask: true, cmd: ["systemctl", "reboot"] },
        { id: "shutdown", glyph: "5", label: "Shut down", meta: "good night", ask: true, cmd: ["systemctl", "poweroff"] }
    ]
    function activate(i) {
        const a = actions[i]
        if (!a) return
        sel = i
        if (a.ask && confirm !== a.id) { confirm = a.id; return }
        hide()
        Quickshell.execDetached(a.cmd)
    }
    function show() { sel = 0; confirm = ""; open = true; upProc.running = true; Sys.sound("open"); Qt.callLater(() => keys.forceActiveFocus()) }
    function hide() { if (!open) return; open = false; confirm = ""; Sys.sound("close") }

    property string host: ""
    property string uptime: ""
    Process {
        id: upProc
        command: ["sh", "-c", "cat /etc/hostname; uptime -p | sed -E 's/^up //; s/ weeks?/w/; s/ days?/d/; s/ hours?/h/; s/ minutes?/m/; s/,//g'"]
        stdout: StdioCollector { onStreamFinished: { const l = text.trim().split("\n"); root.host = (l[0] || "").toLowerCase(); root.uptime = l[1] || "" } }
    }

    IpcHandler {
        target: "power"
        function toggle(align: string): string { if (root.open) { root.hide(); return "closed" } root.show(); return "opened" }
        function close(): void { root.hide() }
    }

    PanelWindow {
        id: win
        visible: root.open || panel.opacity > 0
        screen: Quickshell.screens[0]
        WlrLayershell.namespace: "power-menu"
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Normal
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"

        MouseArea { anchors.fill: parent; enabled: root.open; onClicked: root.hide() }

        Panel {
            id: panel
            x: Theme.s(16); y: root.open ? Theme.s(12) : 0
            width: Theme.s(330)
            height: col.implicitHeight + 2 * padding
            opacity: root.open ? 1 : 0
            // closing (2026-11-25): the rows leave first (Enter's exit), the panel follows, accelerating away
            Behavior on opacity { NumberAnimation { duration: root.open ? 220 : 340; easing.type: root.open ? Easing.Linear : Easing.InQuad } }
            Behavior on y { NumberAnimation { duration: 350; easing.type: root.open ? Easing.BezierSpline : Easing.InCubic; easing.bezierCurve: Theme.easeEnter } }
            MouseArea { anchors.fill: parent }   // clicks inside don't close
            // the rows cascade in under the drop (2026-11-25, common/Enter.qml)
            Enter { target: keys; when: root.open; duration: 480; rise: Theme.s(8); blur: Theme.s(6); exitDuration: 240 }

            FocusScope {
                id: keys
                anchors.fill: parent
                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Escape) { if (root.confirm) root.confirm = ""; else root.hide() }
                    else if (e.key === Qt.Key_Down || e.key === Qt.Key_J || e.key === Qt.Key_Tab) { root.sel = Math.min(root.actions.length - 1, root.sel + 1); root.confirm = "" }
                    else if (e.key === Qt.Key_Up || e.key === Qt.Key_K || e.key === Qt.Key_Backtab) { root.sel = Math.max(0, root.sel - 1); root.confirm = "" }
                    else if (e.key >= Qt.Key_1 && e.key <= Qt.Key_5) { root.sel = e.key - Qt.Key_1; root.confirm = "" }
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) root.activate(root.sel)
                    else return
                    e.accepted = true
                }
            }

            Column {
                id: col
                width: parent.width
                spacing: Theme.s(4)
                Item {
                    width: parent.width; height: Theme.s(26)
                    Label { anchors.verticalCenter: parent.verticalCenter; text: "POWER" + (root.host ? " · " + root.host.toUpperCase() : "") }
                    Text {
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: root.uptime ? "up " + root.uptime : ""
                        font.family: Theme.mono; font.pixelSize: Theme.s(11); color: Theme.muted
                    }
                }
                Item {
                    width: parent.width; height: rows.height
                    Rectangle {   // gliding highlight
                        readonly property var it: { rep.gen; return rep.itemAt(root.sel) }
                        visible: !!it
                        width: parent.width; height: Theme.s(48)
                        y: it ? it.y : 0
                        Behavior on y { NumberAnimation { duration: 280; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.3, 1.25, 0.4, 1, 1, 1] } }
                        border.width: 1; border.color: Qt.alpha(Theme.lilac, 0.85)
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: Qt.alpha(Theme.peri, root.confirm ? 0.34 : 0.22) }
                            GradientStop { position: 1; color: Qt.alpha(Theme.peri, 0.04) }
                        }
                    }
                    Column {
                        id: rows
                        width: parent.width
                        Repeater {
                            id: rep
                            property int gen: 0
                            onItemAdded: gen++
                            model: root.actions
                            ListRow {
                                required property var modelData
                                required property int index
                                readonly property bool asking: root.confirm === modelData.id
                                on: root.sel === index
                                glyph: modelData.glyph
                                title: asking ? modelData.label + "?" : modelData.label
                                meta: asking ? "⏎ again to " + modelData.label.toLowerCase() + " · esc cancels" : modelData.meta
                                tag: asking ? "SURE?" : modelData.ask ? "" : "⏎"
                                lit: asking
                                onClicked: root.activate(index)
                            }
                        }
                    }
                }
                Text {
                    topPadding: Theme.s(6)
                    text: "↑↓ choose · 1–5 · ⏎ do · esc"
                    font.family: Theme.mono; font.pixelSize: Theme.s(10.5); color: Theme.muted
                }
            }
        }
    }
}
