// BranchesPane (2026-12-03, split out of Repo.qml — the repo plugin's viewer): the left column: local branches, remotes, tags, stashes; ⏎ checkout, m merge, a stash's ⏎ apply / x drop.
// No logic here: what things do is in Repo.qml (`viewer`).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../../common"

Item {
    id: left
    required property var viewer        // the Repo app (state + actions, Repo.qml)
    required property var wnd           // its window (px / u)
    required property Item keysItem     // where the keys go back to
    x: left.wnd.px(25); y: left.wnd.px(165); width: left.wnd.px(230); height: left.wnd.px(600)
    clip: true
    Column {
        width: parent.width
        spacing: left.wnd.px(2)
        Repeater {
            model: left.viewer.leftItems
            Column {
                id: li
                required property var modelData
                required property int index
                readonly property var prev: index > 0 ? left.viewer.leftItems[index - 1] : null
                readonly property bool chosen: left.viewer.pane === "branches" && left.viewer.leftSel === index
                width: left.width
                Tags { pane: left; visible: li.modelData.kind === "stash" && (!li.prev || li.prev.kind !== "stash") }
                Text {
                    visible: !li.prev || li.prev.kind !== li.modelData.kind
                    topPadding: li.index ? left.wnd.px(14) : 0; bottomPadding: left.wnd.px(6)
                    text: ({ local: "LOCAL", remote: "REMOTE", stash: "STASHES" })[li.modelData.kind]
                    font.family: Theme.mono; font.pixelSize: left.wnd.px(10.5); font.letterSpacing: left.wnd.px(2); color: Theme.muted
                }
                Rectangle {
                    width: parent.width; height: li.modelData.kind === "stash" ? left.wnd.px(42) : left.wnd.px(28)
                    color: li.chosen ? Qt.alpha(Theme.peri, 0.22) : lma.containsMouse ? Theme.hover : "transparent"
                    MouseArea { id: lma; anchors.fill: parent; hoverEnabled: true; onClicked: { left.viewer.pane = "branches"; left.viewer.leftSel = li.index } onDoubleClicked: left.viewer.leftEnter() }
                    Rectangle {
                        visible: li.modelData.kind === "local"
                        x: left.wnd.px(8); anchors.verticalCenter: parent.verticalCenter
                        width: left.wnd.px(10); height: width; radius: width / 2
                        color: li.modelData.current ? Theme.lilac : "transparent"; border.width: 1; border.color: Theme.lilac
                    }
                    Text {
                        x: li.modelData.kind === "local" ? left.wnd.px(28) : left.wnd.px(6); anchors.verticalCenter: parent.verticalCenter
                        anchors.verticalCenterOffset: li.modelData.kind === "stash" ? -left.wnd.px(8) : 0
                        width: parent.width - x - left.wnd.px(60); elide: Text.ElideRight
                        text: li.modelData.kind === "stash" ? li.modelData.msg.replace(/^(WIP )?on [^:]+: [0-9a-f]+ /, "").replace(/^On [^:]+: /, "") : li.modelData.name
                        font.family: li.modelData.kind === "local" ? Theme.display : li.modelData.kind === "stash" ? Theme.serif : Theme.mono
                        font.weight: li.modelData.current ? Font.Bold : Font.Normal
                        font.pixelSize: left.wnd.px(li.modelData.kind === "remote" ? 11 : li.modelData.kind === "stash" ? 17 : 14)
                        color: Theme.glow
                    }
                    Text {
                        visible: li.modelData.kind === "stash"
                        x: left.wnd.px(6); anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: left.wnd.px(11)
                        text: li.modelData.when + " · " + li.modelData.files + " files · ⏎ apply / x drop"
                        font.family: Theme.mono; font.pixelSize: left.wnd.px(9.5); color: Theme.muted
                    }
                    Text {
                        anchors.right: parent.right; anchors.rightMargin: left.wnd.px(6); anchors.verticalCenter: parent.verticalCenter
                        visible: li.modelData.kind === "local"
                        text: li.modelData.current ? "HEAD" : (li.modelData.ahead || li.modelData.behind ? "+" + li.modelData.ahead + " -" + li.modelData.behind : "")
                        font.family: Theme.mono; font.pixelSize: left.wnd.px(9.5); color: Theme.muted
                    }
                }
            }
        }
        Tags { pane: left; visible: left.viewer.stashes.length === 0 && (left.viewer.br.tags || []).length > 0 }
    }
    // the tags (under the stashes, or alone when there are none)
    component Tags: Column {
        id: tagsCol
        required property Item pane       // this file's root (an inline component doesn't see its ids)
        width: tagsCol.pane.width
        visible: (tagsCol.pane.viewer.br.tags || []).length > 0
        Text { topPadding: tagsCol.pane.wnd.px(14); bottomPadding: tagsCol.pane.wnd.px(6); text: "TAGS"; font.family: Theme.mono; font.pixelSize: tagsCol.pane.wnd.px(10.5); font.letterSpacing: tagsCol.pane.wnd.px(2); color: Theme.muted }
        Flow {
            width: parent.width; spacing: tagsCol.pane.wnd.px(6)
            Repeater {
                model: (tagsCol.pane.viewer.br.tags || []).slice(0, 6)
                Rectangle {
                    id: tgc
                    required property var modelData
                    width: tg.width + tagsCol.pane.wnd.px(14); height: tagsCol.pane.wnd.px(20); color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                    Text { id: tg; anchors.centerIn: parent; text: tgc.modelData.name; font.family: Theme.mono; font.pixelSize: tagsCol.pane.wnd.px(10); color: Theme.glow }
                }
            }
        }
    }
}
