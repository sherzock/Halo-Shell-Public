// Control (2026-11-24): hub tab 02 (mockup 04b). Ported from the old control-menu/View.qml (+ battery-menu):
//   10 tiles A.–J. — Wi-Fi, Bluetooth, VPN, DND, Focus, Night light, Awake, Game, and (2026-11-25) Privacy and
//   Settings, which open those full screens. Click / ⏎ / space toggles
//   (wifi-toggle.sh, bt-toggle.sh, vpn-backend.sh, the DND of the HALO notification server, *-mode.sh,
//   nightlight.sh); › / ⇧⏎ / right click opens its menu (Wi-Fi and BT tabs, the notification centre…).
//   Volume (PipeWire, live), brightness (brightness.sh, follows ~/.local/state/brightness), the player
//   (MPRIS, music players before browsers), battery (UPower, live; health from battery-backend.sh) and
//   the power profile (powerprofilesctl; power-mode.sh still switches it on AC / battery).
//   The last 24 h (2026-12-03, laptops): the charge as a line, plugged-in stretches as a faint band, the average
//   watts on battery, and the apps that used the most CPU while on battery (tools/power-log.py, sampled every
//   2 min by halo-power-log.timer; read when the tab opens and every 2 min while it shows).
// Look: "on" tiles are inverted (glow fill, night ink), the profile's fill glides (.35 s overshoot).
// The mockup's spinning disc is NOT used (the spinning cover was dropped): a still orb, or the art.
// Keys: ←→↑↓ move between the tiles, ⏎/space toggle, ⇧⏎ open its menu, M mute, P play/pause,
// [ / ] volume −/+5, Tab walks to the sliders and the rest.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.Mpris
import "../common"

FocusScope {
    id: v
    property var hub
    property var amb
    function px(n) { return Theme.s(n) }
    readonly property var ctl: hub ? hub.ctl : ({})
    readonly property string ws: Sys.scripts + "/"

    // ---------- tiles ----------
    readonly property int nightK: (Sys.cfg("display") || {}).nightlight_temp || 4000
    readonly property var tiles: [
        { code: "A.NET", label: "Wi-Fi", on: !!(ctl.wifi && ctl.wifi.on),
          state: ctl.wifi ? (ctl.wifi.on ? (ctl.wifi.net || "no network") : "off") : "…",
          toggle: () => { hub.flip(["wifi", "on"]); hub.sh(ws + "wifi-toggle.sh") }, menu: () => hub.go("wifi") },
        { code: "B.BT", label: "Bluetooth", on: !!(ctl.bt && ctl.bt.on),
          state: ctl.bt ? (ctl.bt.on ? (ctl.bt.dev ? "1 connected" : "on") : "off") : "…",
          toggle: () => { hub.flip(["bt", "on"]); hub.sh(ws + "bt-toggle.sh") }, menu: () => hub.go("bt") },
        { code: "C.VPN", label: "VPN", on: !!(ctl.vpn && ctl.vpn.on),
          state: ctl.vpn && ctl.vpn.on ? (Sys.demo ? "on" : (ctl.vpn.city || ctl.vpn.server || "on").toLowerCase()) : "off",
          toggle: () => { const on = ctl.vpn && ctl.vpn.on; hub.flip(["vpn", "on"]); hub.sh(ws + "vpn-backend.sh " + (on ? "disconnect" : "connect")) },
          menu: () => hub.go("wifi") },
        { code: "D.DND", label: "Do not disturb", on: !!ctl.dnd, state: ctl.dnd ? (ctl.dnd_auto ? "auto" : "on") : "off",
          toggle: () => { hub.flip(["dnd"]); Shared.notifRequest("toggleDnd") },
          menu: () => { hub.hide(); Shared.notifRequest("toggleCenter") } },
        { code: "E.FOCUS", label: "Focus", on: !!ctl.focus, state: ctl.focus ? "no popups" : "off",
          toggle: () => { hub.flip(["focus"]); hub.sh(ws + "focus-mode.sh toggle") }, menu: () => hub.go("today") },
        { code: "F.NIGHT", label: "Night light", on: !!ctl.night, state: ctl.night ? nightK + " K" : "off",
          toggle: () => { hub.flip(["night"]); hub.sh(ws + "nightlight.sh toggle") },
          menu: () => { hub.hide(); hub.run(ws + "settings-menu.sh") } },
        { code: "G.AWAKE", label: "Awake", on: !!ctl.awake, state: ctl.awake ? "on" : "off",
          toggle: () => { hub.flip(["awake"]); hub.sh(ws + "awake-mode.sh toggle") }, menu: null },
        { code: "H.GAME", label: "Game", on: !!ctl.game, state: ctl.game ? "on" : "off",
          toggle: () => { hub.flip(["game"]); hub.sh(ws + "game-mode.sh toggle") }, menu: null },
        // the two full screens (2026-11-25, the user's call): open, not toggles
        { code: "I.PRIV", label: "Privacy", on: false, state: "ctrl+p ↗", toggle: () => hub.openPrivacy(), menu: null },
        { code: "J.SET", label: "Settings", on: false, state: "ctrl+, ↗", toggle: () => hub.openSettings(), menu: null }
    ]
    readonly property int cols: 5
    function tileIndex() { for (let i = 0; i < tileRep.count; i++) if (tileRep.itemAt(i).activeFocus) return i; return -1 }

    // ---------- audio ----------
    readonly property var sink: Pipewire.defaultAudioSink
    PwObjectTracker { objects: [v.sink] }
    readonly property int vol: sink && sink.audio ? Math.round(sink.audio.volume * 100) : 0
    function setVol(n) { if (sink && sink.audio) { sink.audio.volume = Math.max(0, Math.min(150, n)) / 100; if (n > 0) sink.audio.muted = false } }
    function mute() { if (sink && sink.audio) sink.audio.muted = !sink.audio.muted }

    // ---------- brightness ----------
    FileView { id: brightFile; path: Sys.home + "/.local/state/brightness"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    readonly property int bright: parseInt(brightFile.text()) || (ctl.bright || 100)
    property int brightWant: -1
    Timer { id: brightSet; interval: 120; onTriggered: Quickshell.execDetached([v.ws + "brightness.sh", "set", String(v.brightWant)]) }

    // ---------- player ----------
    readonly property var browserRe: /firefox|zen|chrom|brave|vivaldi|opera|plasma-browser|edge/i
    readonly property var player: {
        let best = null, br = -1
        for (const p of Mpris.players.values) {
            const r = (browserRe.test(p.identity + " " + p.dbusName + " " + p.desktopEntry) ? 0 : 2) + (p.isPlaying ? 1 : 0)
            if (r > br) { best = p; br = r }
        }
        return best
    }

    // ---------- battery ----------
    readonly property var batt: UPower.displayDevice
    readonly property bool hasBatt: !!batt && batt.ready && batt.isLaptopBattery
    readonly property int pct: hasBatt ? Math.round(batt.percentage * 100) : 0
    readonly property bool charging: hasBatt && batt.state === UPowerDeviceState.Charging
    readonly property bool full: hasBatt && (batt.state === UPowerDeviceState.FullyCharged || (!UPower.onBattery && pct >= 99))
    property var health: null
    Proc { part: "hub";
        id: battProc
        command: ["bash", Sys.scripts + "/battery-backend.sh", "state"]
        stdout: StdioCollector { onStreamFinished: { try { v.health = JSON.parse(text).battery } catch (e) { battProc.bad(e, text) } } }
    }
    function mins(s) { s = Math.round(s / 60); return s >= 60 ? Math.floor(s / 60) + " h " + (s % 60) + " min" : s + " min" }
    readonly property string battMeta: {
        if (!hasBatt) return "this computer has no battery"   // desktops (2026-11-26)
        const a = []
        if (charging && batt.timeToFull > 0) a.push("full in " + mins(batt.timeToFull))
        else if (UPower.onBattery && batt.timeToEmpty > 0) a.push(mins(batt.timeToEmpty) + " left")
        if (health && health.health) a.push("health " + health.health + "%")
        if (health && health.cycles) a.push(health.cycles + " cycles")
        if (Math.abs(batt.changeRate) > 0.05) a.push(Math.abs(batt.changeRate).toFixed(1) + " W")
        return a.join(" · ")
    }
    readonly property var profiles: ["power-saver", "balanced", "performance"]
    function setProfile(p) { hub.ctl = Object.assign({}, ctl, { profile: p }); hub.sh("powerprofilesctl set " + p) }

    // ---------- the last 24 h (tools/power-log.py json) ----------
    property var plog: null
    Proc { part: "hub"; id: plogP; command: ["python3", Sys.home + "/.config/quickshell/halo/tools/power-log.py", "json"]
        stdout: StdioCollector { onStreamFinished: { try { v.plog = JSON.parse(text) } catch (e) { plogP.bad(e, text) } } } }
    Timer { interval: 120000; repeat: true; running: v.hasBatt && v.visible && !!v.hub && v.hub.open; onTriggered: plogP.running = true }
    readonly property string plogApps: {
        const p = plog
        if (!p || !p.apps || !p.apps.length) return ""
        return (p.appsOnBattery ? "on battery: " : "busiest: ") + p.apps.map(a => a.name + " " + a.share + "%").join(" · ")
    }

    function opened() { battProc.running = true; if (hasBatt) plogP.running = true }
    function key(e) {
        const i = tileIndex()
        const nav = { [Qt.Key_Left]: -1, [Qt.Key_Right]: 1, [Qt.Key_Up]: -v.cols, [Qt.Key_Down]: v.cols }
        if (e.key in nav && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier))) {
            if (i < 0) { if (volR.activeFocus || brightR.activeFocus) return false; tileRep.itemAt(0).forceActiveFocus(); return true }
            const n = i + nav[e.key]
            if (n >= 0 && n < v.tiles.length) tileRep.itemAt(n).forceActiveFocus()
            return true
        }
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return false
        if (e.key === Qt.Key_M) mute()
        else if (e.key === Qt.Key_P) { if (player) player.togglePlaying() }
        else if (e.key === Qt.Key_BracketLeft) setVol(vol - 5)
        else if (e.key === Qt.Key_BracketRight) setVol(vol + 5)
        else return false
        return true
    }

    // ================= tiles =================
    Grid {
        id: grid
        x: v.px(26); y: v.px(24)
        width: parent.width - 2 * x
        columns: v.cols; spacing: v.px(8)
        Repeater {
            id: tileRep
            model: v.tiles
            Pressable {
                id: tile
                required property var modelData
                required property int index
                readonly property bool on: modelData.on
                readonly property color ink: on ? Theme.night : Theme.glow
                width: (grid.width - (v.cols - 1) * grid.spacing) / v.cols; height: v.px(92)
                color: on ? Theme.glow : lit ? Theme.hover : "transparent"
                border.width: 1; border.color: on ? Theme.glow : lit ? Theme.lilac : Qt.alpha(Theme.glow, 0.3)
                onClicked: modelData.toggle()
                onAltClicked: if (modelData.menu) modelData.menu()
                Item {
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: more.left }
                    anchors.margins: v.px(12)
                    Text { text: tile.modelData.code; font.family: Theme.mono; font.pixelSize: v.px(10.5); color: tile.ink }
                    Text {
                        anchors.right: parent.right
                        width: Math.min(implicitWidth, parent.width * 0.6); elide: Text.ElideRight
                        text: tile.modelData.state
                        font.family: Theme.mono; font.pixelSize: v.px(10.5); color: tile.ink
                    }
                    Text {
                        anchors.bottom: parent.bottom
                        width: parent.width; elide: Text.ElideRight
                        text: tile.modelData.label
                        font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: v.px(20)
                        font.letterSpacing: Theme.tracking(-0.03, v.px(20))
                        color: tile.ink
                    }
                }
                // ›: its menu (a separate column when off, as in the mockup)
                Rectangle {
                    id: more
                    visible: !!tile.modelData.menu
                    anchors { right: parent.right; top: parent.top; bottom: parent.bottom; margins: 1 }
                    width: visible ? v.px(34) : 0
                    color: mma.containsMouse ? (tile.on ? Qt.alpha(Theme.night, 0.08) : Theme.hover) : "transparent"
                    Rectangle { visible: !tile.on; width: 1; height: parent.height; color: Qt.alpha(Theme.glow, 0.3) }
                    Text { anchors.centerIn: parent; text: "›"; font.pixelSize: v.px(16); color: tile.ink }
                    MouseArea { id: mma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: tile.modelData.menu() }
                }
            }
        }
    }

    // ================= left: sliders + player =================
    Column {
        id: leftCol
        x: v.px(26); y: grid.y + grid.height + v.px(26)
        width: v.px(478)
        spacing: v.px(4)
        component Head: Item {
            id: hd
            property string label
            property string value
            width: leftCol.width; height: v.px(16)
            Label { text: hd.label; caps: false; anchors.verticalCenter: parent.verticalCenter }
            Text { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; text: hd.value; font.family: Theme.mono; font.pixelSize: v.px(12); color: Theme.glow }
        }
        Head { label: "VOLUME · " + (v.sink ? (v.sink.nickname || v.sink.description || "output").toLowerCase() : "no output") + (v.sink && v.sink.audio && v.sink.audio.muted ? " · muted" : ""); value: v.vol }
        Range { id: volR; width: parent.width; to: 100; value: Math.min(100, v.vol); onMoved: (n) => v.setVol(n) }
        Item { width: 1; height: v.px(6) }
        Head { label: "BRIGHTNESS · " + (v.ctl.night ? "night light " + v.nightK + " K" : "night light off"); value: v.bright }
        Range {
            id: brightR
            width: parent.width; from: 10; to: 100; step: 5
            value: v.bright
            onMoved: (n) => { v.brightWant = n; brightSet.restart() }
        }
        Item { width: 1; height: v.px(10) }
        Rectangle {
            width: parent.width; height: v.px(74)
            color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.22)
            // cover: the art in a circle, or a still orb (no spinning disc)
            Item {
                id: cover
                x: v.px(12); anchors.verticalCenter: parent.verticalCenter
                width: v.px(48); height: width
                Orb { anchors.fill: parent; size: parent.width; glowReach: 0.25; glowStrength: 0.5; visible: art.status !== Image.Ready }
                ClippingRectangle {
                    anchors.fill: parent; radius: width / 2
                    color: "transparent"
                    visible: art.status === Image.Ready
                    Image {
                        id: art
                        anchors.fill: parent
                        source: v.player ? v.player.trackArtUrl : ""
                        fillMode: Image.PreserveAspectCrop
                        sourceSize.width: width * 2
                        asynchronous: true
                    }
                }
            }
            Column {
                x: v.px(74); anchors.verticalCenter: parent.verticalCenter
                width: parent.width - x - ctrls.width - v.px(24)
                Serif {
                    width: parent.width; elide: Text.ElideRight
                    size: 22
                    text: v.player && v.player.trackTitle ? v.player.trackTitle : "nothing playing."
                    font.italic: !v.player || !v.player.trackTitle
                }
                Text {
                    width: parent.width; elide: Text.ElideRight
                    text: v.player ? ((v.player.trackArtist || "—") + " · " + (v.player.identity || "").toLowerCase()) : "music players first, then the browser"
                    font.family: Theme.mono; font.pixelSize: v.px(10.5); color: Theme.muted
                }
            }
            Row {
                id: ctrls
                anchors { right: parent.right; rightMargin: v.px(12); verticalCenter: parent.verticalCenter }
                spacing: v.px(14)
                enabled: !!v.player
                Btn { text: "⏮"; width: v.px(32); onClicked: v.player.previous() }
                Btn { text: v.player && v.player.isPlaying ? "❚❚" : "▶"; width: v.px(34); onClicked: v.player.togglePlaying() }
                Btn { text: "⏭"; width: v.px(32); onClicked: v.player.next() }
            }
        }
    }

    // ================= right: battery + power profile =================
    Column {
        x: v.px(534); y: leftCol.y - v.px(10)
        width: parent.width - x - v.px(26)
        spacing: 0
        Row {
            spacing: v.px(14)
            Display { id: big; size: 72; trackingEm: -0.05; text: v.hasBatt ? v.pct + "%" : "AC" }
            Serif {
                anchors.baseline: big.baseline
                italic: true; size: 24
                text: !v.hasBatt ? "mains power" : v.full ? "full" : v.charging ? "charging" : UPower.onBattery ? "on battery" : "plugged in"
            }
        }
        Text {
            topPadding: v.px(8)
            text: v.battMeta
            font.family: Theme.mono; font.pixelSize: v.px(11); color: Theme.muted
        }
        // ---------- the last 24 h ----------
        Item {
            visible: v.hasBatt
            width: parent.width; height: visible ? v.px(126) : 0
            Label { y: v.px(18); text: "LAST 24 H" }
            Text {
                anchors { right: parent.right; baseline: parent.top; baselineOffset: v.px(18) + v.px(10) }
                text: !v.plog ? "" : v.plog.hours > 0 ? (v.plog.avgW !== null ? v.plog.avgW + " W avg · " : "") + v.plog.hours + " h on battery" : "plugged in all day"
                font.family: Theme.mono; font.pixelSize: v.px(10); color: Theme.muted
            }
            Item {
                id: day
                y: v.px(40); width: parent.width; height: v.px(54)
                readonly property real t0: v.plog ? v.plog.now - 86400 : 0
                function xt(t) { return width * Math.max(0, Math.min(1, (t - t0) / 86400)) }
                // plugged-in stretches: a faint band
                Repeater {
                    model: {
                        const p = v.plog ? v.plog.pts : [], out = []
                        for (let i = 0; i < p.length; i++) {
                            if (!p[i].ac) continue
                            const end = i + 1 < p.length && p[i + 1].t - p[i].t < 900 ? p[i + 1].t : p[i].t + 120
                            if (out.length && Math.abs(out[out.length - 1].b - p[i].t) < 5) out[out.length - 1].b = end
                            else out.push({ a: p[i].t, b: end })
                        }
                        return out
                    }
                    Rectangle {
                        required property var modelData
                        x: day.xt(modelData.a); width: Math.max(1, day.xt(modelData.b) - x); height: day.height
                        color: Qt.alpha(Theme.peri, 0.10)
                    }
                }
                Rectangle { y: day.height - 1; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.22) }
                Rectangle { y: day.height / 2; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.07) }
                Shape {
                    id: line
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    readonly property var pts: {
                        const p = v.plog ? v.plog.pts : [], out = []
                        for (const r of p) out.push(Qt.point(day.xt(r.t), day.height * (1 - r.pct / 100)))
                        return out.length > 1 ? out : [Qt.point(0, day.height), Qt.point(0, day.height)]
                    }
                    ShapePath {
                        strokeWidth: -1; strokeColor: "transparent"; fillColor: Qt.alpha(Theme.peri2, 0.14)
                        PathPolyline { path: line.pts.concat([Qt.point(line.pts[line.pts.length - 1].x, day.height), Qt.point(line.pts[0].x, day.height)]) }
                    }
                    ShapePath {
                        strokeWidth: Theme.stroke(1.5); strokeColor: Theme.lilac; fillColor: "transparent"; joinStyle: ShapePath.RoundJoin
                        PathPolyline { path: line.pts }
                    }
                }
                Text {
                    visible: !v.plog || v.plog.pts.length < 2
                    anchors.centerIn: parent
                    text: "collecting — the first points in a few minutes"
                    font.family: Theme.mono; font.pixelSize: v.px(10); color: Theme.muted
                }
            }
            Text { y: day.y + day.height + v.px(4); text: "24 h ago"; font.family: Theme.mono; font.pixelSize: v.px(9.5); color: Theme.muted }
            Text { y: day.y + day.height + v.px(4); anchors.right: parent.right; text: "now"; font.family: Theme.mono; font.pixelSize: v.px(9.5); color: Theme.muted }
            Text {
                y: day.y + day.height + v.px(4); anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width - v.px(120); horizontalAlignment: Text.AlignHCenter; elide: Text.ElideRight
                text: v.plogApps
                font.family: Theme.mono; font.pixelSize: v.px(9.5); color: Theme.soft
            }
        }
        Label { topPadding: v.px(20); bottomPadding: v.px(8); text: "POWER PROFILE" }
        Rectangle {
            id: seg
            width: parent.width; height: v.px(44)
            color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.35)
            readonly property int cur: v.profiles.indexOf(v.ctl.profile)
            Rectangle {
                visible: seg.cur >= 0
                x: 1 + (seg.width - 2) / 3 * Math.max(0, seg.cur); y: 1
                width: (seg.width - 2) / 3; height: seg.height - 2
                color: Theme.glow
                Behavior on x { NumberAnimation { duration: 350; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeGlide } }
            }
            Row {
                x: 1; y: 1
                Repeater {
                    model: v.profiles
                    Pressable {
                        id: pf
                        required property string modelData
                        required property int index
                        width: (seg.width - 2) / 3; height: seg.height - 2
                        color: lit && seg.cur !== index ? Theme.hover : "transparent"
                        onClicked: v.setProfile(modelData)
                        Text {
                            anchors.centerIn: parent
                            text: pf.modelData
                            font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: v.px(13)
                            color: seg.cur === pf.index ? Theme.night : Theme.glow
                            Behavior on color { ColorAnimation { duration: 300 } }
                        }
                    }
                }
            }
        }
        Text {
            topPadding: v.px(12)
            width: parent.width; elide: Text.ElideRight
            // the automatic switch only exists with a battery (power-mode.sh); the refresh rates come from the host
            // profile (hypr/hosts), so they aren't named here (2026-11-26: desktops, other laptops)
            // one line since the 24 h graph took the room (2026-12-03)
            text: v.hasBatt ? "auto: battery → saver · plugged in → balanced · game → performance"
                            : "game mode switches to performance while it lasts"
            font.family: Theme.mono; font.pixelSize: v.px(10.5); lineHeight: 1.6; color: Theme.muted
        }
    }

    Text {
        x: v.px(26); anchors.bottom: parent.bottom; anchors.bottomMargin: v.px(22)
        text: "← → ↑ ↓ move · ⏎ / space toggle · ⇧⏎ open its menu · M mute · [ ] volume · P play"
        font.family: Theme.mono; font.pixelSize: v.px(10.5); color: Theme.muted
    }
}
