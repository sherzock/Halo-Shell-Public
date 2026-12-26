// Music panel of the "visualizer" plugin (2026-12-03: was music/Music.qml, a part of the shell; now it comes and
// goes with the plugin — the bar's cava opens it, the island's music face too while the plugin is on).
// Music (2026-11-24): the music screen, mockup 06 (Music.dc.html — drawn there in the paper theme; here every
// colour is a Theme token, so it follows dark / light). Mockup px 1440×900, y from the screen top (the
// window starts under the real 44 px bar). Behaviour ported from the old music-menu/Music.qml:
//   - the player: music players before browsers (browsers only when nothing else); MPRIS position is
//     polled (1 s, 10 Hz for the lyrics) because it isn't notified while it moves
//   - output + player in the top right (audio-backend.sh, live via pactl subscribe)
//   - the waveform is cava (cava-panel.conf next to this file, 48 bars 0–16) mirrored, only while playing;
//     the thin vertical line in it is the playhead
//   - progress (click / drag seeks), previous / play / next
//   - 10-band EQ (eq-backend.sh: state | toggle | preset NAME | band I DB): drag a band, double-click = 0 dB,
//     wheel ±1; presets; EQ ON / OFF
//   - synced lyrics (lyrics-backend.py; in browsers only YouTube Music), shown / hidden with L (remembered in
//     ~/.local/state/hypr-music-menu/lyrics, as the old menu)
// The spinning CD of the old menu is dropped: the orb stands in for the cover and breathes while it plays.
// Keys: space play/pause · ←/→ track · ⇧←/⇧→ seek 5 s · E eq on/off · P next preset · ,/. choose a band,
// ↑/↓ its gain, 0 flattens it · L lyrics · Esc close.
// IPC: quickshell ipc -c halo call plugin toggle visualizer ALIGN → opened | closed (qs-menu.sh contract) | close.
// Everything that polls or animates runs only while open.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../../common"

Scope {
    id: root
    property bool open: false
    // opens on the monitor with focus (2026-11-26), and stays there while open
    property var halo                       // from shell.qml: this plugin's settings (cfg) and the rest
    property var scr: Quickshell.screens[0]
    Connections { target: root; function onOpenChanged() { if (root.open) root.scr = Sys.focusedScreen } }
    function show() { open = true; audioP.running = true; eqP.running = true; lyricsWait.restart(); Sys.sound("open"); Qt.callLater(() => keys.forceActiveFocus()) }
    function hide() { if (!open) return; open = false; Sys.sound("close") }
    // IPC: shell.qml's "plugin" handler loads this panel on its first call and forwards to these (on demand:
    // ~17 MB until first opened)
    readonly property QtObject ipc: QtObject {
        function toggle(align: string): string { if (root.open) { root.hide(); return "closed" } root.show(); return "opened" }
        function close(): void { root.hide() }
    }
    Ambient { id: amb; running: root.open }

    // ---------- player ----------
    readonly property var player: Media.player   // common/Media.qml picks it
    readonly property bool playing: !!player && player.isPlaying
    property real pos: 0
    Timer {
        running: root.open && !!root.player
        interval: root.lyricsShown && root.playing ? 100 : 1000; repeat: true; triggeredOnStart: true
        onTriggered: { root.player.positionChanged(); root.pos = root.player.position }
    }
    readonly property real len: player && player.length > 0 ? player.length : 0
    function fmt(s) { s = Math.max(0, Math.floor(s)); return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0") }
    function seek(t) { if (player && player.canSeek && len > 0) { player.position = Math.max(0, Math.min(len - 1, t)); pos = player.position } }

    // ---------- output ----------
    property var audio: ({})
    readonly property var sink: (audio.sinks || []).find(s => s.name === audio.sink) || null
    Proc { part: "music"; id: audioP; command: ["bash", Sys.backends + "/audio-backend.sh", "state"]; stdout: StdioCollector { onStreamFinished: { try { root.audio = JSON.parse(text) } catch (e) { audioP.bad(e, text) } } } }
    Process {
        command: ["pactl", "subscribe"]; running: root.open
        stdout: SplitParser { onRead: (l) => { if (l.includes("sink") || l.includes("server")) audioWait.restart() } }
    }
    Timer { id: audioWait; interval: 300; onTriggered: if (!audioP.running) audioP.running = true; else restart() }

    // ---------- cava ----------
    property var spectrum: []
    Process {
        running: root.playing && root.open
        command: ["cava", "-p", String(Qt.resolvedUrl("cava-panel.conf")).replace(/^file:\/\//, "")]
        stdout: SplitParser { onRead: (l) => root.spectrum = l.split(";").filter(v => v !== "").map(Number) }
        onRunningChanged: if (!running) root.spectrum = []
    }

    // ---------- EQ ----------
    readonly property string eqBackend: Sys.backends + "/eq-backend.sh"
    property var eq: ({})
    property int band: 5
    function eqRun(args, changes) {
        if (changes) eq = Object.assign({}, eq, changes)
        Quickshell.execDetached(["bash", eqBackend].concat(args.map(String)))
        eqWait.restart()
    }
    function setBand(i, db) {
        db = Math.max(-12, Math.min(12, Math.round(db)))
        if (!eq.gains || eq.gains[i] === db) return
        const g = eq.gains.slice(); g[i] = db
        eqRun(["band", i, db], { gains: g, preset: "Custom", on: true })
    }
    function setPreset(name) { if (eq.presets && eq.presets[name]) eqRun(["preset", name], { preset: name, gains: eq.presets[name], on: true }) }
    function nextPreset() {
        const names = eq.presets ? Object.keys(eq.presets) : []
        if (names.length) setPreset(names[(names.indexOf(eq.preset) + 1) % names.length])
    }
    Proc { part: "visualizer"; id: eqP; command: ["bash", root.eqBackend, "state"]; stdout: StdioCollector { onStreamFinished: { try { root.eq = JSON.parse(text) } catch (e) { eqP.bad(e, text) } } } }
    Timer { id: eqWait; interval: 700; onTriggered: if (!eqP.running) eqP.running = true; else restart() }
    FileView { path: Sys.home + "/.local/state/hypr-eq/state.json"; watchChanges: true; printErrors: false; onFileChanged: if (root.open) eqWait.restart() }
    readonly property var shortPresets: [["Flat", "flat"], ["Bass Boost", "bass"], ["Vocal", "vocal"], ["Loudness", "loud"], ["Treble Boost", "treble"]]

    // ---------- lyrics ----------
    property var lyrics: []
    readonly property string trackKey: player ? player.trackArtist + "\n" + player.trackTitle : ""
    readonly property bool lyricsAllowed: !!player && player.trackTitle !== ""
        && (!Media.isBrowser(player) || /music\.youtube\.com/.test(String(player.metadata["xesam:url"] || "")))
    onTrackKeyChanged: { lyrics = []; lyricsWait.restart() }
    Timer { id: lyricsWait; interval: 400; onTriggered: root.fetchLyrics() }
    function fetchLyrics() {
        if (!lyricsAllowed || !open) return
        if (lyricsP.running) { lyricsP.again = true; return }
        lyricsP.key = trackKey
        lyricsP.command = ["python3", Sys.backends + "/lyrics-backend.py", player.trackTitle, player.trackArtist,
                           player.trackAlbum || "", String(len), String(player.metadata["xesam:url"] || "")]
        lyricsP.running = true
    }
    Proc { part: "music";
        id: lyricsP
        property string key
        property bool again: false
        stdout: StdioCollector { onStreamFinished: { try { if (lyricsP.key === root.trackKey) root.lyrics = JSON.parse(text).lines || [] } catch (e) { lyricsP.bad(e, text) } } }
        onExited: if (again) { again = false; root.fetchLyrics() }
    }
    FileView { id: lyricsPref; path: Sys.home + "/.local/state/hypr-music-menu/lyrics"; blockLoading: true; printErrors: false }
    property bool showLyrics: lyricsPref.text().trim() !== "off"
    function toggleLyrics() {
        showLyrics = !showLyrics
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$(dirname \"$1\")\" && echo $2 > \"$1\"", "sh", lyricsPref.path, showLyrics ? "on" : "off"])
    }
    readonly property bool lyricsShown: showLyrics && lyrics.length > 0
    readonly property int line: {
        let i = -1
        for (let k = 0; k < lyrics.length && lyrics[k].t <= pos + 0.15; k++) i = k
        return i
    }
    function lyricAt(i) { return i >= 0 && i < lyrics.length ? (lyrics[i].l || lyrics[i].text || "") : "" }

    // ================= the screen =================
    PanelWindow {
        id: win
        FitProbe { name: "music"; window: win }   // halo fit (tools/test-screens.sh)
        visible: root.open || stage.opacity > 0
        screen: root.scr
        WlrLayershell.namespace: "plugin-visualizer"
        Cover { name: "plugin-visualizer"; on: root.open }   // the desktop steps back meanwhile (2026-12-16)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore   // full screen, over the bar (2026-11-25, the user's call)
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        // 2026-12-24: the mockup (1440×900) fits whichever side is tighter (a 21:9 screen). 2026-12-26, portrait: a
        // 1100×1440 frame — the player and the equalizer (980 mockup px wide) keep the full width, the lyrics go under
        readonly property bool portrait: Sys.portrait(width, height)
        readonly property real u: portrait ? Math.min(width / 1100, height / 1440) : Math.min(height / 900, width / 1440)
        function at(land, port) { return portrait ? port : land }
        function px(v) { return v * u }
        function py(v) { return v * u }   // mockup y (the bar strip is empty backdrop now)
        readonly property color line: Qt.alpha(Theme.glow, 0.45)

        Item {
            id: stage
            anchors.fill: parent
            opacity: root.open ? 1 : 0
            // closing: the content leaves first (Enter's exit, .3 s), the veil follows a beat later (2026-11-25)
            Behavior on opacity { NumberAnimation { duration: root.open ? 250 : 380; easing.type: root.open ? Easing.Linear : Easing.InQuad } }
            Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.ink, 0.95) }
            Grain { anchors.fill: parent; t: amb.t; strength: 0.15 }
            MouseArea { anchors.fill: parent; onClicked: root.hide() }
            // the content, revealed by Enter on every open (2026-11-25); the veil, glow and grain above just fade
            Item {
                id: content
                // 2026-12-24: the mockup stage, centred — on a 21:9 screen it hugged the left and left a third empty
                width: win.px(win.at(1440, 1100)); height: win.px(win.at(900, 1440)); anchors.centerIn: parent

                // ---------- [01] the frame ----------
                Rectangle { x: win.px(80); y: win.py(76); width: win.px(942); height: win.px(422); color: "transparent"; border.width: 1; border.color: win.line
                            MouseArea { anchors.fill: parent } }
                Rectangle { x: win.px(168); y: win.py(60); width: 1; height: win.px(450); color: win.line }      // overshooting rules
                Rectangle { x: win.px(60); y: win.py(420); width: win.px(980); height: 1; color: win.line }
                Text {   // "audio", rotated, in the left column
                    x: win.px(130) - width / 2; y: win.py(154) - height / 2
                    rotation: -90
                    text: "audio"
                    font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(60); font.letterSpacing: -win.px(60) * 0.06
                    color: Theme.glow
                }
                Orb {
                    x: win.px(315) - width / 2; y: win.py(237) - height / 2
                    size: win.px(252)
                    glowReach: 0.22; glowStrength: 0.7
                    pulse: root.playing ? amb.wave(Theme.breathe) : 0
                }
                Shape {   // the thin 8-point star
                    x: win.px(213); y: win.py(390)
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: Theme.soft; strokeWidth: Math.max(1, win.px(1.2)); fillColor: "transparent"
                        PathMultiline {
                            paths: [0, 45, 90, 135].map(a => { const r = win.px(16), t = a * Math.PI / 180
                                return [Qt.point(-r * Math.cos(t), -r * Math.sin(t)), Qt.point(r * Math.cos(t), r * Math.sin(t))] })
                        }
                    }
                }
                // waveform: cava, mirrored; dots when quiet
                Item {
                    id: wave
                    x: win.px(456); y: win.py(237); width: win.px(476)
                    Repeater {
                        model: 48
                        Rectangle {
                            required property int index
                            readonly property real v: (root.spectrum[index] || 0) / 16
                            x: index * wave.width / 48
                            width: Math.max(2, win.px(3)); radius: width / 2
                            height: Math.max(win.px(3), win.px(116) * v)
                            y: -height / 2
                            color: Theme.peri
                            Behavior on height { NumberAnimation { duration: 60 } }
                        }
                    }
                    Rectangle {   // playhead
                        x: root.len > 0 ? wave.width * root.pos / root.len : wave.width * 0.35
                        y: -win.px(141); width: 1; height: win.px(300); color: win.line
                    }
                }
                Column {
                    anchors.right: parent.right; anchors.rightMargin: parent.width - win.px(999); y: win.py(93)
                    Repeater {
                        model: ["OUTPUT " + (root.sink ? root.sink.label.toLowerCase() : "—"),
                                "PLAYER " + (root.player ? (root.player.identity || "").toLowerCase() : "none"),
                                "music players first"]
                        Text { required property string modelData; anchors.right: parent.right; text: modelData; font.family: Theme.mono; font.pixelSize: win.px(11); font.letterSpacing: win.px(1); lineHeight: 1.15; color: Theme.soft }
                    }
                }
                Text {
                    x: win.px(205); y: win.py(428); width: win.px(560); elide: Text.ElideRight
                    text: root.player && root.player.trackTitle ? "[" + Sys.oneLine(root.player.trackTitle) + "]" : "[nothing playing]"
                    textFormat: Text.PlainText; maximumLineCount: 1
                    font.family: Theme.serif; font.pixelSize: win.px(46); color: Theme.glow
                }
                Text {
                    anchors.right: parent.right; anchors.rightMargin: parent.width - win.px(993); y: win.py(461); width: win.px(220); horizontalAlignment: Text.AlignRight; elide: Text.ElideLeft
                    text: root.player ? [root.player.trackArtist, root.player.trackAlbum].filter(x => x).map(x => "[" + Sys.oneLine(x) + "]").join(" · ") : ""
                    textFormat: Text.PlainText; maximumLineCount: 1
                    font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft
                }

                // ---------- progress ----------
                Item {
                    id: prog
                    x: win.px(80); y: win.py(530) - height / 2; width: win.px(940); height: win.px(26)
                    readonly property real f: root.len > 0 ? Math.min(1, root.pos / root.len) : 0
                    Rectangle {
                        anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: win.px(10); radius: height / 2
                        color: Qt.alpha(Theme.glow, 0.12)
                        Rectangle {
                            width: Math.max(height, parent.width * prog.f); height: parent.height; radius: height / 2
                            gradient: Gradient { orientation: Gradient.Horizontal
                                GradientStop { position: 0; color: Qt.alpha(Theme.glow, 0.45) }
                                GradientStop { position: 1; color: Qt.alpha(Theme.glow, 0.25) } }
                        }
                    }
                    Orb { x: prog.width * prog.f - width / 2; anchors.verticalCenter: parent.verticalCenter; size: win.px(26); glowReach: 0.3; glowStrength: 0.6 }
                    MouseArea {
                        anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                        onPressed: (m) => root.seek(root.len * m.x / width)
                        onPositionChanged: (m) => { if (pressed) root.seek(root.len * Math.max(0, Math.min(1, m.x / width))) }
                    }
                }
                Text { x: win.px(80); y: win.py(553); text: "[ " + root.fmt(root.pos) + " ]"; font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft }
                Text { x: win.px(550) - width / 2; y: win.py(553); text: "[ " + (root.sink ? (root.sink.kind || "audio") : "audio") + " ]"; font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft }
                Text { anchors.right: parent.right; anchors.rightMargin: parent.width - win.px(1020); y: win.py(553); text: "[ " + (root.len > 0 ? root.fmt(root.len) : "–:––") + " ]"; font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft }

                // ---------- controls ----------
                Row {
                    x: win.px(80); y: win.py(580)
                    spacing: win.px(14)
                    Ctl { size: 48; glyph: "prev"; onClicked: if (root.player) root.player.previous() }
                    Item {
                        width: win.px(64); height: width
                        anchors.verticalCenter: parent.verticalCenter
                        Orb { anchors.fill: parent; size: parent.width; glowReach: 0.25; glowStrength: 0.6; pulse: root.playing ? amb.wave(Theme.breathe) : 0 }
                        Glyph { anchors.centerIn: parent; kind: root.playing ? "pause" : "play"; tone: Theme.ink; s: win.px(16) }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: if (root.player) root.player.togglePlaying() }
                    }
                    Ctl { size: 48; glyph: "next"; onClicked: if (root.player) root.player.next() }
                }
                Text { x: win.px(292); y: win.py(606); text: "space play · ← → track · E eq · P preset · , . ↑ ↓ band · L lyrics · esc"; font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft }

                // ---------- [02] equalizer ----------
                Text { x: win.px(80); y: win.py(677); text: "[02] EQUALIZER · 10 BANDS · ±12 dB" + (root.eq.preset && !root.shortPresets.some(p => p[0] === root.eq.preset) ? " · " + root.eq.preset.toLowerCase() : ""); font.family: Theme.mono; font.pixelSize: win.px(11); font.letterSpacing: win.px(1); color: Theme.soft }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: parent.width - win.px(1020); y: win.py(668)
                    spacing: win.px(14)
                    Repeater {
                        model: root.shortPresets
                        Text {
                            id: pr
                            required property var modelData
                            readonly property bool on: !!root.eq.on && root.eq.preset === modelData[0]
                            anchors.verticalCenter: parent.verticalCenter
                            text: "[ " + modelData[1] + " ]"
                            font.family: Theme.mono; font.pixelSize: win.px(12); font.bold: on; font.underline: on
                            color: prma.containsMouse ? Theme.lilac : Theme.glow
                            MouseArea { id: prma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.setPreset(pr.modelData[0]) }
                        }
                    }
                    Rectangle {
                        width: eqOn.width + win.px(20); height: win.px(30)
                        color: root.eq.on ? Theme.glow : "transparent"; border.width: 1; border.color: Theme.glow
                        Text { id: eqOn; anchors.centerIn: parent; text: root.eq.on ? "EQ ON" : "EQ OFF"; font.family: Theme.mono; font.pixelSize: win.px(11); color: root.eq.on ? Theme.ink : Theme.glow }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.eqRun(["toggle"], { on: !root.eq.on }) }
                    }
                }
                Item {
                    id: eqA
                    x: win.px(80); y: win.py(704); width: win.px(940); height: win.px(144)
                    opacity: root.eq.on ? 1 : 0.45
                    function bx(i) { return win.px(47 + i * 94) }
                    function by(g) { return win.px(72 - g * 6) }            // 0 dB on the middle rule, 6 px / dB
                    Repeater { model: 5; Rectangle { required property int index; y: win.px(24 + index * 24); width: eqA.width; height: 1; color: Qt.alpha(Theme.glow, 0.35) } }
                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            strokeColor: Theme.peri; strokeWidth: Math.max(1, win.px(1.4)); fillColor: "transparent"
                            PathPolyline { path: (root.eq.gains || []).map((g, i) => Qt.point(eqA.bx(i), eqA.by(g))) }
                        }
                    }
                    Repeater {
                        model: root.eq.gains || []
                        Item {
                            id: bd
                            required property var modelData
                            required property int index
                            readonly property bool chosen: root.band === index
                            x: eqA.bx(index) - win.px(30); width: win.px(60); height: eqA.height
                            Rectangle { x: parent.width / 2 + win.px(7); y: eqA.by(bd.modelData) - win.px(34); width: Math.max(1, win.px(1.5)); height: win.px(34); color: Theme.glow }
                            Orb {
                                x: parent.width / 2 - width / 2; y: eqA.by(bd.modelData) - height / 2
                                size: win.px(bd.chosen ? 20 : 17); glowReach: bd.chosen ? 0.6 : 0.15; glowStrength: 0.6
                                Rectangle { anchors.fill: parent; radius: width / 2; color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.ink, 0.6) }
                            }
                            MouseArea {
                                anchors.fill: parent; cursorShape: Qt.SizeVerCursor
                                function dbAt(y) { return (win.px(72) - y) / win.px(6) }
                                onPressed: (m) => { root.band = bd.index; root.setBand(bd.index, dbAt(m.y)) }
                                onPositionChanged: (m) => { if (pressed) root.setBand(bd.index, dbAt(m.y)) }
                                onDoubleClicked: root.setBand(bd.index, 0)
                                onWheel: (w) => root.setBand(bd.index, bd.modelData + (w.angleDelta.y > 0 ? 1 : -1))
                            }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; y: win.px(142); text: (root.eq.bands || [])[bd.index] || ""; font.family: Theme.mono; font.pixelSize: win.px(10); font.bold: bd.chosen; color: Theme.soft }
                        }
                    }
                }

                // ---------- [03] lyrics ----------
                Item {
                    x: win.px(win.at(1080, 80)); y: win.py(win.at(85, 900)); width: win.px(win.at(280, 940)); height: win.px(win.at(700, 470))
                    MouseArea { anchors.fill: parent }
                    Text { text: "[03] LYRICS · " + (root.lyricsShown ? "SYNCED" : !root.showLyrics ? "HIDDEN" : "NONE"); font.family: Theme.mono; font.pixelSize: win.px(11); font.letterSpacing: win.px(1); color: Theme.soft }
                    Text { anchors.right: parent.right; text: "[ L ]"; font.family: Theme.mono; font.pixelSize: win.px(11); font.letterSpacing: win.px(1); color: Theme.soft
                           MouseArea { anchors.fill: parent; anchors.margins: -win.px(6); cursorShape: Qt.PointingHandCursor; onClicked: root.toggleLyrics() } }
                    Text {
                        visible: !root.lyricsShown
                        y: win.px(52); width: parent.width; wrapMode: Text.Wrap
                        text: !root.player ? "nothing is playing." : !root.showLyrics ? "lyrics hidden. L brings them back." : !root.lyricsAllowed ? "no lyrics for videos." : "no synced lyrics for this one."
                        font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(22); color: Theme.soft2
                    }
                    Column {
                        visible: root.lyricsShown
                        y: win.px(52); width: parent.width
                        spacing: win.px(14)
                        Repeater {
                            model: 2
                            Text { required property int index; text: root.lyricAt(root.line - 2 + index).toLowerCase() || " "; width: parent.width; elide: Text.ElideRight
                                   font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.muted }
                        }
                        Rectangle {
                            width: parent.width; height: curT.implicitHeight + win.px(48)
                            color: "transparent"; border.width: 1; border.color: Theme.glow
                            Rectangle { x: win.px(24); y: win.px(36); width: win.px(14); height: width; color: "transparent"; border.width: Math.max(1, win.px(1.5)); border.color: Theme.glow }
                            Text {
                                id: curT
                                x: win.px(52); y: win.px(24); width: parent.width - win.px(76)
                                text: root.line >= 0 ? root.lyricAt(root.line).toLowerCase() || "♪" : "…"
                                wrapMode: Text.Wrap; lineHeight: 0.92
                                font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(29); font.letterSpacing: -win.px(29) * 0.04
                                color: Theme.glow
                            }
                        }
                        Item { width: 1; height: win.px(10) }
                        Repeater {
                            model: 4
                            Text { required property int index; text: root.lyricAt(root.line + 1 + index).toLowerCase(); width: parent.width; elide: Text.ElideRight
                                   font.family: Theme.serif; font.pixelSize: win.px(22); color: Theme.soft; opacity: 1 - index * 0.15 }
                        }
                    }
                }
                Text { anchors.right: parent.right; anchors.rightMargin: parent.width - win.px(win.at(1360, 1020)); y: win.py(win.at(847, 1396)); text: "THEME · " + (Theme.light ? "LIGHT" : "DARK") + " · CTRL+T IN THEME CENTER"; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(1.6); color: Theme.soft }
            }
            Enter { target: content; when: root.open }
        }

        FocusScope {
            id: keys
            anchors.fill: parent
            Keys.onPressed: (e) => {
                const k = e.key, sh = e.modifiers & Qt.ShiftModifier, p = root.player
                if (k === Qt.Key_Escape) root.hide()
                else if (k === Qt.Key_Space) { if (p) p.togglePlaying() }
                else if (k === Qt.Key_Left) { if (sh) root.seek(root.pos - 5); else if (p) p.previous() }
                else if (k === Qt.Key_Right) { if (sh) root.seek(root.pos + 5); else if (p) p.next() }
                else if (k === Qt.Key_E) root.eqRun(["toggle"], { on: !root.eq.on })
                else if (k === Qt.Key_P) root.nextPreset()
                else if (k === Qt.Key_L) root.toggleLyrics()
                else if (k === Qt.Key_Comma) root.band = Math.max(0, root.band - 1)
                else if (k === Qt.Key_Period) root.band = Math.min(9, root.band + 1)
                else if (k === Qt.Key_Up && root.eq.gains) root.setBand(root.band, root.eq.gains[root.band] + 1)
                else if (k === Qt.Key_Down && root.eq.gains) root.setBand(root.band, root.eq.gains[root.band] - 1)
                else if (k === Qt.Key_0 && root.eq.gains) root.setBand(root.band, 0)
                else return
                e.accepted = true
            }
        }
    }

    // a round control: prev / next ring
    component Ctl: Item {
        id: c
        property real size: 48
        property string glyph
        signal clicked()
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        width: size * u; height: width
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        Rectangle { anchors.fill: parent; radius: width / 2; color: cma.containsMouse ? Qt.alpha(Theme.peri, 0.18) : "transparent"; border.width: Math.max(1, 1.3 * c.u); border.color: Theme.glow }
        Glyph { anchors.centerIn: parent; kind: c.glyph; tone: Theme.glow; s: 13 * c.u }
        MouseArea { id: cma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: c.clicked() }
    }
    // play / pause / prev / next drawn as shapes (no icon font)
    component Glyph: Shape {
        id: g
        property string kind
        property color tone
        property real s: 14
        width: s; height: s
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: 0; strokeColor: "transparent"; fillColor: g.tone
            PathPolyline {
                path: g.kind === "play" ? [Qt.point(g.s * 0.15, 0), Qt.point(g.s, g.s / 2), Qt.point(g.s * 0.15, g.s), Qt.point(g.s * 0.15, 0)]
                    : g.kind === "pause" ? [Qt.point(g.s * 0.12, 0), Qt.point(g.s * 0.4, 0), Qt.point(g.s * 0.4, g.s), Qt.point(g.s * 0.12, g.s), Qt.point(g.s * 0.12, 0)]
                    : g.kind === "next" ? [Qt.point(0, 0), Qt.point(g.s * 0.72, g.s / 2), Qt.point(0, g.s), Qt.point(0, 0)]
                    : [Qt.point(g.s, 0), Qt.point(g.s * 0.28, g.s / 2), Qt.point(g.s, g.s), Qt.point(g.s, 0)]
            }
        }
        ShapePath {   // the second bar (pause) / the stop line (prev, next)
            strokeWidth: 0; strokeColor: "transparent"; fillColor: g.kind === "play" ? "transparent" : g.tone
            PathPolyline {
                path: g.kind === "pause" ? [Qt.point(g.s * 0.6, 0), Qt.point(g.s * 0.88, 0), Qt.point(g.s * 0.88, g.s), Qt.point(g.s * 0.6, g.s), Qt.point(g.s * 0.6, 0)]
                    : g.kind === "next" ? [Qt.point(g.s * 0.78, 0), Qt.point(g.s, 0), Qt.point(g.s, g.s), Qt.point(g.s * 0.78, g.s), Qt.point(g.s * 0.78, 0)]
                    : g.kind === "prev" ? [Qt.point(0, 0), Qt.point(g.s * 0.22, 0), Qt.point(g.s * 0.22, g.s), Qt.point(0, g.s), Qt.point(0, 0)]
                    : []
            }
        }
    }
}
