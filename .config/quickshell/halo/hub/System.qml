// System (2026-11-24): hub tab 03 (mockup 04c). Ported from the old sysmon-menu/View.qml. Data from
// halo/backends/sysmon-backend.py (Hub.qml runs it only while Today or System shows: /proc and /sys,
// the NVIDIA is read only when it is already awake — asking it would wake it).
//   CPU / memory / GPU / network cards with a 90 s history line, per-core bars, fans, disk, NVIDIA,
//   processes: End sends SIGTERM; if it is still there the button turns into Kill (SIGKILL). Other
//   users' processes are dimmed and can't be ended.
// Keys: ↑/↓ choose a process, Del end (then kill), Tab sort by CPU / memory.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import Quickshell
import "../common"

FocusScope {
    id: v
    property var hub
    property var amb
    function px(n) { return Theme.s(n) }
    readonly property var sm: hub ? hub.sm : null
    readonly property var hist: hub ? hub.hist : ({ cpu: [], mem: [], gpu: [], net: [] })

    property string sortBy: "cpu"
    property int selPid: -1
    property var termed: ({})
    readonly property var procs: {
        if (!sm) return []
        const p = sm.procs.slice()
        p.sort((a, b) => sortBy === "mem" ? b.mem - a.mem : (b.cpu - a.cpu) || (b.mem - a.mem))
        return p.slice(0, 11)
    }
    readonly property int selIdx: Math.max(0, procs.findIndex(p => p.pid === selPid))
    function endProc(p) {
        if (!p || !p.own) return
        const hard = !!termed[p.pid]
        Quickshell.execDetached(["kill", hard ? "-KILL" : "-TERM", String(p.pid)])
        termed = Object.assign({}, termed, { [p.pid]: true })
    }

    function opened() {}
    function key(e) {
        if (e.modifiers & (Qt.ControlModifier | Qt.AltModifier)) return false
        if (e.key === Qt.Key_Down || e.key === Qt.Key_J) selPid = (procs[Math.min(procs.length - 1, selIdx + 1)] || {}).pid ?? -1
        else if (e.key === Qt.Key_Up || e.key === Qt.Key_K) selPid = (procs[Math.max(0, selIdx - 1)] || {}).pid ?? -1
        else if (e.key === Qt.Key_Delete) endProc(procs[selIdx])
        else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) sortBy = sortBy === "cpu" ? "mem" : "cpu"
        else return false
        return true
    }

    // ================= left =================
    Column {
        id: left
        x: v.px(26); y: v.px(24)
        width: parent.width - x - v.px(26) - v.px(360) - v.px(26)
        spacing: v.px(16)

        Grid {
            columns: 2; spacing: v.px(10)
            Repeater {
                model: {
                    const s = v.sm, g = s && s.gpu
                    const netMax = Math.max(1, ...v.hist.net)
                    return [
                        { k: "CPU", val: s ? Math.round(s.cpu) + "%" : "…", h: v.hist.cpu, max: 100,
                          // temperature / clock only when the machine has those sensors (2026-12-03: a VM showed "null°C · 0.0 GHz")
                          sub: s ? [s.cores.length + " threads", s.temp != null ? s.temp + "°C" : "", s.freq > 0 ? s.freq.toFixed(1) + " GHz" : ""].filter(x => x).join(" · ") : "" },
                        { k: "MEMORY", val: s ? v.hub.bytes(s.memUsed) : "…", h: v.hist.mem, max: 100,
                          sub: s ? "of " + v.hub.bytes(s.memTotal) + " · swap " + (s.swapUsed > 0 ? v.hub.bytes(s.swapUsed) : "0") : "" },
                        { k: "GPU", val: g && g.awake && g.util !== undefined ? Math.round(g.util) + "%" : "—", h: v.hist.gpu, max: 100,
                          sub: !s || !g ? "" : g.util !== undefined ? (g.hybrid ? "dGPU " : "") + Math.round(g.temp) + "°C · " + (g.watts || 0).toFixed(1) + " W"
                             : g.awake ? (g.vendor === "" ? "none found" : g.vendor === "intel" ? "integrated · no load counter" : "no load counter") : (g.hybrid ? "iGPU · dGPU asleep" : "asleep") },
                        { k: "NETWORK", val: s ? v.hub.rate(s.netRx + s.netTx) : "…", h: v.hist.net, max: netMax,
                          sub: s ? "↓ " + v.hub.rate(s.netRx) + " · ↑ " + v.hub.rate(s.netTx) : "" }
                    ]
                }
                Rectangle {
                    id: card
                    required property var modelData
                    width: (left.width - v.px(10)) / 2; height: v.px(154)
                    color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.22)
                    Label { x: v.px(14); y: v.px(22); text: card.modelData.k }
                    Display {
                        anchors { right: parent.right; rightMargin: v.px(14); top: parent.top; topMargin: v.px(12) }
                        size: 26; trackingEm: -0.03; lineHeight: 1
                        text: card.modelData.val
                    }
                    // the history: area + line (repaints with the data, every 1.5 s)
                    Shape {
                        id: gr
                        x: v.px(14); y: v.px(50)
                        width: parent.width - v.px(28); height: v.px(76)
                        readonly property var pts: {
                            const h = card.modelData.h, n = v.hub ? v.hub.histLen : 60
                            const out = []
                            for (let i = 0; i < h.length; i++)
                                out.push(Qt.point(gr.width * (n - h.length + i) / (n - 1), gr.height * (1 - 0.9 * Math.min(1, h[i] / card.modelData.max))))
                            return out.length > 1 ? out : [Qt.point(0, gr.height), Qt.point(gr.width, gr.height)]
                        }
                        ShapePath {
                            strokeWidth: -1; strokeColor: "transparent"
                            fillColor: Qt.alpha(Theme.peri2, 0.16)
                            PathPolyline { path: gr.pts.concat([Qt.point(gr.width, gr.height), Qt.point(gr.pts[0].x, gr.height)]) }
                        }
                        ShapePath {
                            strokeWidth: Theme.stroke(1.5); strokeColor: Theme.lilac; fillColor: "transparent"
                            joinStyle: ShapePath.RoundJoin
                            PathPolyline { path: gr.pts }
                        }
                    }
                    Text {
                        x: v.px(14); anchors.bottom: parent.bottom; anchors.bottomMargin: v.px(10)
                        text: card.modelData.sub
                        font.family: Theme.mono; font.pixelSize: v.px(10); color: Theme.muted
                    }
                }
            }
        }

        Column {
            width: parent.width
            spacing: v.px(8)
            Label { text: "PER CORE · " + (v.sm ? v.sm.cores.length : "…") }
            Row {
                id: cores
                width: parent.width; height: v.px(56)
                spacing: v.px(4)
                readonly property int n: v.sm ? v.sm.cores.length : 16
                Repeater {
                    model: v.sm ? v.sm.cores : []
                    Item {
                        required property real modelData
                        width: (cores.width - (cores.n - 1) * cores.spacing) / cores.n; height: cores.height
                        Rectangle {
                            anchors.bottom: parent.bottom
                            width: parent.width; height: Math.max(v.px(2), parent.height * Math.min(1, parent.modelData / 100))
                            Behavior on height { NumberAnimation { duration: 800; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
                            gradient: Gradient {
                                GradientStop { position: 0; color: Theme.glow }
                                GradientStop { position: 1; color: Theme.peri }
                            }
                        }
                    }
                }
            }
        }

        Row {
            spacing: v.px(10)
            Repeater {
                model: {
                    const s = v.sm, d = v.hub ? v.hub.disk : null, g = s && s.gpu
                    const fans = s ? s.fans.filter(f => f > 0) : []
                    return [
                        { k: "FANS", val: !s ? "…" : fans.length ? Math.max(...fans).toLocaleString(Qt.locale("fr_FR"), "f", 0) + " rpm" : "off",
                          sub: s ? (fans.length + " of " + s.fans.length + " spinning") : "" },
                        { k: "DISK /", val: d ? d.pct + "% · " + v.hub.bytes(d.used) : "…", sub: d ? "of " + v.hub.bytes(d.size) + (s && s.nvmeTemp != null ? " · nvme " + s.nvmeTemp + "°C" : "") : "" },
                        // the GPU's own row (2026-12-03: was always "NVIDIA"; AMD / Intel / none elsewhere)
                        { k: g && g.vendor ? (g.vendor === "nvidia" ? "NVIDIA" : g.vendor === "amd" ? "AMD GPU" : g.vendor === "intel" ? "INTEL GPU" : "GPU") : "GPU",
                          val: !s ? "…" : !g || !g.vendor ? "none" : g.util !== undefined ? "awake · " + Math.round(g.temp) + "°C" : g.awake ? (g.vendor === "intel" ? "integrated" : "—") : "asleep",
                          sub: g && g.memTotal ? v.hub.bytes(g.memUsed * 1048576) + " of " + v.hub.bytes(g.memTotal * 1048576)
                             : g && !g.awake ? "read only if awake" : "" }
                    ]
                }
                Rectangle {
                    id: box
                    required property var modelData
                    width: (left.width - 2 * v.px(10)) / 3; height: v.px(70)
                    color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.22)
                    Column {
                        x: v.px(10); anchors.verticalCenter: parent.verticalCenter
                        Text { text: box.modelData.k; font.family: Theme.mono; font.pixelSize: v.px(11); color: Theme.glow }
                        Text { text: box.modelData.val; font.family: Theme.mono; font.pixelSize: v.px(15); color: Theme.light ? Theme.glow : Theme.white }
                        Text { text: box.modelData.sub; font.family: Theme.mono; font.pixelSize: v.px(11); color: Theme.muted }
                    }
                }
            }
        }
    }

    // ================= right: processes =================
    Item {
        id: procCol
        x: parent.width - v.px(26) - width; y: v.px(24)
        width: v.px(360); height: parent.height - y - v.px(20)
        Label { text: "PROCESSES · " + (v.sortBy === "cpu" ? "BY CPU" : "BY MEMORY") }
        Label { anchors.right: parent.right; text: "↑↓ · DEL end · TAB sort" }
        Column {
            y: v.px(22)
            width: parent.width
            Repeater {
                model: v.procs
                Rectangle {
                    id: pr
                    required property var modelData
                    required property int index
                    readonly property bool on: v.selIdx === index
                    readonly property bool gone: !!v.termed[modelData.pid]
                    width: procCol.width; height: v.px(44)
                    color: on ? Qt.alpha(Theme.peri, 0.16) : pma.containsMouse ? Theme.hover : "transparent"
                    opacity: modelData.own ? 1 : 0.5
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.08) }
                    MouseArea { id: pma; anchors.fill: parent; hoverEnabled: true; onClicked: v.selPid = pr.modelData.pid }
                    Column {
                        x: v.px(8); anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - x - v.px(190)
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: pr.modelData.name
                            font.family: Theme.display; font.weight: Font.DemiBold; font.pixelSize: v.px(14); color: Theme.glow
                        }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: "pid " + pr.modelData.pid + (pr.gone ? " · sent SIGTERM" : pr.modelData.own ? "" : " · other user")
                            font.family: Theme.mono; font.pixelSize: v.px(10.5); color: Theme.muted
                        }
                    }
                    Text {
                        anchors { right: memT.left; rightMargin: v.px(6); verticalCenter: parent.verticalCenter }
                        width: v.px(50); horizontalAlignment: Text.AlignRight
                        text: pr.modelData.cpu.toFixed(1) + "%"
                        font.family: Theme.mono; font.pixelSize: v.px(11); font.bold: v.sortBy === "cpu"; color: Theme.glow
                    }
                    Text {
                        id: memT
                        anchors { right: endB.left; rightMargin: v.px(6); verticalCenter: parent.verticalCenter }
                        width: v.px(54); horizontalAlignment: Text.AlignRight
                        text: v.hub.bytes(pr.modelData.mem)
                        font.family: Theme.mono; font.pixelSize: v.px(11); font.bold: v.sortBy === "mem"; color: Theme.soft2
                    }
                    Btn {
                        id: endB
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        width: v.px(62); height: v.px(28)
                        text: pr.gone ? "Kill" : "End"
                        enabled: pr.modelData.own
                        activeFocusOnTab: false
                        border.color: pr.on ? Theme.lilac : Theme.btnBorder
                        onClicked: { v.selPid = pr.modelData.pid; v.endProc(pr.modelData) }
                    }
                }
            }
        }
    }
}
