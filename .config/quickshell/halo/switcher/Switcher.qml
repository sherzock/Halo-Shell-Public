// Switcher (2026-11-24): Alt+Tab, mockup 10 (Switcher.dc.html; mockup px 1440×900, y from the screen top).
// Behaviour ported from the old window-switcher: every mapped window, most recent first, the previous one
// preselected. Hold ALT: Tab / ⇧Tab step (Hyprland binds → tools/switcher.sh → one IPC call), releasing ALT
// (a release bind → `switcher.sh confirm`) jumps. Also ← → (↑ ↓), ⏎, Esc and a click on a card.
// Look: the chosen window's name huge in serif, its title + workspace + "last used" under it; a strip of live
// thumbnails with one luminous frame that glides between cards (the old rice's gliding box idea, HALO
// look) and a lilac dot above it. "last used" comes from the focus times this part sees (activewindowv2)
// while the shell runs — unknown before that, so it is left out rather than guessed.
// IPC "switcher": key(ACTION, WINDOWS_B64) → opened | stepped | closed (switcher.sh; base64 because quickshell's
// CLI splits an argument containing "},{"), plus next / prev / confirm / close.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../common"

Scope {
    id: root
    property bool open: false
    // opens on the monitor with focus (2026-11-26), and stays there while open
    property var scr: Quickshell.screens[0]
    Connections { target: root; function onOpenChanged() { if (root.open) root.scr = Sys.focusedScreen } }
    property var order: []          // [{addr, cls, title, ws}] from hyprctl, most recent first
    property int current: 0
    property var seen: ({})          // bare address → ms of the last focus
    property real now: Date.now()

    function bare(a) { return String(a).replace(/^0x/, "") }
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name !== "activewindowv2") return
            const a = root.bare(ev.data)
            if (a) { const s = root.seen; s[a] = Date.now(); root.seen = s }
        }
    }

    readonly property var windows: {
        const list = []
        for (const w of order) {
            let top = null
            for (const t of Hyprland.toplevels.values) if (bare(t.address) === bare(w.addr)) { top = t; break }
            if (top && top.wayland) list.push({ top: top, addr: w.addr, cls: w.cls || "", title: w.title || "", ws: w.ws })
        }
        return list
    }
    function show(json) {
        try { order = JSON.parse(json) } catch (e) { order = [] }
        current = windows.length > 1 ? 1 : 0
        now = Date.now()
        open = true
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function hide() { open = false; order = [] }   // no delegates → no live captures while hidden
    function step(d) { if (windows.length > 0) current = (current + d + windows.length) % windows.length }
    function pick(i) { current = i; confirm() }
    function confirm() {
        const w = windows[current]
        if (w) Hyprland.dispatch(`hl.dsp.focus({window="address:${w.addr}"})`)
        hide()
    }
    IpcHandler {
        target: "switcher"
        function next(): void { root.step(1) }
        function prev(): void { root.step(-1) }
        function confirm(): void { if (root.open) root.confirm() }
        function close(): void { root.hide() }
        function key(action: string, windows: string): string {
            if (root.open) {
                if (action === "prev") root.step(-1)
                else if (action === "confirm") root.confirm()
                else root.step(1)
                return "stepped"
            }
            if (action === "confirm") return "closed"
            let json = "[]"
            try { json = root.unb64(windows) } catch (e) {}
            root.show(json)
            return "opened"
        }
    }

    function nice(cls) {
        const c = String(cls).replace(/^.*\./, "")
        const names = { "zen": "Zen", "kitty": "kitty", "vesktop": "Vesktop", "thunar": "Thunar", "spotify": "Spotify" }
        return names[c.toLowerCase()] || (c ? c.charAt(0).toUpperCase() + c.slice(1) : "window")
    }
    function ago(addr) {
        const t = seen[bare(addr)]
        if (!t) return ""
        const s = Math.max(0, Math.round((now - t) / 1000))
        return "last used " + (s < 60 ? s + " s" : s < 3600 ? Math.round(s / 60) + " min" : Math.round(s / 3600) + " h") + " ago"
    }
    function wsName(w) {   // 0.57: special workspaces have a name and no id
        const v = w.ws
        if (v === undefined || v === null) return "?"
        return typeof v === "string" ? (v.startsWith("special") ? "X" : v) : v < 0 ? "X" : Sys.wsName(v)   // workspaces.names
    }
    // base64 → UTF-8 text (Qt.atob is deprecated and gives Latin-1, which breaks accented titles)
    function unb64(s) {
        const abc = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        let bits = 0, n = 0, out = ""
        for (const ch of s) {
            const v = abc.indexOf(ch)
            if (v < 0) continue
            bits = (bits << 6) | v; n += 6
            if (n >= 8) { n -= 8; out += "%" + ((bits >> n) & 255).toString(16).padStart(2, "0") }
        }
        return decodeURIComponent(out)
    }

    PanelWindow {
        id: win
        FitProbe { name: "switcher"; window: win }   // halo fit (tools/test-screens.sh)
        visible: root.open
        screen: root.scr
        WlrLayershell.namespace: "window-switcher"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore   // full screen, over the bar, like the other full-screen menus (2026-11-25)
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        readonly property real u: Math.min(height / 900, width / 1440)   // 2026-12-24: the mockup (1440×900) fits whichever side is tighter (a 21:9 or a rotated screen)
        function px(v) { return v * u }
        function py(v) { return v * u }
        readonly property var cur: root.windows[root.current] || null

        Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.ink, 0.88) }
        Glow { x: parent.width / 2 - width / 2; y: win.py(480) - height / 2; width: win.px(1100); color: Theme.peri; strength: 0.14; falloff: 1 }
        Grain { anchors.fill: parent; t: 0; strength: 0.12 }
        MouseArea { anchors.fill: parent; onClicked: root.hide() }

        Text {
            x: win.px(64); y: win.py(114)
            text: "ALT + TAB · " + root.windows.length + (root.windows.length === 1 ? " WINDOW" : " WINDOWS") + " · MOST RECENT FIRST"
            font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.muted
        }
        Column {
            anchors.horizontalCenter: parent.horizontalCenter
            y: win.py(140)
            spacing: win.px(4)
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, win.width - win.px(128)); elide: Text.ElideRight
                text: win.cur ? root.nice(win.cur.cls) : "no windows"
                font.family: Theme.serif; font.pixelSize: win.px(96); color: Theme.glow
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.min(implicitWidth, win.px(900)); elide: Text.ElideRight
                text: win.cur ? (win.cur.top.title || win.cur.title) : ""
                font.family: Theme.mono; font.pixelSize: win.px(12); color: Theme.soft
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: win.cur ? ["workspace " + root.wsName(win.cur), root.ago(win.cur.addr)].filter(s => s).join(" · ") : ""
                font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted
            }
        }

        ListView {
            id: strip
            readonly property real cardW: win.px(202)
            readonly property real gap: win.px(22)
            orientation: ListView.Horizontal
            spacing: gap
            interactive: false
            y: win.py(396)
            height: win.px(200)
            width: Math.min(win.width - win.px(120), count * cardW + Math.max(0, count - 1) * gap)
            anchors.horizontalCenter: parent.horizontalCenter
            model: root.windows
            currentIndex: root.current
            highlightFollowsCurrentItem: true
            highlightMoveDuration: 300
            highlightMoveVelocity: -1
            highlightRangeMode: ListView.ApplyRange
            preferredHighlightBegin: win.px(40)
            preferredHighlightEnd: width - win.px(40)
            clip: false
            highlight: Item {
                z: 2
                width: strip.cardW; height: strip.height
                Glow { anchors.centerIn: frame; width: frame.width * 1.5; color: Theme.peri2; strength: 0.35; falloff: 1 }
                Rectangle {
                    id: frame
                    x: -win.px(12); y: 0; width: parent.width + win.px(24); height: win.px(188)
                    color: "transparent"; border.width: Math.max(1, win.px(1.5)); border.color: Theme.glow
                }
                Orb { anchors.horizontalCenter: parent.horizontalCenter; y: -win.px(13); size: win.px(9); glowReach: 2 }
            }
            delegate: Item {
                id: card
                required property var modelData
                required property int index
                width: strip.cardW; height: strip.height
                z: 3
                Rectangle {
                    id: thumb
                    y: win.px(14); width: parent.width; height: win.px(127)
                    color: Theme.night
                    border.width: 1; border.color: Qt.alpha(Theme.glow, card.index === root.current ? 0.8 : 0.45)
                    clip: true
                    Text { x: win.px(6); y: win.px(4); text: card.modelData.cls; font.family: Theme.mono; font.pixelSize: win.px(8); color: Theme.muted; width: parent.width - win.px(12); elide: Text.ElideRight }
                    Rectangle { y: win.px(15); width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.3) }
                    ScreencopyView {
                        x: 1; y: win.px(16); width: parent.width - 2; height: parent.height - y - 1
                        // only while open (2026-11-26): with live off it still held each window's last full-size frame
                        captureSource: root.open ? card.modelData.top.wayland : null
                        live: root.open
                    }
                }
                Text {
                    x: 0; y: win.px(154)
                    text: String.fromCharCode(65 + (card.index % 26)) + "."
                    font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted
                }
                Text {
                    x: win.px(20); y: win.px(150); width: parent.width - win.px(70); elide: Text.ElideRight
                    text: root.nice(card.modelData.cls)
                    font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(15); font.letterSpacing: -win.px(15) * 0.03; color: Theme.glow
                }
                Text {
                    anchors.right: parent.right; y: win.px(155)
                    text: "ws " + root.wsName(card.modelData)
                    font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.pick(card.index) }
            }
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter; y: win.py(690)
            text: "hold ALT · TAB next · ⇧TAB back · ← → · release ALT or ⏎ to jump · ESC cancels"
            font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft
        }
        Row {
            x: win.px(64); y: win.py(840)
            spacing: win.px(10)
            KeyCap { keys: "TAB"; label: "next" }
            KeyCap { keys: "⇧TAB"; label: "back" }
            KeyCap { keys: "ALT ↑"; label: "release → jump" }
            KeyCap { keys: "A–Z"; label: "pick" }
        }

        FocusScope {
            id: keys
            anchors.fill: parent
            Keys.onPressed: (e) => {
                const k = e.key
                if (k === Qt.Key_Escape) root.hide()
                else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Space) root.confirm()
                else if (k === Qt.Key_Right || k === Qt.Key_Down || k === Qt.Key_Tab) root.step(1)
                else if (k === Qt.Key_Left || k === Qt.Key_Up || k === Qt.Key_Backtab) root.step(-1)
                else if (k >= Qt.Key_A && k <= Qt.Key_Z && k - Qt.Key_A < root.windows.length) root.pick(k - Qt.Key_A)
                else return
                e.accepted = true
            }
            // releasing ALT while focused here (the Hyprland release bind covers the rest)
            Keys.onReleased: (e) => { if (e.key === Qt.Key_Alt && root.open) { root.confirm(); e.accepted = true } }
        }
    }
}
