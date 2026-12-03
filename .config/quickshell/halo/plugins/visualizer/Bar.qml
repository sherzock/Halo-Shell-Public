// Bar module of the "visualizer" plugin (2026-12-03: was the bar's built-in "cava" module, bar/Bar.qml).
// cava (2026-11-25, redrawn — the user asked for "a gradient and nicer bars"): 12 round-capped bars that grow from
// the midline both ways, each a vertical gradient of the accent — bright core (orbMid, the orb's colour) → lilac
// → peri at the tips — over a faint glow that breathes with the level (plugin setting "glow"). Heights follow
// cava's 30 fps frames directly (cava-bar.conf). Only while something plays; stops 4 s after (the bars fall flat
// first). Silent: a row of dim dots, or nothing (setting "idle"). Click → this plugin's music panel.
// No Behavior on the heights or the glow (2026-11-26): cava sends a frame every 33 ms, so a 90 ms animation never
// ended and Qt redrew the bar at the monitor's 240 Hz while music played (~11 % CPU).
// On a side bar the row turns a quarter, as the bar's own pieces do (halo.vertical / halo.turn).
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "../../common"

Item {
    id: m
    property var halo
    readonly property var cfg: halo ? halo.cfg : ({})
    readonly property bool vert: !!halo && halo.vertical
    // `away`: the bar gives the slot no room (the contract for bar plugins, see tools/plugins.py)
    readonly property bool away: cfg.idle === "hide" && !wanted
    implicitWidth: vert ? box.height : box.width
    implicitHeight: vert ? box.width : box.height

    // ---------- cava ----------
    readonly property bool anyPlaying: Mpris.players.values.some(p => p.isPlaying)
    property bool wanted: anyPlaying
    onAnyPlayingChanged: if (anyPlaying) { stopT.stop(); wanted = true } else stopT.restart()
    readonly property int bars: 12
    readonly property var flat: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    Timer { id: stopT; interval: 4000; onTriggered: { m.wanted = false; m.levels = m.flat } }
    property var levels: flat
    readonly property real level: levels.reduce((a, v) => a + v, 0) / (bars * 16)   // 0–1, for the glow
    property string raw: ""
    Process {
        command: ["cava", "-p", String(Qt.resolvedUrl("cava-bar.conf")).replace(/^file:\/\//, "")]
        running: !Sys.lite && !Shared.barHidden && m.wanted
        stdout: SplitParser {
            onRead: (l) => {
                if (l === m.raw) return
                m.raw = l
                m.levels = l.trim().split(/[ ;]/).filter(v => v !== "").slice(0, m.bars).map(v => Math.max(0, Math.min(16, parseInt(v) || 0)))
            }
        }
    }

    Item {
        id: box
        anchors.centerIn: parent
        width: row.width; height: Theme.s(20)
        rotation: m.vert ? (m.halo.edge === "left" ? -90 : 90) : 0
        readonly property color core: Theme.light ? Theme.peri : Theme.orbMid
        readonly property color mid: Theme.light ? Theme.peri2 : Theme.lilac
        readonly property color tip: Qt.alpha(Theme.light ? Theme.lilac : Theme.peri, 0.55)
        Glow {
            visible: m.cfg.glow !== false
            anchors.centerIn: parent
            width: parent.width * 1.8; height: Theme.s(40)
            color: Theme.peri
            strength: m.wanted ? 0.03 + 0.14 * m.level : 0
            falloff: 1
        }
        Row {
            id: row
            spacing: Theme.s(2)
            height: parent.height
            Repeater {
                model: m.bars
                Item {
                    id: cb
                    required property int index
                    width: Theme.s(2.5); height: row.height
                    // a little taller in the middle of the row, so even flat music has a shape
                    readonly property real shape: 0.78 + 0.22 * Math.sin(Math.PI * (index + 0.5) / m.bars)
                    property real h: Math.max(width, row.height * shape * (m.levels[index] || 0) / 16)
                    Rectangle {
                        anchors.centerIn: parent
                        width: parent.width; height: cb.h
                        radius: width / 2
                        opacity: m.wanted ? 1 : 0.45
                        Behavior on opacity { NumberAnimation { duration: 400 } }
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: box.tip }
                            GradientStop { position: 0.28; color: box.mid }
                            GradientStop { position: 0.5; color: box.core }
                            GradientStop { position: 0.72; color: box.mid }
                            GradientStop { position: 1.0; color: box.tip }
                        }
                    }
                }
            }
        }
    }
    MouseArea {
        anchors.fill: parent; anchors.margins: -Theme.s(6)
        cursorShape: Qt.PointingHandCursor
        onClicked: Sys.script("qs-menu.sh", "plugin:visualizer", "left")   // a11y:ok the island opens it too
    }
}
