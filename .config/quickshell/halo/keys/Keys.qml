// Keys (2026-11-24): the shortcut sheet, SUPER+H, mockup 11 / 11b (Keys.dc.html; mockup px 1440×900, y from the
// screen top). Behaviour ported from the old keys-menu: the binds come live from `hyprctl binds -j` on every
// open — only those with a desc, which hyprland.lua writes as "Category: text" — so there is no list to keep
// in sync. Binds with the same desc are merged (SUPER 1 … 0, SUPER ← → ↑ ↓); same desc + other mods → a "/"
// between the groups. Categories keep the order of hyprland.lua, lettered A., B., … and packed into three
// columns by row count.
// Filter: typing goes straight into the big field. Comma = OR, spaces inside a term = AND (so
// "screenshot, super shift" finds the screenshot binds and every SUPER+SHIFT bind). It matches description,
// category and the key names as shown (SUPER, SHIFT, VOL+…). Esc clears the filter, a second Esc closes.
// IPC "keys": toggle(ARG) → opened | closed (qs-menu.sh contract), close().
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
    property var binds: []
    property string filter: ""

    function show() {
        filter = ""; field.text = ""
        bindsP.running = false; bindsP.running = true
        open = true
        Sys.sound("open")
        Qt.callLater(() => field.forceActiveFocus())
    }
    function hide() { if (!open) return; open = false; Sys.sound("close") }
    // IPC "keys": the handler lives in shell.qml, which loads this part on the first call (2026-11-26,
    // memory); these are the functions it forwards to.
    readonly property QtObject ipc: ipcFns
    QtObject {
        id: ipcFns
        function toggle(arg: string): string { if (root.open) { root.hide(); return "closed" } root.show(); return "opened" }
        function close(): void { root.hide() }
    }
    Proc { part: "keys";
        id: bindsP
        command: ["hyprctl", "binds", "-j"]
        stdout: StdioCollector { onStreamFinished: { try { root.binds = JSON.parse(text) } catch (e) { bindsP.bad(e, text) } } }
    }

    readonly property var keyNames: ({
        left: "←", right: "→", up: "↑", down: "↓", SPACE: "SPACE", TAB: "TAB", RETURN: "ENTER", Escape: "ESC", period: ".",
        mouse_down: "WHEEL", mouse_up: "WHEEL", "mouse:272": "LMB", "mouse:273": "RMB",
        XF86AudioRaiseVolume: "VOL+", XF86AudioLowerVolume: "VOL-", XF86AudioMute: "MUTE", XF86AudioMicMute: "MIC",
        XF86AudioNext: "NEXT", XF86AudioPrev: "PREV", XF86AudioPlay: "PLAY", XF86AudioPause: "PLAY",
        XF86MonBrightnessUp: "BRI+", XF86MonBrightnessDown: "BRI-"
    })
    function mods(mask) {
        const m = []
        if (mask & 64) m.push("SUPER")
        if (mask & 4) m.push("CTRL")
        if (mask & 8) m.push("ALT")
        if (mask & 1) m.push("SHIFT")
        return m
    }
    function keyName(k) { return keyNames[k] || (k.length === 1 ? k.toUpperCase() : k.toUpperCase()) }

    // every shortcut: {cat, text, caps: ["SUPER", "1", "…", "0"]}, in hyprland.lua order
    readonly property var all: {
        const byDesc = {}, order = []
        for (const b of binds) {
            if (!b.description) continue
            if (!byDesc[b.description]) { byDesc[b.description] = []; order.push(b.description) }
            byDesc[b.description].push(b)
        }
        const out = []
        for (const d of order) {
            const byMods = {}, modOrder = []
            for (const b of byDesc[d]) {
                const m = mods(b.modmask).join(" ")
                if (!(m in byMods)) { byMods[m] = []; modOrder.push(m) }
                const k = keyName(b.key)
                if (!byMods[m].includes(k)) byMods[m].push(k)
            }
            let caps = []
            modOrder.forEach((m, gi) => {
                if (gi > 0) caps.push("/")
                const ks = byMods[m]
                caps = caps.concat(m ? m.split(" ") : [], ks.length > 4 ? [ks[0], "…", ks[ks.length - 1]] : ks)
            })
            const i = d.indexOf(": ")
            out.push({ cat: i > 0 ? d.slice(0, i) : "Other", text: i > 0 ? d.slice(i + 2) : d, caps: caps })
        }
        return out
    }
    // the mockup's order first (what you reach for most → least), then anything new in hyprland.lua order
    readonly property var catOrder: ["Apps", "Windows", "Workspaces", "System", "Tools", "Media", "Monitors", "Privacy", "Notifications"]
    readonly property var cats: {
        const seen = []
        for (const s of all) if (!seen.includes(s.cat)) seen.push(s.cat)
        return catOrder.filter(c => seen.includes(c)).concat(seen.filter(c => !catOrder.includes(c)))
    }
    function matches(s) {
        const terms = filter.toLowerCase().split(",").map(t => t.trim()).filter(t => t)
        if (!terms.length) return true
        const hay = (s.text + " " + s.cat + " " + s.caps.join(" ")).toLowerCase()
        const words = hay.split(/[\s(),/]+/)
        return terms.some(t => t.split(/\s+/).every(w => hay.includes(w) && (w.length > 1 || words.includes(w))))
    }
    readonly property var shown: all.filter(s => matches(s))
    // groups: {letter, cat, items}; a category keeps its letter while filtering (B.WINDOWS stays B.)
    readonly property var groups: cats.map((c, i) => ({ letter: String.fromCharCode(65 + i), cat: c, items: shown.filter(s => s.cat === c) }))
                                      .filter(g => g.items.length > 0)
    // three columns, in order: the two cut points that make the tallest column shortest
    readonly property var columns: {
        const cost = groups.map(g => g.items.length + 2)
        const sum = (i, j) => cost.slice(i, j).reduce((a, b) => a + b, 0)
        const n = groups.length
        // two columns on a portrait screen (2026-12-24): three were too narrow for a shortcut and its keys
        if (win.portrait) {
            let k = n, kh = Infinity
            for (let i = 0; i <= n; i++) { const h = Math.max(sum(0, i), sum(i, n)); if (h < kh) { kh = h; k = i } }
            return [groups.slice(0, k), groups.slice(k)]
        }
        let best = [n, n], bestH = Infinity
        for (let i = 0; i <= n; i++) for (let j = i; j <= n; j++) {
            const h = Math.max(sum(0, i), sum(i, j), sum(j, n))
            if (h < bestH) { bestH = h; best = [i, j] }
        }
        return [groups.slice(0, best[0]), groups.slice(best[0], best[1]), groups.slice(best[1])]
    }

    Ambient { id: amb; running: root.open; fps: 12 }

    PanelWindow {
        id: win
        FitProbe { name: "keys"; window: win }   // halo fit (tools/test-screens.sh)
        visible: root.open || stage.opacity > 0
        screen: root.scr
        WlrLayershell.namespace: "keys-menu"
        Cover { name: "keys-menu"; on: root.open }   // the desktop steps back meanwhile (2026-12-16)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore   // full screen, over the bar (2026-11-25, the user's call)
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        // 2026-12-24: the mockup (1440×900) fits whichever side is tighter (a 21:9 screen); on a portrait screen
        // the frame turns to 900×1440: the filter goes under the headline, two columns of shortcuts
        readonly property bool portrait: width < height * 1.15
        readonly property real u: portrait ? Math.min(width / 900, height / 1440) : Math.min(height / 900, width / 1440)
        function px(v) { return v * u }
        function py(v) { return v * u }   // mockup y (the bar strip is empty backdrop now)
        // rows shrink (down to 19 px) so the tallest column fits without scrolling; past that, ↑ ↓ scroll
        readonly property real rowH: {
            let h = px(24)
            for (const c of root.columns) {
                const items = c.reduce((n, g) => n + g.items.length, 0)
                if (items) h = Math.min(h, (list.height - c.length * px(46)) / items)
            }
            return Math.max(px(19), h)
        }

        Item {
            id: stage
            anchors.fill: parent
            opacity: root.open ? 1 : 0
            // closing: the content leaves first (Enter's exit, .3 s), the veil follows a beat later (2026-11-25)
            Behavior on opacity { NumberAnimation { duration: root.open ? 220 : 380; easing.type: root.open ? Easing.Linear : Easing.InQuad } }
            Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.ink, 0.9) }
            Glow { x: parent.width / 2 - width / 2; y: win.py(620) - height / 2; width: win.px(1200); color: Theme.peri; strength: 0.18; falloff: 1 }
            Grain { anchors.fill: parent; t: amb.t; strength: 0.14 }
            MouseArea { anchors.fill: parent; onClicked: root.hide() }
            // the content, revealed by Enter on every open (2026-11-25); the veil, glow and grain above just fade
            Item {
                id: content
                // 2026-12-24: the mockup stage, centred — on a 21:9 screen it hugged the left and left a third empty
                width: win.px(win.portrait ? 900 : 1440); height: win.px(win.portrait ? 1440 : 900); anchors.centerIn: parent

                Text { x: win.px(64); y: win.py(66); text: "[go]"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(20); font.letterSpacing: -win.px(20) * 0.04; color: Theme.glow }
                Text { x: win.px(60); y: win.py(70); text: "KEYS"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(116); font.letterSpacing: -win.px(116) * 0.06; color: Theme.glow }

                Text {
                    x: win.px(win.portrait ? 64 : 504); y: win.py(win.portrait ? 232 : 92)
                    text: "[FILTER] · " + (root.filter ? root.shown.length + " OF " + root.all.length : root.all.length + " SHORTCUTS")
                    font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.muted
                }
                Item {
                    x: win.px(win.portrait ? 64 : 504); y: win.py(win.portrait ? 252 : 112); width: win.px(win.portrait ? 772 : 600); height: win.px(52)
                    TextInput {
                        id: field
                        anchors.fill: parent
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(34); font.letterSpacing: -win.px(34) * 0.04
                        color: Theme.glow
                        selectionColor: Theme.peri
                        onTextChanged: root.filter = text
                        Keys.onEscapePressed: { if (text) text = ""; else root.hide() }
                        Keys.onPressed: (e) => { if (e.key === Qt.Key_Down || e.key === Qt.Key_PageDown) { list.flick(0, -1500); e.accepted = true } else if (e.key === Qt.Key_Up || e.key === Qt.Key_PageUp) { list.flick(0, 1500); e.accepted = true } }
                        cursorDelegate: Rectangle { width: Math.max(2, win.px(2)); color: Theme.lilac; visible: field.activeFocus }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !field.text
                        text: "type: screenshot, workspace, super shift"
                        font: field.font; color: Theme.light ? Qt.alpha(Theme.peri, 0.8) : Qt.alpha(Theme.peri2, 0.55)
                    }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.35) }
                }
                Column {
                    anchors.right: parent.right; anchors.rightMargin: win.px(64); y: win.py(94)
                    Repeater {
                        model: [["read live from ", "hyprctl binds -j"], ["each bind's desc = ", "\"Category: text\""], ["", "esc closes"]]
                        Text {
                            required property var modelData
                            anchors.right: parent.right
                            textFormat: Text.StyledText
                            text: modelData[0] + "<font color='" + Theme.soft + "'>" + modelData[1] + "</font>"
                            font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.3; color: Theme.muted
                        }
                    }
                }

                Flickable {
                    id: list
                    x: win.px(50); y: win.py(win.portrait ? 340 : 222)
                    width: parent.width - 2 * win.px(50); height: parent.height - y - win.px(16)
                    contentHeight: cols.height
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    Row {
                        id: cols
                        spacing: win.px(16)
                        Repeater {
                            model: root.columns
                            Column {
                                id: col
                                required property var modelData
                                width: (list.width - (root.columns.length - 1) * cols.spacing) / root.columns.length
                                Repeater {
                                    model: col.modelData
                                    Item {
                                        id: grp
                                        required property var modelData
                                        width: col.width
                                        height: head.height + rows.height + win.px(14)
                                        Rectangle { width: parent.width; height: 1; y: win.px(13); color: Qt.alpha(Theme.glow, 0.22) }
                                        Rectangle { x: win.px(13); width: 1; height: parent.height; color: Qt.alpha(Theme.glow, 0.22) }
                                        Item {
                                            id: head
                                            x: win.px(14); y: win.px(13); width: parent.width - win.px(28); height: win.px(32)
                                            Text { anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: win.px(4); text: grp.modelData.letter + "." + grp.modelData.cat.toUpperCase(); font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.soft }
                                            Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: win.px(4); text: grp.modelData.items.length; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.muted }
                                        }
                                        Column {
                                            id: rows
                                            x: win.px(14); y: head.y + head.height; width: parent.width - win.px(28)
                                            Repeater {
                                                model: grp.modelData.items
                                                Item {
                                                    id: row
                                                    required property var modelData
                                                    width: rows.width; height: win.rowH
                                                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.07) }
                                                    Text {
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        width: parent.width - capsRow.width - win.px(10); elide: Text.ElideRight
                                                        text: row.modelData.text
                                                        font.family: Theme.display; font.pixelSize: win.px(13.5); font.letterSpacing: -win.px(13.5) * 0.02; color: Theme.glow
                                                    }
                                                    Row {
                                                        id: capsRow
                                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                                        spacing: win.px(4)
                                                        Repeater {
                                                            model: row.modelData.caps
                                                            Rectangle {
                                                                id: cap
                                                                required property string modelData
                                                                readonly property bool sep: modelData === "/"
                                                                width: Math.max(win.px(18), capT.width + win.px(10)); height: win.px(18)
                                                                color: "transparent"; border.width: cap.sep ? 0 : 1; border.color: Qt.alpha(Theme.glow, 0.45)
                                                                Text { id: capT; anchors.centerIn: parent; text: cap.modelData; font.family: Theme.mono; font.pixelSize: win.px(10); color: cap.sep ? Theme.muted : Theme.glow }
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter; y: win.py(300)
                    visible: root.filter !== "" && root.shown.length === 0
                    text: "nothing matches “" + root.filter + "”"
                    font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(28); color: Theme.soft
                }
            }
            Enter { target: content; when: root.open }
        }
    }
}
