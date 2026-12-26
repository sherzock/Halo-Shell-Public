// Onboard (2026-11-30): the first start, for people who just installed HALO. Six screens, one question each,
// in the power menu's language (the lock's, mockup 09: black + grain, the breathing eclipse, one very big word,
// a serif line, the choices along the bottom with an orb on the chosen one). Not mocked.
//   1 KEYBOARD   layout: the system's (localectl) or a common one           → hypr.input.kb_layout
//   2 MAIN KEY   Super or Alt (every shortcut, and the hints on screen)      → keys.mod
//   3 LOOK       dark or paper                                             → tools/theme-apply.sh MODE halo horizon
//   4 APPS       browser / terminal / files / editor among the installed   → apps.*
//   5 REGION     °C / °F, 12 h / 24 h, weather city (empty = by IP)         → weather.units, bar.clock24, weather.city
//   6 READY      the three keys to remember; ⏎ writes everything and opens the welcome
// Nothing is written before the end; Esc on any screen asks once, then leaves everything at its default (the
// marker is written either way, so it never comes back by itself). Settings (Super+I) changes all of it later.
// When: hypr/scripts/startup.sh opens it instead of the welcome while ~/.local/state/halo/onboarded is missing
// and settings.json is still empty (a fresh install); `halo firstrun` opens it again.
// Keys: ←/→ choose (rows: ↑/↓ pick the row), ⏎ next, Backspace / Shift+Tab back, 1–9 jump to a choice, Esc.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../common"

Scope {
    id: root
    property bool open: false
    property var scr: Quickshell.screens[0]
    property int step: 0
    property int row: 0              // rows screens: the row with focus
    property bool askSkip: false
    property real shown: open ? 1 : 0
    Behavior on shown { NumberAnimation { duration: root.open ? 380 : 260; easing.type: root.open ? Easing.OutCubic : Easing.InQuad } }

    // ---------- what the machine has ----------
    property string sysLayout: ""
    property var installed: ({})     // app.sh list: { browser: [...], terminal: [...], … }
    Proc {
        id: probe; part: "onboard"
        command: ["sh", "-c", 'localectl status 2>/dev/null | sed -n "s/.*X11 Layout: *//p" | head -1; echo; "$1" list', "sh", Sys.hyprScripts + "/app.sh"]
        stdout: StdioCollector {
            onStreamFinished: {
                const i = text.indexOf("\n\n")
                root.sysLayout = (i >= 0 ? text.slice(0, i) : "").trim()
                try { root.installed = JSON.parse(i >= 0 ? text.slice(i + 2) : "{}") } catch (e) { probe.bad(e, text) }
                root.seedApps()
            }
        }
    }

    // ---------- the answers (defaults = what HALO does without them) ----------
    property var pick: ({ layout: 0, mod: 0, look: Theme.light ? 1 : 0, units: 0, clock: 0 })
    property var apps: ({ browser: "", terminal: "", files: "", editor: "" })
    property string city: ""
    function seedApps() {
        const a = {}
        for (const k of appKinds) {
            const list = installed[k] || []
            const chosen = (Sys.cfg("apps") || {})[k]
            a[k] = list.indexOf(chosen) !== -1 ? chosen : (list[0] || "")
        }
        apps = a
    }
    function setPick(k, v) { const p = Object.assign({}, pick); p[k] = v; pick = p }

    readonly property var layouts: [
        { v: "", label: "System" + (sysLayout ? " · " + sysLayout : ""), meta: "what your system already uses" },
        { v: "us", label: "US", meta: "English (US)" }, { v: "gb", label: "UK", meta: "English (UK)" },
        { v: "es", label: "ES", meta: "Spanish" }, { v: "latam", label: "LATAM", meta: "Spanish (Latin America)" },
        { v: "de", label: "DE", meta: "German" }, { v: "fr", label: "FR", meta: "French" },
        { v: "it", label: "IT", meta: "Italian" }, { v: "pt", label: "PT", meta: "Portuguese" },
        { v: "br", label: "BR", meta: "Portuguese (Brazil)" }
    ]
    readonly property var appKinds: ["browser", "terminal", "files", "editor"]
    readonly property var steps: [
        { id: "layout", word: "KEYBOARD", meta: "which layout do you type with?", kind: "pick", options: layouts },
        { id: "mod", word: "MAIN KEY", meta: "every shortcut starts with it", kind: "pick", options: [
            { v: "SUPER", label: "Super", meta: "the key with the Windows logo, the usual one" },
            { v: "ALT", label: "Alt", meta: "if Super is taken (a VM, another desktop, your keyboard)" }] },
        { id: "look", word: "LOOK", meta: "night or paper — the theme centre changes it any time", kind: "pick", options: [
            { v: "dark", label: "Dark", meta: "night sky over a horizon of light" },
            { v: "light", label: "Paper", meta: "ink on paper, for bright rooms" }] },
        { id: "apps", word: "APPS", meta: "what opens your web, your shell, your files, your code", kind: "rows" },
        { id: "region", word: "REGION", meta: "for the weather and the clocks", kind: "rows" },
        { id: "ready", word: "READY.", meta: "three keys to remember", kind: "ready" }
    ]
    readonly property var cur: steps[step]
    readonly property string modName: steps[1].options[pick.mod].label.toUpperCase()

    // rows of the rows screens: { label, value, choices (for ←/→), set(i) } — region's city is a text field
    readonly property var rows: cur.id === "apps"
        ? appKinds.map(k => ({ key: k, label: k, value: apps[k] || "none installed", choices: installed[k] || [] }))
        : cur.id === "region"
        ? [{ key: "units", label: "temperature", value: pick.units ? "°F" : "°C", choices: ["°C", "°F"] },
           { key: "clock", label: "clock", value: pick.clock ? "24 h" : "12 h", choices: ["12 h", "24 h"] },
           { key: "city", label: "weather city", value: "", choices: [] }]   // not `city`: typing would rebuild the row
        : []
    function shift(d) {   // ←/→ on the current screen
        if (cur.kind === "pick") { setPick(cur.id, Math.max(0, Math.min(cur.options.length - 1, pick[cur.id] + d))); return }
        const r = rows[row]
        if (!r || !r.choices.length) return
        if (cur.id === "apps") {
            const l = r.choices, i = l.indexOf(apps[r.key])
            const a = Object.assign({}, apps); a[r.key] = l[(i + d + l.length) % l.length]; apps = a
        } else setPick(r.key, (pick[r.key] + d + 2) % 2)
    }
    function go(i) {
        askSkip = false
        step = Math.max(0, Math.min(steps.length - 1, i)); row = 0
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function next() { if (step === steps.length - 1) finish(); else go(step + 1) }
    // every key, from the screen or from the city field (which keeps the rest for typing)
    function key(k) {
        if (askSkip) {
            if (k === Qt.Key_Escape || k === Qt.Key_Return || k === Qt.Key_Enter) done(true)
            else askSkip = false
            return true
        }
        if (k === Qt.Key_Escape) askSkip = true
        else if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Tab) next()
        else if (k === Qt.Key_Backspace || k === Qt.Key_Backtab) go(step - 1)
        else if (k === Qt.Key_Right || k === Qt.Key_L) shift(1)
        else if (k === Qt.Key_Left || k === Qt.Key_H) shift(-1)
        else if ((k === Qt.Key_Down || k === Qt.Key_J) && rows.length) row = Math.min(rows.length - 1, row + 1)
        else if ((k === Qt.Key_Up || k === Qt.Key_K) && rows.length) row = Math.max(0, row - 1)
        else if (k >= Qt.Key_1 && k <= Qt.Key_9 && cur.kind === "pick" && k - Qt.Key_1 < cur.options.length) setPick(cur.id, k - Qt.Key_1)
        else return false
        return true
    }

    // ---------- the end ----------
    FileView { id: cfgFile; path: Sys.home + "/.config/hypr/settings.json"; blockLoading: true; printErrors: false }
    function finish() {
        let c = {}
        try { cfgFile.reload(); c = JSON.parse(cfgFile.text() || "{}") } catch (e) { Sys.problem("onboard", "settings.json unreadable, starting from {}", String(e)) }
        const put = (path, v) => { const ks = path.split("."); let o = c; for (const k of ks.slice(0, -1)) o = (o[k] = (o[k] && typeof o[k] === "object") ? o[k] : {}); o[ks[ks.length - 1]] = v }
        put("hypr.input.kb_layout", layouts[pick.layout].v)
        put("keys.mod", steps[1].options[pick.mod].v)
        for (const k of appKinds) if (apps[k]) put("apps." + k, apps[k])
        put("weather.units", pick.units ? "f" : "c")
        put("bar.clock24", pick.clock === 1)
        put("weather.city", city.trim())
        cfgFile.setText(JSON.stringify(c, null, 2) + "\n")
        const b = Sys.backends + "/settings-backend.sh"
        Quickshell.execDetached(["sh", "-c", 'for s in hypr keys apps weather; do bash "$1" apply "$s"; done', "sh", b])
        const mode = steps[2].options[pick.look].v
        if ((mode === "light") !== Theme.light)
            Quickshell.execDetached([Sys.tools + "/theme-apply.sh", mode, "halo", "horizon", "{}"])
        done(true)
    }
    function done(welcome) {
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$HOME/.local/state/halo" && touch "$HOME/.local/state/halo/onboarded"'])
        hide()
        if (welcome) Quickshell.execDetached([Sys.backends + "/qs-menu.sh", "welcome-menu", "center"])
    }

    function show() {
        scr = Sys.focusedScreen || Quickshell.screens[0]
        step = 0; row = 0; askSkip = false; city = ""
        pick = { layout: 0, mod: Sys.bindMod === "ALT" ? 1 : 0, look: Theme.light ? 1 : 0, units: 0, clock: 0 }
        probe.running = true
        open = true
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function hide() { open = false; askSkip = false }

    // IPC "onboard": the handler lives in shell.qml (on-demand part), these are what it forwards to
    readonly property QtObject ipc: QtObject {
        function start(): string { root.show(); return "opened" }   // not show(): `quickshell ipc call T show` lists T instead
        function close(): void { root.hide() }
        function step(n: int): void { if (root.open) root.go(n - 1) }   // look at one screen (screenshots, tests)
    }

    Ambient { id: amb; running: root.open }

    PanelWindow {
        id: win
        visible: root.open || root.shown > 0
        screen: root.scr
        WlrLayershell.namespace: "halo-onboard"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"

        readonly property real u: Math.min(height / 900, width / 1440)   // mockup px (1440×900);/ 2026-12-24: fitted to the tighter side (a 21:9 or a portrait screen), not the height alone
        function px(v) { return v * u }
        function drift(period, delay) { return -px(8) * amb.wave(period, -delay) }
        readonly property bool l: Theme.light
        readonly property real lab: 11 * u / Theme.scale

        Item {
            id: stage
            anchors.fill: parent
            opacity: root.shown

            Rectangle { anchors.fill: parent; color: Theme.inkLock; opacity: 0.97 }
            Grain { anchors.fill: parent; t: amb.t; strength: 0.13 }

            FocusScope {
                id: keys
                anchors.fill: parent
                focus: true
                Keys.onPressed: (e) => { e.accepted = root.key(e.key) }
            }

            // ---------- HUD corners ----------
            Column {
                x: win.px(40); y: win.px(40); spacing: win.px(6)
                Label { text: "HALO · FIRST START"; size: win.lab; color: Theme.soft2 }
                Label { text: "[" + String(root.step + 1).padStart(2, "0") + "/" + String(root.steps.length).padStart(2, "0") + "] " + root.cur.id; size: win.lab; color: Theme.muted }
            }
            Column {
                anchors { right: parent.right; rightMargin: win.px(40) }
                y: win.px(40); spacing: win.px(6)
                Label { anchors.right: parent.right; text: "settings · super+i changes all of it later"; caps: false; size: win.lab; color: Theme.soft2 }
                Label { anchors.right: parent.right; text: "esc skips"; caps: false; size: win.lab; color: Theme.muted }
            }
            // progress: one orb per screen along the top, a hairline that overshoots both ends
            Row {
                id: dots
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.px(46); spacing: win.px(22)
                Repeater {
                    model: root.steps.length
                    Item {
                        id: dot
                        required property int index
                        width: win.px(12); height: width
                        Orb { anchors.centerIn: parent; size: win.px(11); visible: dot.index === root.step; variant: "peri" }
                        Rectangle {
                            anchors.centerIn: parent; visible: dot.index !== root.step
                            width: win.px(7); height: width; radius: width / 2
                            color: dot.index < root.step ? Theme.glow : "transparent"
                            border.width: Theme.stroke(1.2); border.color: Qt.alpha(Theme.glow, 0.5)
                        }
                        MouseArea { anchors.fill: parent; anchors.margins: -win.px(6); cursorShape: Qt.PointingHandCursor; onClicked: root.go(dot.index) }
                    }
                }
            }
            Rectangle { anchors.horizontalCenter: parent.horizontalCenter; y: dots.y + win.px(24); width: dots.width + win.px(96); height: 1; color: Theme.hairline }

            // ---------- the eclipse ----------
            Item {
                x: parent.width / 2; y: win.px(250)
                scale: 0.9 + 0.1 * root.shown
                RingBubble { x: win.px(104); y: -win.px(98) + win.drift(5, 0); size: win.px(14); strokeAlpha: 1 }
                RingBubble { x: -win.px(150); y: -win.px(44) + win.drift(7, 2); size: win.px(38); strokeAlpha: 0.8 }
                Crescent { x: -win.px(130); y: win.px(30) + win.drift(6, 1); size: win.px(30) }
                Orb { x: win.px(126); y: win.px(30) + win.drift(4, 3); size: win.px(8); glowStrength: 0.7 }
                Eclipse {
                    x: -width / 2; y: -height / 2
                    size: win.px(120)
                    breath: amb.wave(Theme.breathe)
                    discColor: win.l ? Theme.glow : "#000000"
                    ringColor: win.l ? Theme.peri : (breath > 0.5 ? Theme.white : Theme.darkGlow)
                    nearColor: win.l ? Theme.lilac : "#ebe8ff"
                    Label { anchors.centerIn: parent; text: "[" + (root.step + 1) + "]"; size: win.lab; color: win.l ? Theme.ink : Theme.darkSoft2 }
                }
            }

            // ---------- the question: one very big word and a serif line ----------
            Display {
                id: word
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.px(370) + (1 - root.shown) * win.px(16)
                text: root.askSkip ? "SKIP?" : root.cur.word
                size: 112 * win.u / Theme.scale
                trackingEm: -0.06
                color: Theme.glow
                property real kick: 0
                onTextChanged: kickAnim.restart()
                transform: Translate { y: word.kick }
                opacity: 1 - word.kick / win.px(24)
                NumberAnimation { id: kickAnim; target: word; property: "kick"; from: win.px(12); to: 0; duration: 260; easing.type: Easing.OutCubic }
            }
            Serif {
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.px(488)
                italic: true
                size: 22 * win.u / Theme.scale
                color: Theme.soft
                text: root.askSkip ? "everything stays at its default. ⏎ / esc again to skip, any other key goes back"
                    : root.cur.kind === "pick" ? root.cur.options[root.pick[root.cur.id]].meta : root.cur.meta
            }

            // ---------- pick: the choices along the bottom ----------
            Row {
                id: strip
                visible: root.cur.kind === "pick" && !root.askSkip
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.px(600)
                spacing: win.px(root.cur.kind === "pick" && root.cur.options.length > 5 ? 30 : 56)
                Repeater {
                    model: root.cur.kind === "pick" ? root.cur.options : []
                    Item {
                        id: opt
                        required property var modelData
                        required property int index
                        readonly property bool on: root.pick[root.cur.id] === index
                        width: Math.max(lbl.implicitWidth, win.px(40)); height: win.px(64)
                        Item {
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
                            text: (opt.index < 9 ? "[" + (opt.index + 1) + "] " : "") + opt.modelData.label
                            caps: false
                            size: 11.5 * win.u / Theme.scale
                            color: opt.on ? Theme.glow : area.containsMouse ? Theme.soft : Theme.muted
                            Behavior on color { ColorAnimation { duration: 180 } }
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent; anchors.margins: -win.px(10)
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { root.setPick(root.cur.id, opt.index); keys.forceActiveFocus() }
                            onDoubleClicked: root.next()
                        }
                    }
                }
            }

            // ---------- rows: one line per setting, ← value → ----------
            Column {
                visible: root.cur.kind === "rows" && !root.askSkip
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.px(570)
                spacing: win.px(8)
                Repeater {
                    model: root.rows
                    Rectangle {
                        id: rw
                        required property var modelData
                        required property int index
                        readonly property bool on: root.row === index
                        onOnChanged: if (on && modelData.key === "city") cityIn.forceActiveFocus()
                        width: win.px(520); height: win.px(38)
                        color: on ? Qt.alpha(Theme.glow, 0.06) : "transparent"
                        border.width: 1; border.color: on ? Theme.lilac : Theme.hairline
                        Label { x: win.px(16); anchors.verticalCenter: parent.verticalCenter; text: rw.modelData.label; size: win.lab; color: rw.on ? Theme.soft : Theme.muted }
                        Label {
                            visible: rw.modelData.key !== "city"
                            anchors { right: parent.right; rightMargin: win.px(16); verticalCenter: parent.verticalCenter }
                            text: (rw.on && rw.modelData.choices.length > 1 ? "←  " : "") + rw.modelData.value + (rw.on && rw.modelData.choices.length > 1 ? "  →" : "")
                            caps: false; size: 12 * win.u / Theme.scale
                            color: rw.on ? Theme.glow : Theme.soft
                        }
                        TextInput {
                            id: cityIn
                            visible: rw.modelData.key === "city"
                            anchors { right: parent.right; rightMargin: win.px(16); verticalCenter: parent.verticalCenter }
                            width: win.px(300); horizontalAlignment: TextInput.AlignRight
                            text: root.city
                            onTextEdited: root.city = text
                            color: Theme.glow; selectionColor: Theme.peri
                            font.family: Theme.mono; font.pixelSize: 12 * win.u
                            cursorDelegate: Rectangle { width: Theme.stroke(1.5); color: Theme.lilac; visible: cityIn.cursorVisible }
                            Keys.onPressed: (e) => {
                                if ([Qt.Key_Up, Qt.Key_Down, Qt.Key_Return, Qt.Key_Enter, Qt.Key_Escape, Qt.Key_Tab, Qt.Key_Backtab].includes(e.key)
                                    || (e.key === Qt.Key_Backspace && text === ""))
                                    e.accepted = root.key(e.key)
                            }
                            Text {
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                visible: cityIn.text === ""
                                text: rw.on ? "type a city · empty = by IP" : "by IP"
                                font: cityIn.font; color: Theme.muted
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            visible: rw.modelData.key !== "city" || !rw.on
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { if (root.row === rw.index) root.shift(1); root.row = rw.index; if (rw.modelData.key === "city") cityIn.forceActiveFocus(); else keys.forceActiveFocus() }
                        }
                    }
                }
            }
            // the city field takes the keyboard while its row has focus; every other row gives it back
            Connections {
                target: root
                function onRowChanged() { if (!(root.cur.id === "region" && root.row === 2)) keys.forceActiveFocus() }
            }

            // ---------- ready: the three keys ----------
            Row {
                visible: root.cur.kind === "ready" && !root.askSkip
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.px(600)
                spacing: win.px(14)
                KeyCap { keys: root.modName + " SPACE"; label: "launcher"; activeFocusOnTab: false }
                KeyCap { keys: root.modName + " H"; label: "every key"; activeFocusOnTab: false }
                KeyCap { keys: root.modName + " I"; label: "settings"; activeFocusOnTab: false }
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.px(770); width: win.px(620); height: 1; color: Theme.hairline
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.px(790)
                text: root.askSkip ? "⏎ / esc skip · any other key goes back"
                    : (root.cur.kind === "pick" ? "←→ choose · 1–" + Math.min(9, root.cur.options.length) + " · " : root.cur.kind === "rows" ? "↑↓ row · ←→ change · " : "")
                      + (root.step === root.steps.length - 1 ? "⏎ start" : "⏎ next") + (root.step > 0 ? " · ⌫ back" : "") + " · esc skip"
                caps: false
                size: 10.5 * win.u / Theme.scale
                color: Theme.muted
            }
            // ⏎ as a button too (keyboard first, mouse welcome)
            Label {
                anchors { right: parent.right; rightMargin: win.px(40) }
                y: win.px(842)
                text: root.step === root.steps.length - 1 ? "[ START ]" : "[ NEXT → ]"
                size: win.lab; color: nextArea.containsMouse ? Theme.glow : Theme.soft2
                MouseArea { id: nextArea; anchors.fill: parent; anchors.margins: -win.px(8); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.next() }
            }
        }
    }
}
