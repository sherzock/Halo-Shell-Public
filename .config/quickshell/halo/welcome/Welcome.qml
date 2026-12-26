// Welcome (2026-11-24): boot → welcome, mockup 01 (Welcome.dc.html; every number in mockup px, 1440×900,
// Always dark, also in light mode (2026-11-25): secondary text uses Theme.darkSoft / darkMuted — the
// light tokens were dark grey on black, unreadable.
// y measured from the screen top — the real bar covers the mockup's own 44 px bar).
// Boot: a point of light blooms (1.1 s), at .9 s an eclipse covers it (.7 s) with the clock inside, at 1.7 s
// the words come in (.8 s, staggered): GOOD / AFTERNOON, in the top corners, the greeting on an arc,
// apps A–D around the eclipse, weather / updates at the sides, stats stacks, the agenda as fine print and
// RESTORE (the last session) as the big bottom word. "↻ replay boot" (or B) plays it again.
// Behaviour ported from the old welcome-menu/Welcome.qml: greeting with the name, weather, today's and the
// next days' agenda, battery / disk / RAM / boot time / uptime / temperature, pending updates (U or a click
// opens the system update in your terminal), the four apps (1–4 or A–D; settings.json welcome.apps overrides them), restore the last
// session (hypr/scripts/session.py; R; only offered when startup.restore is "ask" and there was one).
// "Nth login today": counted in ~/.local/state/halo/logins when it opens in the shell's first 90 s (login).
// Esc, a click on empty space or opening an app closes it. IPC "welcome": toggle(ALIGN) → opened | closed
// (qs-menu.sh contract), close(), replay().
// Motion: one Ambient clock at 30 fps while open (breath, orbiting rings, grain), stopped when closed.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../common"

Scope {
    id: root
    property bool open: false
    readonly property real startedAt: Sys.startedAt   // the shell's start: this part now loads on demand

    Ambient { id: amb; running: root.open }

    // ---------- boot timeline: 0 bloom · 1 eclipse · 2 words ----------
    property int phase: 0
    property int run: 0
    function replay() {
        phase = 0; run++; restored = false
        Sys.sound("welcome")   // 2026-11-26: timed to this boot (tools/make-sounds.py), so it starts with it
        p1.restart(); p2.restart()
        reload()
    }
    Timer { id: p1; interval: 900; onTriggered: root.phase = 1 }
    Timer { id: p2; interval: 1700; onTriggered: root.phase = 2 }

    // exit (2026-11-26): the boot backwards in .75 s, with its sound (welcome-out) — words and rings fade
    // 0–.26 s, the eclipse shrinks to a point .1–.65 s, the screen fades .45–.75 s. `enter` fades it in (.25 s).
    // `leave` starts at 1 = "already gone" (2026-11-26 fix): it started at 0, so on every shell load the closed
    // welcome stood at full opacity — a black full-screen overlay with no keyboard focus, nothing to close it
    // (the user had to reboot). And the window is visible only while open or while the exit plays (below).
    property real leave: 1
    property real enter: 0
    NumberAnimation { id: leaveAnim; target: root; property: "leave"; from: 0; to: 1; duration: 750 }
    NumberAnimation { id: enterAnim; target: root; property: "enter"; from: 0; to: 1; duration: 250 }
    readonly property real leaveT: leave * 0.75     // seconds into the exit
    function show() {
        if (Date.now() - startedAt < 90000) countLogin()
        leaveAnim.stop(); leave = 0
        enterAnim.restart()
        open = true
        replay()
        Qt.callLater(() => keys.forceActiveFocus())
    }
    function hide() { if (!open) return; open = false; p1.stop(); p2.stop(); Sys.sound("welcome-out"); leaveAnim.restart() }

    // IPC "welcome": the handler lives in shell.qml, which loads this part on the first call (2026-11-26,
    // memory); these are the functions it forwards to.
    readonly property QtObject ipc: ipcFns
    QtObject {
        id: ipcFns
        function toggle(align: string): string { if (root.open) { root.hide(); return "closed" } root.show(); return "opened" }
        function close(): void { root.hide() }
        function replay(): void { if (!root.open) root.show(); else root.replay() }
    }

    // ---------- data ----------
    SystemClock { id: clock; precision: SystemClock.Minutes }
    readonly property date now: clock.date
    readonly property var greet: {
        const h = now.getHours()
        return h < 6 ? ["GOOD", "NIGHT,"] : h < 13 ? ["GOOD", "MORNING,"] : h < 20 ? ["GOOD", "AFTERNOON,"] : ["GOOD", "EVENING,"]
    }
    readonly property string clockText: ((now.getHours() + 11) % 12 + 1) + ":" + String(now.getMinutes()).padStart(2, "0")

    // 2026-11-30: the defaults are the four kinds of Settings → Apps (whatever app each person chose, through
    // app.sh) instead of one person's Zen / Spotify / Vesktop / Claude. settings.json welcome.apps still
    // overrides them: { key, kind, name, id: "desktop-file-id" } (gtk-launch) or { …, app: "browser" } (app.sh).
    readonly property var apps: (Sys.cfg("welcome") || {}).apps || ["browser", "files", "terminal", "editor"].map((k, i) => ({
        key: "ABCD"[i], kind: k.toUpperCase(), app: k, name: (Sys.cfg("apps") || {})[k] || k
    }))
    function launch(i) {
        const a = apps[i]
        if (!a) return
        Sys.sound("select")
        Quickshell.execDetached(a.app ? [Sys.hyprScripts + "/app.sh", a.app] : ["gtk-launch", a.id])
        hide()
    }

    property var info: ({})
    property var stats: ({})
    property var weather: ({})
    property var days: ({})
    property var updates: null
    property var session: ({ count: 0, apps: [] })
    property bool restored: false
    function json(t, set) { try { set(JSON.parse(t)) } catch (e) {} }
    function iso(d) { return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0") }
    Proc { part: "welcome"; id: infoP; command: ["bash", Sys.backends + "/welcome-backend.sh", "info"]; stdout: StdioCollector { onStreamFinished: root.json(text, v => root.info = v) } }
    Proc { part: "welcome"; id: statsP; command: ["bash", Sys.backends + "/sys-stats.sh"]; stdout: StdioCollector { onStreamFinished: root.json(text, v => root.stats = v) } }
    Proc { part: "welcome"; id: weatherP; command: ["python3", Sys.backends + "/weather-backend.py"]; stdout: StdioCollector { onStreamFinished: root.json(text, v => root.weather = v) } }
    Proc { part: "welcome"; id: updP; command: ["bash", Sys.backends + "/settings-backend.sh", "updates"]; stdout: StdioCollector { onStreamFinished: root.json(text, v => root.updates = v) } }
    Proc { part: "welcome"; id: sessP; command: ["python3", Sys.hyprScripts + "/session.py", "status"]; stdout: StdioCollector { onStreamFinished: root.json(text, v => root.session = v) } }
    Proc { part: "welcome";   // this month + the next (the agenda reaches 7 days ahead)
        id: agendaP
        command: ["sh", "-c", "python3 \"$1\" month \"$2\"; echo; python3 \"$1\" month \"$3\"", "sh", Sys.backends + "/agenda-backend.py",
                  root.iso(new Date()).slice(0, 7), root.iso(new Date(new Date().getFullYear(), new Date().getMonth() + 1, 1)).slice(0, 7)]
        stdout: StdioCollector {
            onStreamFinished: {
                const all = {}
                for (const l of text.split("\n")) { try { Object.assign(all, JSON.parse(l).days || {}) } catch (e) {} }
                root.days = all
            }
        }
    }
    Process { id: tempP; command: ["sh", "-c", "sensors -j 2>/dev/null | jq '[.. | objects | to_entries[] | select(.key|test(\"temp1_input|Tctl|Package\")) | .value] | max | floor' 2>/dev/null"]
              stdout: StdioCollector { onStreamFinished: root.tempC = parseInt(text) || 0 } }
    property int tempC: 0
    function reload() {
        for (const p of [infoP, statsP, weatherP, updP, sessP, agendaP, tempP]) if (!p.running) p.running = true
    }

    // login count
    FileView { id: loginFile; path: Sys.home + "/.local/state/halo/logins"; blockLoading: true; printErrors: false }
    property int logins: 1
    function countLogin() {
        const today = iso(new Date())
        let o = {}
        try { o = JSON.parse(loginFile.text()) } catch (e) {}
        const n = o.date === today ? (o.n || 0) + 1 : 1
        logins = n
        Quickshell.execDetached(["mkdir", "-p", Sys.home + "/.local/state/halo"])
        loginFile.setText(JSON.stringify({ date: today, n: n }) + "\n")
    }
    Component.onCompleted: { try { const o = JSON.parse(loginFile.text()); if (o.date === iso(new Date())) logins = o.n || 1 } catch (e) {} }
    function ordinal(n) { const s = ["th", "st", "nd", "rd"], v = n % 100; return n + (s[(v - 20) % 10] || s[v] || s[0]) }

    // what the screen says
    readonly property string userName: Sys.demo ? Sys.demoUser : (info.name || Quickshell.env("USER") || "").toLowerCase()
    readonly property string weatherText: {
        const n = weather.now
        if (!n) return ""
        const tm = (weather.days || [])[0]
        return n.temp + "° " + (n.desc || "").toLowerCase() + (tm && tm.rain >= 30 ? " · rain tmrw " + tm.rain + "%" : "")
    }
    // tool (2026-12-03): pacman / dnf / zypper / apt…; repo -1 = this distro's updates can't be counted
    readonly property string updatesText: updates === null ? "checking…"
        : updates.repo < 0 ? "—"
        : (updates.repo + updates.aur) === 0 ? "all up to date"
        : (updates.repo + updates.aur) + " ready · " + [updates.repo ? (updates.tool || "pacman") : "", updates.aur ? "aur" : ""].filter(x => x).join(" + ")
    readonly property var statsL: [
        info.bat !== undefined ? "BAT " + info.bat + "%" : "",
        stats.disk !== undefined ? "DISK " + stats.disk + "%" : "",
        stats.ramTxt ? "RAM " + stats.ramTxt.split("/")[0].trim().replace(/ ?GiB/, "") + "G" : ""
    ].filter(x => x)
    readonly property var statsR: [
        info.boot ? "BOOT " + root.bootSecs(info.boot) : "",
        "UP " + root.upText,
        root.tempC ? root.tempC + "°C" : ""
    ].filter(x => x)
    function bootSecs(s) {   // "1min 1.750s" → "61.8s"
        let t = 0
        const m = /(\d+)min/.exec(s); if (m) t += 60 * Number(m[1])
        const x = /([\d.]+)s/.exec(s); if (x) t += Number(x[1])
        return t ? (t >= 100 ? Math.round(t) : t.toFixed(1)) + "s" : s
    }
    property string upText: ""
    Process { id: upP; command: ["cat", "/proc/uptime"]; stdout: StdioCollector { onStreamFinished: { const s = Math.floor(parseFloat(text)); root.upText = Math.floor(s / 3600) + ":" + String(Math.floor(s / 60) % 60).padStart(2, "0") } } }
    onOpenChanged: if (open) upP.running = true
    function agendaLine(d, label) {
        const ev = days[iso(d)] || []
        if (!ev.length) return ""
        return label + " " + ev.slice(0, 3).map(e => (e.time ? e.time + " " : "") + e.title.toLowerCase()).join(" · ")
    }
    readonly property var agenda: {
        const out = []
        const t = new Date(now)
        const today = agendaLine(t, "TODAY")
        out.push(today || "TODAY nothing planned")
        const rest = []
        for (let i = 1; i <= 6 && rest.length < 2; i++) {
            const d = new Date(t.getFullYear(), t.getMonth(), t.getDate() + i)
            const ev = days[iso(d)] || []
            if (ev.length) rest.push(Qt.locale("en_US").toString(d, "ddd").toUpperCase() + " " + (ev[0].time ? ev[0].time + " " : "") + ev[0].title.toLowerCase())
        }
        if (rest.length) out.push(rest.join(" · "))
        return out
    }
    readonly property string restoreMode: (Sys.cfg("startup") || {}).restore || "ask"
    readonly property bool offerRestore: restoreMode === "ask" && session.count > 0
    readonly property string sessionNames: {
        const c = {}
        for (const a of session.apps || []) { const n = a.name.split(".").pop().toLowerCase(); c[n] = (c[n] || 0) + 1 }
        return Object.keys(c).map(n => n + (c[n] > 1 ? " ×" + c[n] : "")).join(" · ")
    }
    function restoreSession() {
        if (!offerRestore || restored) return
        Quickshell.execDetached(["python3", Sys.hyprScripts + "/session.py", "restore"])
        if (!restored) Sys.sound("select")
        restored = true
        closeSoon.restart()
    }
    Timer { id: closeSoon; interval: 1400; onTriggered: root.hide() }
    // the user's terminal (app.sh run) and their AUR helper if they have one (2026-11-30: was kitty + yay)
    function openUpdates() {
        Sys.sound("select")
        Quickshell.execDetached([Sys.hyprScripts + "/app.sh", "run", "--hold", "sh", "-c",
            "if command -v yay >/dev/null; then yay -Syu; elif command -v paru >/dev/null; then paru -Syu; else sudo pacman -Syu; fi"])
        hide()
    }

    // ================= the screen =================
    PanelWindow {
        id: win
        FitProbe { name: "welcome"; window: win }   // halo fit (tools/test-screens.sh)
        visible: root.open || leaveAnim.running     // never by opacity alone (see `leave` above)
        screen: Quickshell.screens[0]
        WlrLayershell.namespace: "halo-welcome"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore   // full screen, over the bar, like the other full-screen menus (2026-11-25)
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        // mockup coordinates: the window starts under the 44 px bar
        // the whole mockup frame, bar strip included; 2026-12-24: fitted to the tighter side (a 21:9, a 4:3 screen),
        // a 900×1440 frame on a portrait one, centred in the height (oy)
        readonly property real u: Sys.mockU(width, height)
        readonly property real oy: Math.max(0, (height - px(900)) / 2)
        function px(v) { return v * u }
        function py(v) { return oy + v * u }
        readonly property real cx: width / 2
        function mx(v) { return cx + (v - 720) * u }

        Item {
            id: stage
            anchors.fill: parent
            opacity: root.open ? root.enter : 1 - Math.min(1, Math.max(0, (root.leaveT - 0.45) / 0.3))

            Rectangle { anchors.fill: parent; color: Theme.black }
            Grain { anchors.fill: parent; t: amb.t; strength: 0.16 }
            MouseArea { anchors.fill: parent; onClicked: root.hide() }

            // ---------- bloom + eclipse ----------
            Item {
                id: core
                x: win.mx(720); y: win.py(440)
                // the exit: the eclipse shrinks into a point (ease in), as the boot's cover, backwards
                scale: root.open ? 1 : 1 - 0.97 * Math.pow(Math.min(1, Math.max(0, (root.leaveT - 0.1) / 0.55)), 2.2)
                Glow {   // the point of light: radial #fff → #e4e1ff 14% → peri .55 32% → .18 52% → 0 70%
                    id: bloom
                    anchors.centerIn: parent
                    width: win.px(520) * 0.70 / 0.70
                    color: Theme.peri2
                    strength: 0.9
                    falloff: 0.72
                    scale: 0.05
                    opacity: 0
                    Glow { anchors.centerIn: parent; width: parent.width * 0.45; color: Theme.orbHalo; strength: 1; falloff: 1 }
                    Glow { anchors.centerIn: parent; width: parent.width * 0.16; color: Theme.white; strength: 1; falloff: 1 }
                }
                Connections {
                    target: root
                    function onRunChanged() { bloomIn.restart(); coverIn.stop(); ecl.scale = 0 }
                    function onPhaseChanged() { if (root.phase === 1) coverIn.restart() }
                }
                ParallelAnimation {
                    id: bloomIn
                    NumberAnimation { target: bloom; property: "scale"; from: 0.05; to: 1; duration: 1100; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0.8, 0.2, 1, 1, 1] }
                    NumberAnimation { target: bloom; property: "opacity"; from: 0; to: 1; duration: 330 }
                }
                Binding { target: bloom; property: "opacity"; value: 0.35; when: root.phase >= 1 }
                NumberAnimation { id: coverIn; target: ecl; property: "scale"; from: 0; to: 1; duration: 700; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.6, 0, 0.2, 1, 1, 1] }

                // orbiting rings (orbA 30 px at 150 px / 16 s, orbB 14 px at 118 px / 10 s backwards from 140°)
                RingBubble {
                    readonly property real a: 2 * Math.PI * amb.phase(16)
                    x: win.px(150) * Math.cos(a) - width / 2; y: win.px(150) * Math.sin(a) - height / 2
                    size: win.px(30); strokeAlpha: 1; tone: Theme.bubble
                    opacity: root.phase >= 1 ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 600 } }
                }
                RingBubble {
                    readonly property real a: (140 - 360 * amb.phase(10)) * Math.PI / 180
                    x: win.px(118) * Math.cos(a) - width / 2; y: win.px(118) * Math.sin(a) - height / 2
                    size: win.px(14); strokeAlpha: 1; tone: Theme.bubble
                    opacity: root.phase >= 1 ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 600 } }
                }
                Eclipse {
                    id: ecl
                    x: -width / 2; y: -height / 2
                    size: win.px(184)
                    scale: 0
                    breath: amb.wave(Theme.breathe)
                    Column {
                        anchors.centerIn: parent
                        spacing: win.px(2)
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.now.getHours() < 12 ? "AM" : "PM"; font.family: Theme.mono; font.pixelSize: win.px(10); font.letterSpacing: win.px(3); color: Theme.darkSoft2 }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: root.clockText; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(46); font.letterSpacing: -win.px(46) * 0.05; color: Theme.darkGlow }
                        Text { anchors.horizontalCenter: parent.horizontalCenter; text: Qt.locale("en_US").toString(root.now, "ddd").toUpperCase() + " " + root.now.getDate(); font.family: Theme.mono; font.pixelSize: win.px(10); font.letterSpacing: win.px(2); color: Theme.darkSoft2 }
                    }
                }
            }

            // ---------- the words (phase 2) ----------
            Word {   // GOOD
                x: win.px(40); y: win.py(70); delay: 50
                Column {
                    Text { text: "[go]"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(22); font.letterSpacing: -win.px(22) * 0.02; color: Theme.darkGlow }
                    Big { text: root.greet[0] }
                }
            }
            Word {   // AFTERNOON,
                anchors.right: parent.right; anchors.rightMargin: win.px(40)
                y: win.py(Sys.portrait(win.width, win.height) ? 196 : 70); delay: 120   // portrait: under the first word, not on it
                width: rightCol.width; height: rightCol.height
                Column {
                    id: rightCol
                    Text { anchors.right: parent.right; text: "[go]"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(22); font.letterSpacing: -win.px(22) * 0.02; color: Theme.darkGlow }
                    Big { anchors.right: parent.right; text: root.greet[1] }
                }
            }
            Word {   // the greeting on an arc: M(530,340) Q(720,232) (910,340), centred, Inter Tight 14 #e8e6fa
                delay: 200
                Repeater {
                    id: arc
                    readonly property string s: "welcome back, " + root.userName + " — " + root.ordinal(root.logins) + " login today"
                    // arc-length table of the quadratic
                    readonly property var table: {
                        const P0 = [win.mx(530), win.py(340)], C = [win.mx(720), win.py(232)], P2 = [win.mx(910), win.py(340)]
                        const pts = [], N = 400
                        let L = 0, prev = null
                        for (let i = 0; i <= N; i++) {
                            const t = i / N, a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, c = t * t
                            const p = [a * P0[0] + b * C[0] + c * P2[0], a * P0[1] + b * C[1] + c * P2[1]]
                            if (prev) L += Math.hypot(p[0] - prev[0], p[1] - prev[1])
                            const dx = 2 * (1 - t) * (C[0] - P0[0]) + 2 * t * (P2[0] - C[0]), dy = 2 * (1 - t) * (C[1] - P0[1]) + 2 * t * (P2[1] - C[1])
                            pts.push({ l: L, x: p[0], y: p[1], ang: Math.atan2(dy, dx) * 180 / Math.PI })
                            prev = p
                        }
                        return pts
                    }
                    // fm.height / phase: re-measure once the font is in (advanceWidth() alone isn't a dependency)
                    readonly property var adv: { fm.height; root.phase; const a = []; for (const ch of s) a.push(fm.advanceWidth(ch)); return a }
                    readonly property real total: adv.reduce((x, y) => x + y, 0)
                    function at(l) {   // linear between samples: no jitter in the spacing
                        const T = table
                        for (let i = 1; i < T.length; i++) if (T[i].l >= l) {
                            const a = T[i - 1], b = T[i], f = (l - a.l) / Math.max(1e-6, b.l - a.l)
                            return { x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f, ang: a.ang + (b.ang - a.ang) * f }
                        }
                        return T[T.length - 1]
                    }
                    model: s.length
                    Text {
                        required property int index
                        readonly property real mid: arc.table[arc.table.length - 1].l / 2 - arc.total / 2 + arc.adv.slice(0, index).reduce((x, y) => x + y, 0) + arc.adv[index] / 2
                        readonly property var p: arc.at(mid)
                        text: arc.s[index]
                        font: fm.font
                        color: Theme.darkBright
                        x: p.x - width / 2; y: p.y - fm.ascent
                        transformOrigin: Item.Bottom
                        rotation: p.ang
                    }
                }
                FontMetrics { id: fm; font.family: Theme.display; font.pixelSize: win.px(14) }
            }

            // apps A–D around the eclipse
            Repeater {
                model: [[432, 404], [528, 330], [836, 330], [930, 404]]
                Word {
                    id: ap
                    required property var modelData
                    required property int index
                    readonly property var app: root.apps[index]
                    visible: !!app
                    x: win.mx(modelData[0]); y: win.py(modelData[1]); delay: 300 + 40 * index
                    width: apcol.width + win.px(20); height: apcol.height + win.px(16)
                    Pressable {
                        id: apBtn
                        onHoveredChanged: if (hovered) Sys.sound("hover")
                        anchors.fill: parent
                        onClicked: root.launch(ap.index)
                        Column {
                            id: apcol
                            x: win.px(10); y: win.px(8)
                            Text { text: ap.app ? ap.app.key + "." + ap.app.kind : ""; font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(12); font.letterSpacing: win.px(12) * 0.04; color: apBtn.hovered ? Theme.lilac : Theme.darkGlow }
                            Text { topPadding: win.px(2); text: (ap.index + 1) + " · " + (ap.app ? ap.app.name : ""); font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.darkMuted }
                        }
                    }
                }
            }

            // weather · updates
            Word {
                x: win.px(40); y: win.py(470); delay: 250
                Column {
                    Text { text: "Weather"; font.family: Theme.display; font.pixelSize: win.px(12); color: Theme.darkSoft2 }
                    Text { text: root.weatherText || "—"; font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(12); color: Theme.darkGlow }
                }
            }
            Word {
                anchors.right: parent.right; anchors.rightMargin: win.px(40)
                y: win.py(470); delay: 250
                width: updCol.width; height: updCol.height
                Pressable {
                    id: updBtn
                    onHoveredChanged: if (hovered) Sys.sound("hover")
                    anchors.fill: parent
                    enabled: !!root.updates && (root.updates.repo + root.updates.aur) > 0
                    onClicked: root.openUpdates()
                    Column {
                        id: updCol
                        Text { anchors.right: parent.right; text: "Updates"; font.family: Theme.display; font.pixelSize: win.px(12); color: Theme.darkSoft2 }
                        Text { anchors.right: parent.right; text: root.updatesText; font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(12); color: updBtn.hovered ? Theme.lilac : Theme.darkGlow }
                    }
                }
            }

            // stats stacks
            Word {
                x: win.mx(560); y: win.py(592); delay: 450
                Column { Repeater { model: root.statsL; Stat { required property string modelData; text: modelData } } }
            }
            Word {
                x: win.mx(828); y: win.py(592); delay: 450
                width: sr.width; height: sr.height
                Column { id: sr; Repeater { model: root.statsR; Stat { required property string modelData; anchors.right: parent ? parent.right : undefined; text: modelData } } }
            }

            // fine print: agenda · how to close
            Word {
                x: win.mx(230); y: win.py(690); delay: 500
                Column { Repeater { model: root.agenda; Fine { required property string modelData; text: modelData } } }
            }
            Word {
                x: win.mx(1210) - width; y: win.py(690); delay: 500
                width: fr.width; height: fr.height
                Column {
                    id: fr
                    Fine { anchors.right: parent.right; text: "esc · click outside · opening an app closes this" }
                    Fine { anchors.right: parent.right; text: "startup restore: " + ["ask", "always", "never"].map(m => m === root.restoreMode ? "[" + m + "]" : m).join(" · ") }
                }
            }

            // RESTORE
            Word {
                visible: root.offerRestore || root.restored
                anchors.horizontalCenter: parent.horizontalCenter
                y: win.py(740); delay: 600
                width: rc.width; height: rc.height
                Column {
                    id: rc
                    Text { anchors.horizontalCenter: parent.horizontalCenter; text: "[go]"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(22); font.letterSpacing: -win.px(22) * 0.02; color: Theme.darkGlow }
                    Pressable {
                        id: restBtn
                        onHoveredChanged: if (hovered) Sys.sound("hover")
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: restT.width + win.px(20); height: restT.height
                        onClicked: root.restoreSession()
                        Text {
                            id: restT
                            anchors.centerIn: parent
                            text: root.restored ? "RESTORED" : "RESTORE"
                            font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(76); font.letterSpacing: -win.px(76) * 0.05
                            lineHeight: 0.95
                            color: root.restored || restBtn.hovered ? Theme.lilac : Theme.darkGlow
                            Behavior on color { ColorAnimation { duration: 300 } }
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.restored ? root.session.count + " apps back on their workspaces" : "last session · " + root.sessionNames
                        font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.darkMuted
                    }
                }
            }

            // replay boot
            Pressable {
                id: replayBtn
                onHoveredChanged: if (hovered) Sys.sound("hover")
                anchors { right: parent.right; rightMargin: win.px(24); bottom: parent.bottom; bottomMargin: win.px(20) }
                width: rbT.width + win.px(24); height: win.px(34)
                border.width: 1; border.color: hovered ? Theme.lilac : Qt.alpha(Theme.darkGlow, 0.35)
                onClicked: root.replay()
                Text { id: rbT; anchors.centerIn: parent; text: "↻ replay boot"; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.darkSoft2 }
            }
        }

        FocusScope {
            id: keys
            anchors.fill: parent
            Keys.onPressed: (e) => {
                const k = e.key
                if (k === Qt.Key_Escape) root.hide()
                else if (k >= Qt.Key_1 && k <= Qt.Key_4) root.launch(k - Qt.Key_1)
                else if (k >= Qt.Key_A && k <= Qt.Key_D) root.launch(k - Qt.Key_A)
                else if (k === Qt.Key_R || k === Qt.Key_Return || k === Qt.Key_Enter) root.restoreSession()
                else if (k === Qt.Key_U) { if (root.updates && root.updates.repo + root.updates.aur > 0) root.openUpdates() }
                else if (k === Qt.Key_B) root.replay()
                else return
                e.accepted = true
            }
        }
    }

    // a group that comes in with the words (phase 2): .8 s, rises 18 px, staggered by `delay`
    component Word: Item {
        id: w
        property int delay: 0
        default property alias content: box.data
        implicitWidth: box.childrenRect.width; implicitHeight: box.childrenRect.height
        opacity: 0
        transform: Translate { id: wt; y: 18 }
        Item { id: box; anchors.fill: parent; opacity: root.open ? 1 : 1 - Math.min(1, root.leaveT / 0.26) }   // the exit
        Connections {
            target: root
            function onPhaseChanged() { if (root.phase === 2) wIn.restart(); else if (root.phase === 0) { wIn.stop(); w.opacity = 0; wt.y = 18 } }
        }
        SequentialAnimation {
            id: wIn
            PauseAnimation { duration: w.delay }
            ParallelAnimation {
                NumberAnimation { target: w; property: "opacity"; to: 1; duration: 800; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0.8, 0.2, 1, 1, 1] }
                NumberAnimation { target: wt; property: "y"; to: 0; duration: 800; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.2, 0.8, 0.2, 1, 1, 1] }
            }
        }
    }
    component Big: Text {
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: 104 * u
        font.letterSpacing: -104 * u * 0.055
        lineHeight: 0.86
        color: Theme.darkGlow
    }
    component Stat: Text {
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: 13 * u
        font.letterSpacing: -0.13 * u
        lineHeight: 1
        color: Theme.darkGlow
    }
    component Fine: Text {
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        font.family: Theme.mono; font.pixelSize: 10 * u
        lineHeightMode: Text.FixedHeight; lineHeight: 17 * u
        color: Theme.darkSoft2
    }
}
