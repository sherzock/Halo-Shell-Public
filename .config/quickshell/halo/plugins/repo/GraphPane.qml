// GraphPane (2026-12-03, split out of Repo.qml — the repo plugin's viewer): the centre: the commit graph of all branches (orb nodes, the HEAD chain thick and white) and its search field (/).
// No logic here: what things do is in Repo.qml (`viewer`).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../../common"

Item {
    id: centre
    required property var viewer        // the Repo app (state + actions, Repo.qml)
    required property var wnd           // its window (px / u)
    required property Item keysItem     // where the keys go back to
    readonly property alias searchField: searchF
    x: centre.wnd.px(279); y: centre.wnd.px(168); width: centre.wnd.px(680); height: centre.wnd.px(596)
    Row {
        spacing: centre.wnd.px(18)
        Column {
            spacing: centre.wnd.px(6)
            Text { text: "GRAPH · ALL BRANCHES"; font.family: Theme.mono; font.pixelSize: centre.wnd.px(10.5); font.letterSpacing: centre.wnd.px(2); color: centre.viewer.pane === "graph" || centre.viewer.pane === "search" ? Theme.glow : Theme.muted }
            Rectangle { width: parent.width; height: Math.max(1, centre.wnd.px(1.5)); color: centre.viewer.pane === "graph" || centre.viewer.pane === "search" ? Theme.glow : "transparent" }
        }
        Item {
            width: centre.wnd.px(380); height: centre.wnd.px(14)
            TextInput {
                id: searchF
                anchors.fill: parent
                visible: centre.viewer.pane === "search" || text !== ""
                font.family: Theme.mono; font.pixelSize: centre.wnd.px(10.5); color: Theme.glow
                onTextChanged: { centre.viewer.query = text; centre.viewer.rowSel = 0 }
                Keys.onPressed: (e) => {
                    if (e.key === Qt.Key_Escape) { text = ""; centre.viewer.pane = "graph"; centre.keysItem.forceActiveFocus() }
                    else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Down) { centre.viewer.pane = "graph"; centre.keysItem.forceActiveFocus() }
                    else return
                    e.accepted = true
                }
            }
            Text {
                visible: !searchF.visible
                text: "/ search · ⏎ details · e rewrite from here"
                font.family: Theme.mono; font.pixelSize: centre.wnd.px(10.5); color: Theme.muted
            }
            Text { visible: searchF.visible && !searchF.text; text: "search subjects, shas, authors, refs"; font.family: Theme.mono; font.pixelSize: centre.wnd.px(10.5); color: Theme.muted }
        }
    }
    ListView {
        id: graph
        y: centre.wnd.px(26); width: parent.width; height: parent.height - y
        clip: true
        model: centre.viewer.shownRows
        currentIndex: centre.viewer.rowSel
        highlightMoveDuration: 200
        highlightFollowsCurrentItem: true
        boundsBehavior: Flickable.StopAtBounds
        readonly property real rowH: centre.wnd.px(41)
        readonly property real laneW: centre.wnd.px(22)
        readonly property real lanes: { let m = 1; for (const r of centre.viewer.shownRows) for (const sg of r.segs || []) m = Math.max(m, sg[0] + 1, sg[2] + 1); return Math.min(m, 6) }
        highlight: Rectangle { visible: centre.viewer.pane === "graph"; color: Qt.alpha(Theme.peri, 0.16); z: 0 }
        delegate: Item {
            id: gr
            required property var modelData
            required property int index
            width: graph.width; height: graph.rowH
            Rectangle { anchors.bottom: parent.bottom; x: centre.wnd.px(80); width: parent.width - x; height: 1; color: Theme.hairline }
            Canvas {
                id: cv
                width: centre.wnd.px(14) + graph.lanes * graph.laneW; height: parent.height
                renderStrategy: Canvas.Cooperative
                readonly property var segs: gr.modelData.segs || []
                onSegsChanged: requestPaint()
                onWidthChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d")
                    c.reset()
                    const lx = (k) => centre.wnd.px(14) + k * graph.laneW
                    for (const sg of segs) {
                        if (sg[0] >= 6 || sg[2] >= 6) continue
                        const x0 = lx(sg[0]), y0 = sg[1] * height, x1 = lx(sg[2]), y1 = sg[3] * height
                        c.beginPath()
                        c.lineWidth = sg[4] ? Math.max(2, centre.wnd.px(2.4)) : Math.max(1, centre.wnd.px(1.3))
                        c.strokeStyle = sg[4] ? Theme.glow : Theme.lilac
                        c.moveTo(x0, y0)
                        if (x0 === x1) c.lineTo(x1, y1)
                        else c.bezierCurveTo(x0, (y0 + y1) / 2, x1, (y0 + y1) / 2, x1, y1)
                        c.stroke()
                    }
                }
            }
            // node
            Rectangle {
                readonly property real r: gr.modelData.head ? centre.wnd.px(15) : centre.wnd.px(10)
                x: centre.wnd.px(14) + Math.min(gr.modelData.col, 5) * graph.laneW - r / 2; y: parent.height / 2 - r / 2
                width: r; height: r; radius: r / 2
                color: gr.modelData.head || gr.modelData.chain ? Theme.glow : Theme.ink
                border.width: gr.modelData.head || gr.modelData.chain ? 0 : Math.max(1, centre.wnd.px(1.3)); border.color: Theme.lilac
            }
            Glow { visible: !!gr.modelData.head; x: centre.wnd.px(14) + gr.modelData.col * graph.laneW - width / 2; y: parent.height / 2 - width / 2; width: centre.wnd.px(48); color: Theme.peri2; strength: 0.5; falloff: 1 }
            Text {
                x: centre.wnd.px(80); anchors.verticalCenter: parent.verticalCenter
                width: refsRow.x - x - centre.wnd.px(10); elide: Text.ElideRight
                text: gr.modelData.subject
                font.family: Theme.display; font.weight: gr.modelData.head ? Font.Bold : Font.Medium; font.pixelSize: centre.wnd.px(13.5); font.letterSpacing: -centre.wnd.px(13.5) * 0.02; color: Theme.glow
            }
            Row {
                id: refsRow
                anchors.right: shaT.left; anchors.rightMargin: centre.wnd.px(10); anchors.verticalCenter: parent.verticalCenter
                spacing: centre.wnd.px(4)
                Repeater {
                    model: {
                        const refs = gr.modelData.refs || []
                        const head = refs.find(r => r.kind === "head"), cur = refs.find(r => r.current)
                        const out = []
                        if (head) out.push({ name: cur ? "HEAD → " + cur.name : "HEAD", kind: "head" })
                        for (const r of refs) if (r.kind !== "head" && !(head && r.current)) out.push(r)
                        return out.slice(0, 2)
                    }
                    Rectangle {
                        id: chip
                        required property var modelData
                        width: Math.min(centre.wnd.px(130), ct.implicitWidth + centre.wnd.px(12)); height: centre.wnd.px(18)
                        color: chip.modelData.kind === "head" ? Theme.glow : "transparent"
                        border.width: 1
                        border.color: chip.modelData.kind === "remote" ? Theme.lilac : chip.modelData.kind === "tag" ? Theme.muted : Theme.glow
                        Text { id: ct; anchors.centerIn: parent; width: Math.min(implicitWidth, parent.width - centre.wnd.px(8)); elide: Text.ElideRight; text: chip.modelData.name; font.family: Theme.mono; font.pixelSize: centre.wnd.px(9.5); color: chip.modelData.kind === "head" ? Theme.ink : chip.modelData.kind === "remote" ? Theme.lilac : chip.modelData.kind === "tag" ? Theme.muted : Theme.glow }
                    }
                }
            }
            Text { id: shaT; anchors.right: whenT.left; anchors.rightMargin: centre.wnd.px(16); anchors.verticalCenter: parent.verticalCenter; text: gr.modelData.short; font.family: Theme.mono; font.pixelSize: centre.wnd.px(10); color: Theme.soft2 }
            Text { id: whenT; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: centre.wnd.px(48); horizontalAlignment: Text.AlignRight; text: gr.modelData.when; font.family: Theme.mono; font.pixelSize: centre.wnd.px(10); color: Theme.soft2 }
            MouseArea { anchors.fill: parent; onClicked: { centre.viewer.pane = "graph"; centre.viewer.rowSel = gr.index; centre.keysItem.forceActiveFocus() } onDoubleClicked: centre.viewer.openDiff() }
        }
    }
}
