// ChangesPane (2026-12-03, split out of Repo.qml — the repo plugin's viewer): the right column: CHANGES (staged / changed / new, the commit box with the secrets scan) or BRANCH (the merge
// simulation of the branch picked on the left).
// No logic here: what things do is in Repo.qml (`viewer`).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../../common"

Item {
    id: right
    required property var viewer        // the Repo app (state + actions, Repo.qml)
    required property var wnd           // its window (px / u)
    required property Item keysItem     // where the keys go back to
    readonly property alias msgField: msgF
    x: right.wnd.px(983); y: right.wnd.px(168); width: right.wnd.px(400); height: right.wnd.px(596)
    Row {
        spacing: right.wnd.px(22)
        Repeater {
            model: [["CHANGES", !right.viewer.showSim], ["BRANCH" + (right.viewer.leftCur && right.viewer.leftCur.kind !== "stash" && !right.viewer.leftCur.current ? " · " + right.viewer.leftCur.name : ""), right.viewer.showSim]]
            Column {
                id: tb
                required property var modelData
                spacing: right.wnd.px(6)
                Text { text: tb.modelData[0]; font.family: Theme.mono; font.pixelSize: right.wnd.px(10.5); font.letterSpacing: right.wnd.px(2); color: tb.modelData[1] ? Theme.glow : Theme.muted }
                Rectangle { width: parent.width; height: Math.max(1, right.wnd.px(1.5)); color: tb.modelData[1] ? Theme.glow : "transparent" }
            }
        }
    }

    // CHANGES
    Item {
        visible: !right.viewer.showSim
        y: right.wnd.px(30); width: parent.width; height: parent.height - y
        Flickable {
            id: filesF
            width: parent.width; height: Math.min(filesCol.height, right.wnd.px(240))
            contentHeight: filesCol.height; clip: true; boundsBehavior: Flickable.StopAtBounds
            Column {
                id: filesCol
                width: parent.width
                Text {
                    visible: right.viewer.files.length === 0
                    topPadding: right.wnd.px(10)
                    text: "nothing changed"; font.family: Theme.serif; font.italic: true; font.pixelSize: right.wnd.px(20); color: Theme.soft
                }
                Repeater {
                    model: right.viewer.files
                    Column {
                        id: fr
                        required property var modelData
                        required property int index
                        readonly property var prev: index > 0 ? right.viewer.files[index - 1] : null
                        readonly property bool chosen: (right.viewer.pane === "changes") && right.viewer.fileSel === index
                        onChosenChanged: if (chosen) filesF.contentY = Math.max(0, Math.min(y, filesF.contentHeight - filesF.height))
                        width: filesCol.width
                        Text {
                            visible: !fr.prev || fr.prev.list !== fr.modelData.list
                            topPadding: fr.index ? right.wnd.px(12) : right.wnd.px(4); bottomPadding: right.wnd.px(4)
                            text: fr.modelData.list.toUpperCase() + " · " + right.viewer.files.filter(f => f.list === fr.modelData.list).length
                            font.family: Theme.mono; font.pixelSize: right.wnd.px(10.5); font.letterSpacing: right.wnd.px(2); color: fr.modelData.list === "conflict" ? Theme.alarmSoft : Theme.muted
                        }
                        Rectangle {
                            width: parent.width; height: right.wnd.px(30)
                            color: fr.chosen ? Qt.alpha(Theme.peri, 0.2) : "transparent"
                            MouseArea { anchors.fill: parent; onClicked: { right.viewer.pane = "changes"; right.viewer.fileSel = fr.index; right.keysItem.forceActiveFocus() } onDoubleClicked: right.viewer.openDiff() }
                            Text { x: right.wnd.px(2); anchors.verticalCenter: parent.verticalCenter; text: fr.modelData.code; font.family: Theme.mono; font.pixelSize: right.wnd.px(10.5); color: Theme.soft }
                            Text { x: right.wnd.px(26); anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - right.wnd.px(150); elide: Text.ElideLeft; text: fr.modelData.path; font.family: Theme.mono; font.pixelSize: right.wnd.px(11.5); color: Theme.glow }
                            Text { anchors.right: sb.left; anchors.rightMargin: right.wnd.px(8); anchors.verticalCenter: parent.verticalCenter; text: fr.modelData.list === "new" ? "new" : right.viewer.nm(fr.modelData.path); font.family: Theme.mono; font.pixelSize: right.wnd.px(9.5); color: Theme.soft2 }
                            Rectangle {
                                id: sb
                                anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                width: right.wnd.px(70); height: right.wnd.px(24); color: sbm.containsMouse ? Theme.hover : "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                                Text { anchors.centerIn: parent; text: fr.modelData.list === "staged" ? "unstage" : "stage"; font.family: Theme.mono; font.pixelSize: right.wnd.px(10.5); color: Theme.glow }
                                MouseArea { id: sbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { right.viewer.fileSel = fr.index; right.viewer.toggleStage() } }
                            }
                        }
                    }
                }
            }
        }
        Text {
            y: filesF.height + right.wnd.px(12)
            text: right.viewer.fileCur && right.viewer.fileCur.list === "conflict" ? "⏎ resolves the conflicts · s marks it resolved" : "s stages / unstages · a stages all · ⏎ diff (lines) · b blame"
            font.family: Theme.mono; font.pixelSize: right.wnd.px(9.5); color: Theme.muted
        }
        // commit box
        Rectangle {
            y: filesF.height + right.wnd.px(36); width: parent.width; height: right.wnd.px(126)
            color: "transparent"; border.width: 1; border.color: right.viewer.pane === "commit" ? Theme.glow : Qt.alpha(Theme.glow, 0.45)
            Text { x: right.wnd.px(13); y: right.wnd.px(18); text: "COMMIT MESSAGE"; font.family: Theme.mono; font.pixelSize: right.wnd.px(10.5); font.letterSpacing: right.wnd.px(2); color: Theme.muted }
            TextInput {
                id: msgF
                x: right.wnd.px(13); y: right.wnd.px(38); width: parent.width - right.wnd.px(26); height: right.wnd.px(30)
                verticalAlignment: TextInput.AlignVCenter; clip: true
                font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: right.wnd.px(18); font.letterSpacing: -right.wnd.px(18) * 0.02
                color: Theme.glow; selectionColor: Theme.peri
                onActiveFocusChanged: if (activeFocus) right.viewer.pane = "commit"
                Keys.onPressed: (e) => {
                    if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) right.viewer.commit()
                    else if (e.key === Qt.Key_Escape || e.key === Qt.Key_Tab) { right.viewer.pane = "changes"; right.keysItem.forceActiveFocus() }
                    else return
                    e.accepted = true
                }
            }
            Text { x: msgF.x; anchors.verticalCenter: msgF.verticalCenter; visible: !msgF.text; text: right.viewer.st && right.viewer.st.staged.length ? "what this commit does" : "stage something first"; font: msgF.font; color: Qt.alpha(Theme.peri2, 0.55) }
            Rectangle { x: right.wnd.px(13); y: right.wnd.px(70); width: parent.width - right.wnd.px(26); height: 1; color: Qt.alpha(Theme.glow, 0.3) }
            Text {
                x: right.wnd.px(13); y: right.wnd.px(92)
                text: !right.viewer.st || !right.viewer.st.staged.length ? "nothing staged" : !right.viewer.scanRes ? "secrets scan …" : right.viewer.scanRes.count ? "secrets scan ⚠ " + right.viewer.scanRes.count + " possible hit(s)" : "secrets scan ✓ nothing sensitive leaves"
                font.family: Theme.mono; font.pixelSize: right.wnd.px(10); color: right.viewer.scanRes && right.viewer.scanRes.count ? Theme.alarmSoft : Theme.soft2
            }
            Rectangle {
                anchors.right: parent.right; anchors.rightMargin: right.wnd.px(13); y: right.wnd.px(80)
                width: right.wnd.px(124); height: right.wnd.px(34)
                color: cbm.containsMouse ? Theme.lilac : Theme.glow
                opacity: right.viewer.st && right.viewer.st.staged.length ? 1 : 0.4
                Text { anchors.centerIn: parent; text: "commit · ctrl ⏎"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: right.wnd.px(13); color: Theme.ink }
                MouseArea { id: cbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: right.viewer.commit() }
            }
        }
    }

    // BRANCH: merge simulation
    Column {
        visible: right.viewer.showSim
        y: right.wnd.px(36); width: parent.width
        spacing: right.wnd.px(10)
        Text { text: "MERGE SIMULATION · NOTHING IS TOUCHED"; font.family: Theme.mono; font.pixelSize: right.wnd.px(10.5); font.letterSpacing: right.wnd.px(2); color: Theme.muted }
        Text {
            width: parent.width; elide: Text.ElideMiddle
            text: (right.viewer.leftCur ? right.viewer.leftCur.name : "") + " → " + (right.viewer.st ? right.viewer.st.head : "")
            font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: right.wnd.px(32); font.letterSpacing: -right.wnd.px(32) * 0.04; color: Theme.glow
        }
        Text { visible: !right.viewer.sim; text: "simulating…"; font.family: Theme.serif; font.italic: true; font.pixelSize: right.wnd.px(18); color: Theme.soft }
        Row {
            visible: !!right.viewer.sim && !!right.viewer.sim.incoming
            spacing: right.wnd.px(8)
            Repeater {
                model: right.viewer.sim ? [["FAST-FORWARD", right.viewer.sim.kind === "ff" ? "yes" : "no", false],
                                  ["COMING IN", (right.viewer.sim.incomingCount || (right.viewer.sim.incoming || []).length) + " commits", false],
                                  ["CONFLICTS", (right.viewer.sim.conflicts || []).length ? right.viewer.sim.conflicts.length + " likely" : "none", (right.viewer.sim.conflicts || []).length > 0]] : []
                Rectangle {
                    id: box
                    required property var modelData
                    width: (right.width - 2 * right.wnd.px(8)) / 3; height: right.wnd.px(64)
                    color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.45)
                    Text { x: right.wnd.px(10); y: right.wnd.px(12); text: box.modelData[0]; font.family: Theme.mono; font.pixelSize: right.wnd.px(9.5); color: Theme.muted }
                    Text { x: right.wnd.px(10); y: right.wnd.px(28); text: box.modelData[1]; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: right.wnd.px(21); font.letterSpacing: -right.wnd.px(21) * 0.04; color: box.modelData[2] ? Theme.alarmSoft : Theme.glow }
                }
            }
        }
        Text {
            visible: !!right.viewer.sim
            width: parent.width; wrapMode: Text.WordWrap
            text: right.viewer.sim ? right.viewer.sim.summary : ""
            font.family: Theme.serif; font.pixelSize: right.wnd.px(18); lineHeight: 1.1; color: Theme.glow
        }
        Text { visible: !!right.viewer.sim && (right.viewer.sim.incoming || []).length > 0; text: "COMMITS THAT COME IN"; font.family: Theme.mono; font.pixelSize: right.wnd.px(10.5); font.letterSpacing: right.wnd.px(2); color: Theme.muted }
        Repeater {
            model: right.viewer.sim ? (right.viewer.sim.incoming || []).slice(0, 6) : []
            Row {
                id: ic
                required property var modelData
                spacing: right.wnd.px(10)
                Rectangle { anchors.verticalCenter: parent.verticalCenter; width: right.wnd.px(9); height: width; radius: width / 2; color: "transparent"; border.width: 1; border.color: Theme.lilac }
                Text { text: ic.modelData.subject; width: right.width - right.wnd.px(30); elide: Text.ElideRight; font.family: Theme.display; font.pixelSize: right.wnd.px(13); color: Theme.glow }
            }
        }
        Row {
            visible: !!right.viewer.sim && right.viewer.sim.kind !== "merged" && right.viewer.sim.kind !== "unrelated"
            spacing: right.wnd.px(6)
            topPadding: right.wnd.px(4)
            SBtn { u: right.wnd.u; label: "m merge into " + (right.viewer.st ? right.viewer.st.head : "") + "…"; onClicked: right.viewer.mergeSel() }
            SBtn { u: right.wnd.u; visible: right.viewer.leftCur && right.viewer.leftCur.kind === "local"; label: "⏎ checkout"; onClicked: right.viewer.leftEnter() }
        }
    }
}
