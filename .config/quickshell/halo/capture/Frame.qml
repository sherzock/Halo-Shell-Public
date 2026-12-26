// Frame (2026-11-24): the SUPER+S selector, mockup 07 (Capture.dc.html). Its own short-lived process, run by
// tools/screenshot.sh (`quickshell -n -p …/capture/shell.qml`, SHOT_UI=frame). Flow ported from the old
// shot-frame (itself a rewrite of HyprQuickFrame's idea):
//   the screen is frozen (ScreencopyView) and dimmed; WHAT: Region (R, drag; a click without dragging = the
//   whole screen) · Window (W, click one) · Screen (S, at once) — THEN: Copy (C) · Save (D, to capture.dir,
//   and copied) · Edit (E, satty). ⏎ takes the current selection. Esc / Q / right click quits; right click
//   while dragging clears the selection.
// Look: the selection keeps the real brightness and gets a soft peri glow, a 1.5 px frame with heavier
// corners, the size inverted above it and the position under it; crosshair lines follow the pointer; a
// chip on top says what is happening; the bottom bar is WHAT · R W S · THEN · C D E · esc.
// A watchdog quits if screencopy never gives a frame (4 s), so it can never leave you stuck.
// 2026-11-27: text and marks in Theme.glow, not darkGlow — the ground here is Theme.ink, so in the light
// theme the always-white darkGlow was white on white.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import "../common"

Scope {
    id: root
    property string mode: Quickshell.env("SHOT_MODE") === "window" ? "window" : "region"
    property string action: ["copy", "save", "edit"].includes(Quickshell.env("SHOT_ACTION")) ? Quickshell.env("SHOT_ACTION") : "copy"
    property bool capturing: false
    property bool hideAll: false
    property string activeScreen: Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : ""
    readonly property string saveDir: ((Sys.cfg("capture") || {}).dir || "~/Pictures/Screenshots").replace(/^~/, Sys.home)

    Component.onCompleted: { Hyprland.refreshMonitors(); Hyprland.refreshToplevels(); watchdog.start(); layout.running = true }
    // Window mode reads the layout straight from hyprctl, once at start (2026-11-25: it found no window —
    // in this short-lived process Quickshell's monitor.activeWorkspace is still null, and under the Lua
    // IPC a special workspace has a name but no id). Workspaces are matched by name.
    property var hmons: []
    property var hclients: []
    Process {
        id: layout
        command: ["sh", "-c", "hyprctl -j monitors; printf '\\n@@\\n'; hyprctl -j clients"]
        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.split("\n@@\n")
                try { root.hmons = JSON.parse(parts[0]) } catch (e) { root.hmons = [] }
                try { root.hclients = JSON.parse(parts[1]) } catch (e) { root.hclients = [] }
                for (const w of frames.instances) if (w) w.hover()
            }
        }
    }
    function monitorOf(name) {
        for (const m of Hyprland.monitors.values) if (m.name === name) return m
        return Hyprland.focusedMonitor
    }
    function capture(x, y, w, h, screenName) {
        if (capturing || w < 1 || h < 1) return
        const m = monitorOf(screenName)
        const geom = `${Math.round(x + (m ? m.x : 0))},${Math.round(y + (m ? m.y : 0))} ${Math.round(w)}x${Math.round(h)}`
        const stamp = Qt.formatDateTime(new Date(), "yyyy-MM-dd_hh-mm-ss")
        const out = `${saveDir}/screenshot-${stamp}.png`
        const cmd = {   // through a file: if grim fails, the clipboard keeps what it had
            copy: 'f=$(mktemp --suffix=.png) && timeout 5 grim -l 1 -g "$1" "$f" && [ -s "$f" ] && wl-copy --type image/png < "$f"; r=$?; rm -f "$f"; exit $r',
            save: 'mkdir -p "$2" && timeout 5 grim -l 1 -g "$1" "$3" && wl-copy --type image/png < "$3"',
            // satty missing: no editor, so copy the shot and say so (notify-send) rather than lose it
            edit: 'if ! command -v satty >/dev/null; then f=$(mktemp --suffix=.png) && timeout 5 grim -l 1 -g "$1" "$f" && wl-copy --type image/png < "$f"; rm -f "$f"; '
                + 'notify-send -a Capture "satty isn\'t installed" "The capture was copied instead. Install the satty package"; exit 0; fi; '
                // grim to a file first, so the pointer is back before satty opens (it stays open while you draw)
                + 'mkdir -p "$2" && f=$(mktemp --suffix=.png) && timeout 5 grim -l 1 -g "$1" "$f"; '
                + 'hyprctl eval "hl.config({ cursor = { invisible = false } })" >/dev/null 2>&1; '
                + '[ -s "$f" ] && satty --filename "$f" --output-filename "$3" '
                + '--early-exit --init-tool brush --copy-command "wl-copy --type image/png"; r=$?; rm -f "$f"; exit $r'
        }[action]
        shot.command = ["sh", "-c", cmd, "sh", geom, saveDir, out]
        capturing = true            // the UI goes; the frozen image stays under for one frame
        pointer(false)              // and the pointer goes too, before grim looks
        delay.start()
    }
    // the pointer (2026-12-03): Hyprland draws it in software here, so screencopy and grim both had it in the
    // picture. screenshot.sh hides it before this starts (the frozen frame is taken without it) and shows it
    // again when this ends; here it comes back once the screen is frozen (to pick a region) and goes again for
    // the capture itself. cursor:invisible through hyprctl eval: no config reload.
    function pointer(on) { Quickshell.execDetached(["hyprctl", "eval", "hl.config({ cursor = { invisible = " + !on + " } })"]) }
    property bool frozen: false
    function checkFrozen() {
        if (frozen) return
        for (const w of frames.instances) if (!w || !w.ready) return
        frozen = true
        pointer(true)
    }
    Timer { id: delay; interval: 220; onTriggered: { shot.running = true; if (root.action === "edit") hideT.start() } }
    Timer { id: hideT; interval: 300; onTriggered: root.hideAll = true }
    Timer {
        id: watchdog
        interval: 4000
        onTriggered: { for (const w of frames.instances) if (w && w.ready) return; console.error("capture: screencopy never produced a frame"); Qt.quit() }
    }
    Process {
        id: shot
        onExited: (code) => { if (code !== 0) console.error("capture failed", code); Qt.quit() }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) console.warn(text) }
    }

    Variants {
        id: frames
        model: Quickshell.screens
        PanelWindow {
            id: win
            required property var modelData
            readonly property bool ready: freeze.hasContent
            onReadyChanged: root.checkFrozen()
            readonly property bool focused: modelData.name === root.activeScreen
            readonly property var hmon: root.monitorOf(modelData.name)
            readonly property bool ui: ready && !root.capturing
            readonly property real u: Math.min(height / 900, width / 1440)   // 2026-12-24: fitted to the tighter side (a 21:9 or a portrait screen), not the height alone
            function px(v) { return v * u }
            screen: modelData
            visible: !root.hideAll
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "shot-frame"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
            anchors { left: true; right: true; top: true; bottom: true }

            ScreencopyView { id: freeze; anchors.fill: parent; captureSource: win.modelData }

            property real sx: 0
            property real sy: 0
            property real sw: 0
            property real sh: 0
            property real mx: width / 2
            property real my: height / 2
            property bool dragging: false
            property point start: Qt.point(0, 0)
            readonly property bool hasSel: sw > 0 && sh > 0

            // the window under (qx, qy): on this monitor's active workspace or its open special one;
            // floating / special ones are on top, then the most recently focused
            function windowAt(qx, qy) {
                const mo = root.hmons.find(m => m.name === modelData.name)
                if (!mo || !mo.activeWorkspace) return null
                const names = [mo.activeWorkspace.name]
                if (mo.specialWorkspace && mo.specialWorkspace.name) names.push(mo.specialWorkspace.name)
                let best = null
                for (const o of root.hclients) {
                    if (!o.at || !o.size || !o.workspace || !names.includes(o.workspace.name) || o.hidden || o.mapped === false) continue
                    const top = o.floating || o.workspace.name.startsWith("special")
                    const r = { x: o.at[0] - mo.x, y: o.at[1] - mo.y, w: o.size[0], h: o.size[1], top: top,
                                rank: (top ? 0 : 1000) + (o.focusHistoryID || 0) }
                    if (qx < r.x || qy < r.y || qx > r.x + r.w || qy > r.y + r.h) continue
                    if (!best || r.rank < best.rank) best = r
                }
                return best
            }
            function hover() {
                if (root.mode !== "window") return
                const r = windowAt(mx, my)
                if (r) { sx = r.x; sy = r.y; sw = r.w; sh = r.h } else { sw = 0; sh = 0 }
            }
            function clear() { sx = sy = sw = sh = 0; dragging = false }
            onMxChanged: hover()
            onMyChanged: hover()
            Connections { target: root; function onModeChanged() { win.clear(); win.hover() } }

            Item {
                anchors.fill: parent
                focus: true
                Keys.onPressed: (e) => {
                    const k = e.key
                    if (k === Qt.Key_Escape || k === Qt.Key_Q) Qt.quit()
                    else if (k === Qt.Key_R) root.mode = "region"
                    else if (k === Qt.Key_W) root.mode = "window"
                    else if (k === Qt.Key_S) root.capture(0, 0, win.width, win.height, win.modelData.name)
                    else if (k === Qt.Key_C) root.action = "copy"
                    else if (k === Qt.Key_D) root.action = "save"
                    else if (k === Qt.Key_E) root.action = "edit"
                    else if ((k === Qt.Key_Return || k === Qt.Key_Enter) && win.hasSel) root.capture(win.sx, win.sy, win.sw, win.sh, win.modelData.name)
                    else return
                    e.accepted = true
                }
            }

            // dim around the selection
            Item {
                anchors.fill: parent
                visible: win.ui
                readonly property color dim: Qt.alpha(Theme.ink, 0.62)
                Rectangle { color: parent.dim; width: parent.width; height: win.hasSel ? win.sy : parent.height }
                Rectangle { visible: win.hasSel; color: parent.dim; y: win.sy + win.sh; width: parent.width; height: parent.height - y }
                Rectangle { visible: win.hasSel; color: parent.dim; y: win.sy; width: win.sx; height: win.sh }
                Rectangle { visible: win.hasSel; color: parent.dim; x: win.sx + win.sw; y: win.sy; width: parent.width - x; height: win.sh }
            }
            // crosshair
            Item {
                anchors.fill: parent
                visible: win.ui && win.focused && root.mode === "region" && !win.dragging
                Rectangle { x: Math.round(win.mx); width: 1; height: parent.height; color: Qt.alpha(Theme.glow, 0.25) }
                Rectangle { y: Math.round(win.my); height: 1; width: parent.width; color: Qt.alpha(Theme.glow, 0.25) }
            }
            // the selection
            Item {
                visible: win.ui && win.hasSel
                x: Math.round(win.sx); y: Math.round(win.sy); width: Math.round(win.sw); height: Math.round(win.sh)
                // soft peri glow outside the frame (four fading strips)
                Repeater {
                    model: 6
                    Rectangle {
                        required property int index
                        readonly property real g: win.px(4) * (index + 1)
                        x: -g; y: -g; width: parent.width + 2 * g; height: parent.height + 2 * g
                        color: "transparent"; border.width: win.px(4); border.color: Qt.alpha(Theme.peri, 0.09 * (1 - index / 6))
                    }
                }
                Rectangle { anchors.fill: parent; anchors.margins: -1; color: "transparent"; border.width: Math.max(1, win.px(1.2)); border.color: Theme.glow }
                Repeater {
                    model: 4
                    Item {
                        id: cn
                        required property int index
                        readonly property bool r: index % 2 === 1
                        readonly property bool b: index > 1
                        readonly property real cl: win.px(12)
                        readonly property real ct: Math.max(2, win.px(3))
                        x: cn.r ? parent.width - cn.cl + cn.ct / 2 : -cn.ct / 2 - 1
                        y: cn.b ? parent.height - cn.cl + cn.ct / 2 : -cn.ct / 2 - 1
                        width: cn.cl; height: cn.cl
                        Rectangle { y: cn.b ? cn.cl - cn.ct : 0; width: cn.cl; height: cn.ct; color: Theme.glow }
                        Rectangle { x: cn.r ? cn.cl - cn.ct : 0; width: cn.ct; height: cn.cl; color: Theme.glow }
                    }
                }
            }
            // size, inverted, above the selection; the position under it
            Rectangle {
                visible: win.ui && win.hasSel
                x: Math.max(0, Math.min(win.width - width, win.sx + win.px(4)))
                y: win.sy - height - win.px(6) > 0 ? win.sy - height - win.px(6) : win.sy + win.px(6)
                width: sizeT.width + win.px(12); height: sizeT.height + win.px(4)
                color: Theme.glow
                Text { id: sizeT; anchors.centerIn: parent; text: Math.round(win.sw) + " × " + Math.round(win.sh); font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: win.px(11); color: Theme.ink }
            }
            Text {
                visible: win.ui && win.hasSel && win.sy + win.sh + win.px(22) < win.height
                x: Math.min(win.width - width, win.sx + win.sw - width); y: win.sy + win.sh + win.px(8)
                text: Math.round(win.sx) + ", " + Math.round(win.sy)
                font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft
            }

            MouseArea {
                anchors.fill: parent
                enabled: win.ui
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: root.mode === "region" ? Qt.CrossCursor : Qt.PointingHandCursor
                onPositionChanged: (m) => {
                    root.activeScreen = win.modelData.name
                    win.mx = m.x; win.my = m.y
                    if (win.dragging) {
                        win.sx = Math.min(win.start.x, m.x); win.sy = Math.min(win.start.y, m.y)
                        win.sw = Math.abs(m.x - win.start.x); win.sh = Math.abs(m.y - win.start.y)
                    }
                }
                onPressed: (m) => {
                    if (m.button === Qt.RightButton) { if (win.dragging || (root.mode === "region" && win.hasSel)) win.clear(); else Qt.quit(); return }
                    if (root.mode === "region") { win.dragging = true; win.start = Qt.point(m.x, m.y); win.sw = win.sh = 0 }
                }
                onReleased: (m) => {
                    if (m.button !== Qt.LeftButton) return
                    if (root.mode === "window") { if (win.hasSel) root.capture(win.sx, win.sy, win.sw, win.sh, win.modelData.name); return }
                    if (!win.dragging) return
                    win.dragging = false
                    if (win.sw < 5 && win.sh < 5) root.capture(0, 0, win.width, win.height, win.modelData.name)
                    else root.capture(win.sx, win.sy, win.sw, win.sh, win.modelData.name)
                }
            }

            // top chip
            Rectangle {
                visible: win.ui && win.focused
                anchors.horizontalCenter: parent.horizontalCenter; y: win.px(52)
                width: chipT.width + win.px(24); height: win.px(26)
                color: Qt.alpha(Theme.ink, 0.92); border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                Text {
                    id: chipT; anchors.centerIn: parent
                    text: Sys.key("Tools: Screenshot (copies it)", "SUPER + S") + " · SCREEN FROZEN · " + (root.mode === "region" ? "DRAG TO SELECT" : "CLICK A WINDOW")
                    font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(1.8); color: Theme.glow
                }
            }
            // bottom bar
            Rectangle {
                id: bar
                visible: win.ui && win.focused
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: win.px(28) }
                width: barRow.width + 2; height: win.px(42) + 2
                color: Qt.alpha(Theme.ink, 0.94); border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                HoverHandler { cursorShape: Qt.ArrowCursor }
                Row {
                    id: barRow
                    x: 1; y: 1; height: win.px(42)
                    Lab { text: "WHAT" }
                    Seg { k: "R"; label: "Region"; on: root.mode === "region"; onClicked: root.mode = "region" }
                    Seg { k: "W"; label: "Window"; on: root.mode === "window"; onClicked: root.mode = "window" }
                    Seg { k: "S"; label: "Screen"; onClicked: root.capture(0, 0, win.width, win.height, win.modelData.name) }
                    Lab { text: "THEN" }
                    Seg { k: "C"; label: "Copy"; on: root.action === "copy"; onClicked: root.action = "copy" }
                    Seg { k: "D"; label: "Save"; on: root.action === "save"; onClicked: root.action = "save" }
                    Seg { k: "E"; label: "Edit"; on: root.action === "edit"; onClicked: root.action = "edit" }
                    Item {
                        width: escT.width + win.px(24); height: parent.height
                        Text { id: escT; anchors.centerIn: parent; text: "esc · right-click cancels"; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.soft }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: Qt.quit() }
                    }
                }
            }
        }
    }

    component Lab: Item {
        id: lb
        property string text
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        width: lt.width + 24 * u; height: parent ? parent.height : 0
        Rectangle { width: 1; height: parent.height; color: Qt.alpha(Theme.glow, 0.3); visible: lb.text === "THEN" }
        Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: Qt.alpha(Theme.glow, 0.3) }
        Text { id: lt; anchors.centerIn: parent; text: lb.text; font.family: Theme.mono; font.pixelSize: 10.5 * lb.u; font.letterSpacing: 2 * lb.u; color: Theme.muted }
    }
    component Seg: Rectangle {
        id: sg
        property string k
        property string label
        property bool on: false
        signal clicked()
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        width: sr.width + 28 * u; height: parent ? parent.height : 0
        color: on ? Theme.glow : sma.containsMouse ? Qt.alpha(Theme.peri, 0.2) : "transparent"
        Row {
            id: sr
            anchors.centerIn: parent
            spacing: 9 * sg.u
            Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: 15 * sg.u; height: width; color: "transparent"; border.width: 1; border.color: sg.on ? Theme.ink : Theme.glow
                Text { anchors.centerIn: parent; text: sg.k; font.family: Theme.mono; font.pixelSize: 9 * sg.u; color: sg.on ? Theme.ink : Theme.glow }
            }
            Text { anchors.verticalCenter: parent.verticalCenter; text: sg.label; font.family: Theme.mono; font.pixelSize: 11.5 * sg.u; color: sg.on ? Theme.ink : Theme.glow }
        }
        MouseArea { id: sma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sg.clicked() }
    }
}
