// Themes (2026-11-24): the theme centre, SUPER+SHIFT+T, mockup 12 / 12b (Themes.dc.html; mockup px 1440×900,
// y from the screen top). Behaviour ported from the old theme-center: dark / light, colours HALO or from the
// wallpaper, the wallpaper picker (hypr/scripts/wallpaper.sh list | fav), search, favourites, random.
// Differences, on purpose:
//  - nothing changes until APPLY (⏎): the left column previews the pending choice — a mini desktop in that
//    mode + accent, and six swatches. The old centre applied every click at once.
//  - the first wallpaper is HALO's own horizon (wallpaper/Wallpaper.qml); the rest are the images in
//    ~/Backgrounds. Picking an image hides the horizon so awww's image shows (state file `wallpaper`).
//  - "from the wallpaper" takes the accent from the image's palette (wallpaper.sh's colours): the most
//    colourful one, and a light tint of it as glow. Ground, text and muted stay HALO's.
//  - random (Ctrl+R) picks — among the favourites if there are any, like wallpaper.sh random — but does not
//    apply.
// APPLY runs tools/theme-apply.sh: image → apps (the old apply-theme.sh until phase 8) → HALO state; the
// APPLIES TO row lights up as it goes.
// Keys: typing filters · ← → ↑ ↓ move · ⏎ apply · Ctrl+F favourite · Ctrl+T mode · Ctrl+W colours ·
// Ctrl+R random · Esc clears the search, then closes. IPC "themes": toggle(ARG) → opened | closed, close().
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
    readonly property string wallScript: Sys.hyprScripts + "/wallpaper.sh"

    // pending choice
    property bool light: Theme.light
    property bool wall: Theme.wallColours
    property string query: ""
    property bool favOnly: false
    property int sel: 0
    // apply progress: -1 idle, 0..3 running, 4 done
    property int step: -1

    function show() {
        light = Theme.light; wall = Theme.wallColours
        query = ""; field.text = ""; favOnly = false; step = -1
        loadWalls()
        open = true
        Sys.sound("open")
        Qt.callLater(() => field.forceActiveFocus())
    }
    function hide() { if (!open) return; open = false; Sys.sound("close") }
    // IPC "themes": the handler lives in shell.qml, which loads this part on the first call (2026-11-26,
    // memory); these are the functions it forwards to.
    readonly property QtObject ipc: ipcFns
    QtObject {
        id: ipcFns
        function toggle(arg: string): string { if (root.open) { root.hide(); return "closed" } root.show(); return "opened" }
        function close(): void { root.hide() }
    }

    // ---------- wallpapers ----------
    property var walls: []
    FileView { id: stateWall; path: Theme.stateDir + "/wallpaper"; printErrors: false; watchChanges: true; onFileChanged: reload() }
    readonly property string curWall: stateWall.loaded ? stateWall.text().trim() || "horizon" : "horizon"
    function loadWalls() { if (!lister.running) { lister.buf = []; lister.running = true } }
    Proc { part: "themes";
        id: lister
        property var buf: []
        command: ["bash", root.wallScript, "list"]
        stdout: SplitParser { onRead: (line) => { try { lister.buf.push(JSON.parse(line)) } catch (e) { lister.bad(e, line) } } }
        onExited: {
            root.walls = buf
            const i = root.shown.findIndex(w => w.path === root.curWall)
            root.sel = Math.max(0, i)
            grid.positionViewAtIndex(root.sel, GridView.Contain)
        }
    }
    readonly property var horizonEntry: ({ path: "horizon", name: "horizon", thumb: "", colors: [], fav: false, horizon: true })
    readonly property var shown: {
        const q = query.toLowerCase().trim()
        const list = [horizonEntry].concat(walls.slice().sort((a, b) => (b.fav - a.fav) || a.name.localeCompare(b.name)))
        return list.filter(w => (!favOnly || w.fav || w.horizon) && (!q || w.name.toLowerCase().includes(q)))
    }
    readonly property var cur: shown[Math.min(sel, shown.length - 1)] || horizonEntry
    function toggleFav(w) {
        if (!w || w.horizon) return
        walls = walls.map(x => x.path === w.path ? Object.assign({}, x, { fav: !x.fav }) : x)
        Quickshell.execDetached(["bash", wallScript, "fav", w.path])
    }
    function random() {
        const imgs = shown.filter(w => !w.horizon)
        const favs = imgs.filter(w => w.fav)
        const pool = (favs.length ? favs : imgs).filter(w => w.path !== cur.path)
        if (!pool.length) return
        const w = pool[Math.floor(Math.random() * pool.length)]
        sel = shown.indexOf(w)
    }
    function nameOf(w) { return w.horizon ? "horizon" : w.name.replace(/\.[^.]+$/, "") }

    // accent + glow from an image's palette: the most colourful swatch, glow = a light tint of it
    function palOf(w) {
        const cs = (w && w.colors) || []
        let best = null, bestScore = -1
        for (const h of cs) {
            const c = Qt.color(h)
            const score = c.hslSaturation * (1 - Math.abs(c.hslLightness - 0.55) * 1.4)
            if (score > bestScore) { bestScore = score; best = c }
        }
        // a black-and-white photo has no accent to give: "from the wallpaper" is then unavailable
        if (!best || best.hslSaturation < 0.15 || best.hslHue < 0) return {}
        const accent = Qt.hsla(best.hslHue, Math.max(0.45, best.hslSaturation), Math.min(0.68, Math.max(0.5, best.hslLightness)), 1)
        const glow = Qt.tint(accent, Qt.rgba(1, 1, 1, 0.62))
        return { accent: accent.toString(), glow: glow.toString() }
    }
    readonly property bool wallUsable: !cur.horizon && !!palOf(cur).accent
    readonly property var base: Theme.basePalette(light)
    readonly property var acc: Theme.accentFamily(light, wall && wallUsable, palOf(cur))

    function apply() {
        if (step >= 0 && step < 4) return
        step = 0
        applier.command = [Sys.tools + "/theme-apply.sh", light ? "light" : "dark",
                           wall && wallUsable ? "wall" : "halo", cur.path, JSON.stringify(palOf(cur))]
        applier.running = true
        Sys.sound("select")
    }
    Proc { part: "themes";
        id: applier
        stdout: SplitParser { onRead: (l) => { const m = /^step (\d)/.exec(l); if (m) root.step = Number(m[1]); else if (l === "done") root.step = 4 } }
        onExited: (code) => { root.step = code === 0 ? 4 : -1 }
    }
    readonly property var apps: ["kitty", "btop", "Zen", "spicetify", "vesktop", "mpv", "Qt / GTK", "GRUB", "SDDM", "Plymouth"]

    Ambient { id: amb; running: root.open; fps: 12 }

    PanelWindow {
        id: win
        FitProbe { name: "themes"; window: win }   // halo fit (tools/test-screens.sh)
        visible: root.open || stage.opacity > 0
        screen: root.scr
        WlrLayershell.namespace: "theme-center"
        Cover { name: "theme-center"; on: root.open }   // the desktop steps back meanwhile (2026-12-16)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.open ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore   // full screen, over the bar (2026-11-25, the user's call)
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        // 2026-12-24: the mockup (1440×900) fits whichever side is tighter (a 21:9 screen); 2026-12-26: on a portrait
        // screen the frame turns to 900×1440 — mode, colours and preview on top, the wallpapers below
        readonly property bool portrait: Sys.portrait(width, height)
        readonly property real u: Sys.mockU(width, height)
        function at(land, port) { return portrait ? port : land }
        function px(v) { return v * u }
        function py(v) { return v * u }   // mockup y (the bar strip is empty backdrop now)

        Item {
            id: stage
            anchors.fill: parent
            opacity: root.open ? 1 : 0
            // closing: the content leaves first (Enter's exit, .3 s), the veil follows a beat later (2026-11-25)
            Behavior on opacity { NumberAnimation { duration: root.open ? 220 : 380; easing.type: root.open ? Easing.Linear : Easing.InQuad } }
            Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.ink, 0.9) }
            Glow { x: win.px(980) - width / 2; y: win.py(820) - height / 2; width: win.px(1100); color: Theme.peri; strength: 0.22; falloff: 1 }
            Grain { anchors.fill: parent; t: amb.t; strength: 0.14 }
            MouseArea { anchors.fill: parent; onClicked: root.hide() }
            // the content, revealed by Enter on every open (2026-11-25); the veil, glow and grain above just fade
            Item {
                id: content
                // the mockup stage, centred (2026-12-26: it filled the screen, so on a 21:9 one the left column sat
                // at the far left and the apply button at the far right)
                width: win.px(win.at(1440, 900)); height: win.px(win.at(900, 1440)); anchors.centerIn: parent

                Text { x: win.px(64); y: win.py(66); text: "[go]"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(20); font.letterSpacing: -win.px(20) * 0.04; color: Theme.glow }
                Text { x: win.px(60); y: win.py(70); text: "THEME"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(116); font.letterSpacing: -win.px(116) * 0.055; color: Theme.glow }

                // ---------- left: mode, colours, preview ----------
                Lbl { x: win.px(64); y: win.py(228); text: "[A] MODE · CTRL+T" }
                Seg { x: win.px(64); y: win.py(249); a: "dark"; b: "light"; second: root.light; onPicked: (v) => root.light = v }
                Lbl { x: win.px(64); y: win.py(306); text: "[B] COLOURS · CTRL+W" }
                Seg {
                    x: win.px(64); y: win.py(327); a: "HALO periwinkle"; b: "from the wallpaper"; second: root.wall
                    dimB: !root.wallUsable
                    onPicked: (v) => root.wall = v
                }
                Lbl { x: win.px(64); y: win.py(386); text: "[C] PREVIEW" + (root.wall && !root.wallUsable ? (root.cur.horizon ? " · THE HORIZON IS HALO'S OWN" : " · NO COLOUR IN THIS IMAGE") : "") }

                Rectangle {
                    id: pv
                    x: win.px(64); y: win.py(407); width: win.px(442); height: win.px(263)
                    color: root.base.ground; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                    clip: true
                    // the wallpaper
                    Image {
                        anchors.fill: parent; anchors.margins: 1
                        visible: !root.cur.horizon
                        source: root.cur.thumb ? "file://" + root.cur.thumb : ""
                        fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: true
                        opacity: root.light ? 0.85 : 1
                    }
                    MiniHorizon { anchors.fill: parent; anchors.margins: 1; visible: !!root.cur.horizon; ground: root.base.ground; haze: root.acc.haze; accent: root.acc.peri; line: root.acc.lilac }
                    // bar
                    Rectangle {
                        x: 1; y: 1; width: parent.width - 2; height: win.px(18); color: Qt.alpha(root.base.panel, 0.9)
                        Row {
                            x: win.px(8); anchors.verticalCenter: parent.verticalCenter; spacing: win.px(5)
                            Text { text: "[go]"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(7); color: root.base.text }
                            Rectangle { width: win.px(8); height: width; radius: width / 2; color: root.acc.peri; anchors.verticalCenter: parent.verticalCenter }
                            Rectangle { width: win.px(6); height: width; radius: width / 2; color: "transparent"; border.width: 1; border.color: root.base.text; anchors.verticalCenter: parent.verticalCenter }
                        }
                        Text { anchors.right: parent.right; anchors.rightMargin: win.px(8); anchors.verticalCenter: parent.verticalCenter; text: "A.NET B.VOL C.BAT N.3"; font.family: Theme.mono; font.pixelSize: win.px(6); color: root.base.text }
                    }
                    // terminal
                    Rectangle {
                        x: win.px(18); y: win.px(38); width: win.px(190); height: win.px(120)
                        color: Qt.alpha(root.base.panel, 0.88); border.width: 1; border.color: Qt.alpha(root.base.text, 0.5)
                        Column {
                            x: win.px(10); y: win.px(10); spacing: win.px(2)
                            Text { textFormat: Text.StyledText; text: "<font color='" + root.acc.peri + "'>~/repos/halo</font> main"; font.family: Theme.mono; font.pixelSize: win.px(7); color: root.base.text }
                            Text { text: "$ halo status"; font.family: Theme.mono; font.pixelSize: win.px(7); color: root.base.text }
                            Text { text: "  bar · island · hub"; font.family: Theme.mono; font.pixelSize: win.px(7); color: root.base.text }
                            Text { text: "nothing to commit"; font.family: Theme.mono; font.pixelSize: win.px(7); color: root.base.muted }
                            Row { spacing: win.px(3); Text { text: "$"; font.family: Theme.mono; font.pixelSize: win.px(7); color: root.base.text } Rectangle { width: win.px(5); height: win.px(8); color: root.acc.peri } }
                        }
                    }
                    // clock card
                    Rectangle {
                        x: parent.width - win.px(18) - width; y: win.px(38); width: win.px(196); height: win.px(92)
                        color: Qt.alpha(root.base.panel, 0.88); border.width: 1; border.color: Qt.alpha(root.base.text, 0.5)
                        Text { x: win.px(10); y: win.px(8); text: Qt.formatTime(new Date(), Sys.clock24 ? "H:mm" : "h:mm"); font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(20); font.letterSpacing: -win.px(20) * 0.04; color: root.base.text }
                        Text { x: win.px(10); y: win.px(34); text: Qt.formatDate(new Date(), "dddd"); font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(11); color: root.base.text }
                        Rectangle { x: win.px(10); y: win.px(58); width: parent.width - win.px(20); height: win.px(4); color: Qt.alpha(root.base.text, 0.18)
                            Rectangle { width: parent.width * 0.64; height: parent.height; color: root.acc.peri } }
                    }
                    // notification
                    Rectangle {
                        x: parent.width - win.px(18) - width; y: win.px(140); width: win.px(196); height: win.px(24)
                        color: Qt.alpha(root.base.panel, 0.88); border.width: 1; border.color: Qt.alpha(root.base.text, 0.5)
                        Row {
                            x: win.px(8); anchors.verticalCenter: parent.verticalCenter; spacing: win.px(6)
                            Rectangle { width: win.px(10); height: width; radius: width / 2; color: root.acc.peri; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: "notification · now"; font.family: Theme.mono; font.pixelSize: win.px(7); color: root.base.text; anchors.verticalCenter: parent.verticalCenter }
                        }
                    }
                }
                Row {
                    x: win.px(82); y: win.py(681)
                    spacing: win.px(44)
                    Repeater {
                        model: [["ground", root.base.ground], ["panel", root.base.panel], ["text", root.base.text], ["muted", root.base.muted], ["accent", root.acc.peri], ["glow", root.acc.lilac]]
                        Column {
                            id: sw
                            required property var modelData
                            spacing: win.px(8)
                            Rectangle {
                                anchors.horizontalCenter: parent.horizontalCenter
                                width: win.px(30); height: width; radius: width / 2
                                color: sw.modelData[1]; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.35)
                                Behavior on color { ColorAnimation { duration: 300 } }
                            }
                            Text { anchors.horizontalCenter: parent.horizontalCenter; text: sw.modelData[0]; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted }
                        }
                    }
                }
                Column {
                    x: win.px(64); y: win.py(win.at(828, 1386))
                    Text { text: "type filters · ← → ↑ ↓ move · ⏎ apply · esc"; font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.35; color: Theme.muted }
                    Text { text: "ctrl+f favourite · ctrl+t mode · ctrl+w colours · ctrl+r random"; font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.35; color: Theme.muted }
                }

                // ---------- right: wallpapers ----------
                Lbl { x: win.px(win.at(560, 64)); y: win.py(win.at(104, 744)); text: "[D] WALLPAPERS · " + (root.shown.length) + (root.favOnly ? " · FAVOURITES" : "") }
                Row {
                    anchors.right: parent.right; anchors.rightMargin: win.px(64); y: win.py(win.at(86, 726))
                    spacing: win.px(6)
                    TopBtn { text: "★ favourites"; on: root.favOnly; onClicked: { root.favOnly = !root.favOnly; root.sel = 0 } }
                    TopBtn { text: "↻ random · ctrl+r"; onClicked: root.random() }
                }
                Item {
                    x: win.px(win.at(560, 64)); y: win.py(win.at(124, 764)); width: parent.width - x - win.px(64); height: win.px(50)
                    TextInput {
                        id: field
                        anchors.fill: parent
                        verticalAlignment: TextInput.AlignVCenter
                        clip: true
                        font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(34); font.letterSpacing: -win.px(34) * 0.04
                        color: Theme.glow; selectionColor: Theme.peri
                        onTextChanged: { root.query = text; root.sel = 0 }
                        cursorDelegate: Rectangle { width: Math.max(2, win.px(2)); color: Theme.lilac; visible: field.activeFocus }
                        Keys.onPressed: (e) => {
                            const ctrl = e.modifiers & Qt.ControlModifier, n = root.shown.length
                            if (e.key === Qt.Key_Escape) { if (field.text) field.text = ""; else root.hide() }
                            else if (ctrl && e.key === Qt.Key_T) root.light = !root.light
                            else if (ctrl && e.key === Qt.Key_W) root.wall = !root.wall
                            else if (ctrl && e.key === Qt.Key_F) root.toggleFav(root.cur)
                            else if (ctrl && e.key === Qt.Key_R) root.random()
                            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) root.apply()
                            else if (e.key === Qt.Key_Right && n) root.sel = Math.min(n - 1, root.sel + 1)
                            else if (e.key === Qt.Key_Left && n) root.sel = Math.max(0, root.sel - 1)
                            else if (e.key === Qt.Key_Down && n) root.sel = Math.min(n - 1, root.sel + 4)
                            else if (e.key === Qt.Key_Up && n) root.sel = Math.max(0, root.sel - 4)
                            else return
                            e.accepted = true
                        }
                    }
                    Text { anchors.verticalCenter: parent.verticalCenter; visible: !field.text; text: "search wallpapers"; font: field.font; color: Theme.light ? Qt.alpha(Theme.peri, 0.8) : Qt.alpha(Theme.peri2, 0.55) }
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.35) }
                }

                GridView {
                    id: grid
                    x: win.px(win.at(552, 56)); y: win.py(win.at(188, 828))
                    width: parent.width - x - win.px(56); height: Math.max(1, Math.floor((win.py(win.at(800, 1340)) - y) / cellHeight)) * cellHeight
                    cellWidth: width / 4; cellHeight: win.px(162)
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: root.shown
                    currentIndex: root.sel
                    highlightFollowsCurrentItem: true
                    highlightMoveDuration: 280
                    highlight: Item {
                        z: 2
                        Glow { anchors.centerIn: parent; width: parent.width * 1.5; color: Theme.peri2; strength: 0.25; falloff: 1 }
                        Rectangle { anchors.fill: parent; anchors.margins: win.px(2); color: "transparent"; border.width: Math.max(1, win.px(1.5)); border.color: Theme.glow }
                    }
                    delegate: Item {
                        id: cell
                        required property var modelData
                        required property int index
                        width: grid.cellWidth; height: grid.cellHeight
                        z: 3
                        Rectangle {
                            id: th
                            x: win.px(8); y: win.px(8); width: parent.width - win.px(16); height: win.px(116)
                            color: Theme.night; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.3)
                            clip: true
                            Image {
                                anchors.fill: parent; anchors.margins: 1
                                visible: !cell.modelData.horizon
                                source: cell.modelData.thumb ? "file://" + cell.modelData.thumb : ""
                                sourceSize.width: 400
                                fillMode: Image.PreserveAspectCrop; asynchronous: true
                            }
                            MiniHorizon { anchors.fill: parent; anchors.margins: 1; visible: !!cell.modelData.horizon; ground: Theme.ink; haze: Theme.haze; accent: Theme.peri; line: Theme.lilac }
                        }
                        Text { x: th.x; y: th.y + th.height + win.px(10); text: String(cell.index + 1).padStart(2, "0"); font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted }
                        Text {
                            x: th.x + win.px(20); y: th.y + th.height + win.px(7); width: th.width - win.px(100); elide: Text.ElideRight
                            text: root.nameOf(cell.modelData)
                            font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(13); font.letterSpacing: -win.px(13) * 0.02; color: Theme.glow
                        }
                        Row {
                            anchors.right: star.left; anchors.rightMargin: win.px(10); y: th.y + th.height + win.px(10)
                            spacing: 1
                            Repeater {
                                model: cell.modelData.horizon ? [Theme.ink, Theme.haze, Theme.peri, Theme.lilac] : (cell.modelData.colors || []).slice(0, 4)
                                Rectangle { required property var modelData; width: win.px(7); height: width; color: modelData }
                            }
                        }
                        Text {
                            id: star
                            anchors.right: th.right; y: th.y + th.height + win.px(6)
                            visible: !cell.modelData.horizon
                            text: "★"; font.pixelSize: win.px(12); color: cell.modelData.fav ? Theme.glow : Qt.alpha(Theme.glow, 0.25)
                            MouseArea { anchors.fill: parent; anchors.margins: -win.px(4); cursorShape: Qt.PointingHandCursor; onClicked: root.toggleFav(cell.modelData) }
                        }
                        MouseArea {
                            anchors.fill: th; cursorShape: Qt.PointingHandCursor
                            onClicked: root.sel = cell.index
                            onDoubleClicked: { root.sel = cell.index; root.apply() }
                        }
                    }
                    Text {
                        anchors.centerIn: parent; visible: root.shown.length === 0
                        text: "no wallpaper matches"; font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(24); color: Theme.soft
                    }
                }

                // ---------- bottom right: applies to + apply ----------
                Lbl { x: win.px(win.at(560, 64)); y: win.py(win.at(826, 1334)); text: "APPLIES TO" }
                Row {
                    x: win.px(win.at(560, 64)); y: win.py(win.at(846, 1354))
                    spacing: win.px(14)
                    Repeater {
                        model: root.apps
                        Row {
                            id: app
                            required property string modelData
                            required property int index
                            // lit as the script goes: image (step ≥ 1) → apps (≥ 2, in a wave) → done
                            readonly property bool lit: root.step >= 3 || (root.step === 2 && wave.k > app.index)
                            spacing: win.px(6)
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: win.px(7); height: width; radius: width / 2
                                color: app.lit ? Theme.peri : Qt.alpha(Theme.glow, 0.25)
                                Behavior on color { ColorAnimation { duration: 250 } }
                            }
                            Text { text: app.modelData; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: app.lit ? Theme.glow : Theme.muted }
                        }
                    }
                }
                Timer { id: wave; property int k: 0; interval: 160; repeat: true; running: root.step === 2 && k < root.apps.length; onTriggered: k++; onRunningChanged: if (!running && root.step !== 2) k = 0 }
                Rectangle {
                    anchors.right: parent.right; anchors.rightMargin: win.px(64); y: win.py(win.at(808, 1318))
                    width: win.px(118); height: win.px(52)
                    color: am.containsMouse ? Theme.lilac : Theme.glow
                    Text {
                        anchors.centerIn: parent
                        text: root.step >= 0 && root.step < 4 ? "applying…" : root.step === 4 ? "applied ✓" : "apply ⏎"
                        font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(root.step >= 0 && root.step < 4 ? 15 : 19); font.letterSpacing: -win.px(19) * 0.04; color: Theme.ink
                    }
                    MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.apply() }
                }
            }
            Enter { target: content; when: root.open }
        }
    }

    component Lbl: Text {
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        font.family: Theme.mono; font.pixelSize: 10.5 * u; font.letterSpacing: 2 * u; color: Theme.muted
    }
    component Seg: Item {
        id: sg
        property string a
        property string b
        property bool second
        property bool dimB: false
        signal picked(bool v)
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        width: 440 * u; height: 39 * u
        Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5) }
        Rectangle {
            x: sg.second ? parent.width / 2 : 0; width: parent.width / 2; height: parent.height
            color: Theme.glow
            Behavior on x { NumberAnimation { duration: Theme.durGlide; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
        }
        Repeater {
            model: [sg.a, sg.b]
            Item {
                id: half
                required property string modelData
                required property int index
                readonly property bool on: (index === 1) === sg.second
                x: index * sg.width / 2; width: sg.width / 2; height: sg.height
                Text {
                    anchors.centerIn: parent; text: half.modelData
                    font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: 13 * sg.u; font.letterSpacing: -0.3 * sg.u
                    color: half.on ? Theme.ink : Theme.glow; opacity: half.index === 1 && sg.dimB && !half.on ? 0.5 : 1
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sg.picked(half.index === 1) }
            }
        }
    }
    component TopBtn: Rectangle {
        id: tb
        property string text
        property bool on: false
        signal clicked()
        readonly property real u: Sys.winU(QsWindow.window, (Quickshell.screens[0] ? Quickshell.screens[0].height : 900) / 900)   // its window's mockup px (2026-12-24: screens[0] is another screen, or the wrong shape)
        width: tbT.width + 22 * u; height: 30 * u
        color: on ? Theme.glow : tbm.containsMouse ? Theme.hover : "transparent"
        border.width: 1; border.color: Qt.alpha(Theme.glow, 0.45)
        Text { id: tbT; anchors.centerIn: parent; text: tb.text; font.family: Theme.mono; font.pixelSize: 10.5 * tb.u; color: tb.on ? Theme.ink : Theme.glow }
        MouseArea { id: tbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tb.clicked() }
    }
    // a still, small drawing of the horizon (the real one is a shader; this is enough for a thumbnail)
    component MiniHorizon: Item {
        id: mh
        property color ground
        property color haze
        property color accent
        property color line
        clip: true
        Rectangle { anchors.fill: parent; color: mh.ground }
        Rectangle {
            y: parent.height * 0.62; width: parent.width; height: parent.height - y
            gradient: Gradient { GradientStop { position: 0; color: mh.haze } GradientStop { position: 1; color: mh.ground } }
        }
        Glow { x: parent.width / 2 - width / 2; y: parent.height * 0.62 - height / 2; width: parent.width * 0.7; color: mh.accent; strength: 0.9; falloff: 1 }
        Rectangle { y: parent.height * 0.62; width: parent.width; height: 1; color: mh.line }
    }
}
