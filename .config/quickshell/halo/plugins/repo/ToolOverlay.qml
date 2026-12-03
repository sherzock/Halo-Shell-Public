// ToolOverlay (2026-12-03, split out of Repo.qml — the repo plugin's viewer): the overlay over graph + right pane: diff (line cursor, stage / discard hunks), blame, recovery (reflog),
// conflicts (ours | theirs), rewrite (keep · reword · squash · drop) and the lists (actions, compare, file
// history, new files).
// No logic here: what things do is in Repo.qml (`viewer`).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../../common"

Rectangle {
    id: ov
    required property var viewer        // the Repo app (state + actions, Repo.qml)
    required property var wnd           // its window (px / u)
    required property Item keysItem     // where the keys go back to
    visible: ov.viewer.tool !== ""
    x: ov.wnd.px(279); y: ov.wnd.px(160); width: parent.width - x - ov.wnd.px(25); height: ov.wnd.px(606)
    color: Theme.night; border.width: 1; border.color: Theme.panelBorder
    readonly property string hint: ({
        diff: ov.viewer.diff && ov.viewer.diff.kind === "work" ? "↑ ↓ line · n next hunk · space pick lines · s stage · x discard · b blame · esc"
            : ov.viewer.diff && ov.viewer.diff.kind === "staged" ? "↑ ↓ line · n next hunk · space pick lines · s unstage · b blame · esc"
            : ov.viewer.diff && ov.viewer.diff.kind === "untracked" ? "↑ ↓ scroll · s stage the file · esc" : "↑ ↓ scroll · esc",
        blame: "↑ ↓ line · ⏎ that commit · esc",
        reflog: "↑ ↓ · ⏎ go back here · d details · esc",
        conflict: "↑ ↓ conflict · o ours · t theirs · b both · ← → · w write · ⇧o ⇧t whole file · esc",
        rewrite: ov.viewer.rwEditing ? "⏎ keep the message · esc cancel" : "↑ ↓ · ← → keep / reword / squash / drop · ⇧↑ ⇧↓ move · ⏎ message · ctrl ⏎ apply · esc",
        menu: ov.viewer.inputQ ? "⏎ ok · esc cancel" : "a letter or ⏎ runs it · esc",
        compare: "↑ ↓ · ⏎ the diff of that file · esc", filelog: "↑ ↓ · ⏎ that commit · esc", newfiles: "↑ ↓ · ⏎ track it · esc"
    })[ov.viewer.tool] || ""
    readonly property string title: ({
        diff: ov.viewer.diff ? ov.viewer.diff.title : "",
        blame: "blame · " + ov.viewer.blamePath,
        reflog: "recovery · where HEAD has been",
        conflict: ov.viewer.conf ? "conflicts · " + ov.viewer.conf.path + " · " + ov.viewer.conflictIds.length : "",
        rewrite: "rewrite history · " + ov.viewer.plan.length + " commit(s), oldest first"
    })[ov.viewer.tool] || ov.viewer.listTitle
    Text { x: ov.wnd.px(16); y: ov.wnd.px(14); width: parent.width - hintT.width - ov.wnd.px(48); elide: Text.ElideMiddle; text: ov.title; font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: ov.wnd.px(15); color: Theme.glow }
    Text { id: hintT; anchors.right: parent.right; anchors.rightMargin: ov.wnd.px(16); y: ov.wnd.px(16); text: ov.hint; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); color: Theme.muted }

    // diff (and a commit's details)
    ListView {
        id: diffList
        visible: ov.viewer.tool === "diff"
        x: ov.wnd.px(16); y: ov.wnd.px(44); width: parent.width - ov.wnd.px(32); height: parent.height - y - ov.wnd.px(12)
        clip: true; boundsBehavior: Flickable.StopAtBounds
        model: ov.viewer.diff ? ov.viewer.diff.lines : []
        currentIndex: ov.viewer.cur
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
        delegate: Rectangle {
            id: dl
            required property var modelData
            required property int index
            readonly property bool here: ov.viewer.cur === dl.index && !!ov.viewer.diff && !!ov.viewer.diff.kind
            width: diffList.width; height: dt.height
            color: dl.modelData.t === "+" ? Qt.alpha(Theme.peri, 0.18) : dl.modelData.t === "-" ? Qt.alpha(Theme.alarm, 0.12) : "transparent"
            Rectangle { anchors.fill: parent; visible: dl.here; color: "transparent"; border.width: 1; border.color: Theme.glow }
            Rectangle { visible: !!ov.viewer.dsel[dl.index]; width: ov.wnd.px(3); height: parent.height; color: Theme.glow }
            Text {
                id: dt
                x: ov.wnd.px(8); width: parent.width - x; wrapMode: Text.WrapAnywhere
                text: (dl.modelData.t === "@" ? "" : dl.modelData.t + " ") + dl.modelData.s
                font.family: Theme.mono; font.pixelSize: ov.wnd.px(11); lineHeight: 1.25
                color: dl.modelData.t === "@" ? Theme.lilac : dl.modelData.t === "-" ? Theme.alarmSoft : Theme.glow
            }
            MouseArea { anchors.fill: parent; onClicked: ov.viewer.cur = dl.index }
        }
    }
    // blame
    ListView {
        id: blameList
        visible: ov.viewer.tool === "blame"
        x: ov.wnd.px(16); y: ov.wnd.px(44); width: parent.width - ov.wnd.px(32); height: parent.height - y - ov.wnd.px(12)
        clip: true; boundsBehavior: Flickable.StopAtBounds
        model: ov.viewer.tool === "blame" ? ov.viewer.blameD : []
        currentIndex: ov.viewer.cur
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
        delegate: Rectangle {
            id: bl
            required property var modelData
            required property int index
            readonly property bool first: bl.index === 0 || ov.viewer.blameD[bl.index - 1].full !== bl.modelData.full
            width: blameList.width; height: ov.wnd.px(17)
            color: ov.viewer.cur === bl.index ? Qt.alpha(Theme.peri, 0.22) : "transparent"
            Text { width: ov.wnd.px(64); anchors.verticalCenter: parent.verticalCenter; visible: bl.first; text: bl.modelData.sha.startsWith("0000000") ? "local" : bl.modelData.sha; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); color: Theme.lilac }
            Text { x: ov.wnd.px(66); width: ov.wnd.px(190); anchors.verticalCenter: parent.verticalCenter; visible: bl.first; elide: Text.ElideRight; text: (bl.modelData.sha.startsWith("0000000") ? "your change" : bl.modelData.author.replace(/ <.*$/, "")) + " · " + bl.modelData.when; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); color: Theme.soft2 }
            Text { x: ov.wnd.px(262); width: ov.wnd.px(36); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter; text: bl.index + 1; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); color: Theme.muted }
            Text { x: ov.wnd.px(310); width: parent.width - x; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText; text: bl.modelData.s; font.family: Theme.mono; font.pixelSize: ov.wnd.px(11); color: Theme.glow }
            Rectangle { visible: bl.first && bl.index > 0; width: parent.width; height: 1; color: Theme.hairline }
            MouseArea { anchors.fill: parent; onClicked: ov.viewer.cur = bl.index; onDoubleClicked: ov.viewer.openCommit(bl.modelData.full) }
        }
    }
    // recovery (reflog)
    ListView {
        id: reflogList
        visible: ov.viewer.tool === "reflog"
        x: ov.wnd.px(16); y: ov.wnd.px(44); width: parent.width - ov.wnd.px(32); height: parent.height - y - ov.wnd.px(12)
        clip: true; boundsBehavior: Flickable.StopAtBounds
        model: ov.viewer.tool === "reflog" ? ov.viewer.reflogD : []
        currentIndex: ov.viewer.cur
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
        delegate: Rectangle {
            id: rl
            required property var modelData
            required property int index
            width: reflogList.width; height: ov.wnd.px(34)
            color: ov.viewer.cur === rl.index ? Qt.alpha(Theme.peri, 0.22) : "transparent"
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hairline }
            Rectangle { x: ov.wnd.px(8); anchors.verticalCenter: parent.verticalCenter; width: ov.wnd.px(10); height: width; radius: width / 2; color: rl.modelData.current ? Theme.glow : "transparent"; border.width: 1; border.color: Theme.lilac }
            Text { x: ov.wnd.px(30); width: ov.wnd.px(58); anchors.verticalCenter: parent.verticalCenter; text: rl.modelData.when; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); color: Theme.soft2 }
            Text { x: ov.wnd.px(92); width: ov.wnd.px(110); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: rl.modelData.op; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10.5); color: Theme.lilac }
            Text { x: ov.wnd.px(206); width: parent.width - x - ov.wnd.px(90); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: rl.modelData.detail || rl.modelData.subject; font.family: Theme.display; font.pixelSize: ov.wnd.px(13.5); color: Theme.glow }
            Text { anchors.right: parent.right; anchors.rightMargin: ov.wnd.px(8); anchors.verticalCenter: parent.verticalCenter; text: rl.modelData.current ? "now" : rl.modelData.short; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); color: rl.modelData.current ? Theme.glow : Theme.soft2 }
            MouseArea { anchors.fill: parent; onClicked: ov.viewer.cur = rl.index; onDoubleClicked: ov.viewer.restore(rl.modelData) }
        }
    }
    // conflicts
    Flickable {
        id: confF
        visible: ov.viewer.tool === "conflict"
        x: ov.wnd.px(16); y: ov.wnd.px(44); width: parent.width - ov.wnd.px(32); height: parent.height - y - ov.wnd.px(12)
        clip: true; boundsBehavior: Flickable.StopAtBounds
        contentHeight: confCol.height
        Column {
            id: confCol
            width: confF.width
            spacing: ov.wnd.px(8)
            Repeater {
                model: ov.viewer.tool === "conflict" && ov.viewer.conf ? ov.viewer.conf.segments : []
                Item {
                    id: sg
                    required property var modelData
                    readonly property bool isC: sg.modelData.kind === "conflict"
                    readonly property int ci: isC ? ov.viewer.conflictIds.indexOf(sg.modelData.id) : -1
                    readonly property bool here: isC && ov.viewer.cur === ci
                    readonly property string pick: isC ? (ov.viewer.choices[sg.modelData.id] || "") : ""
                    onHereChanged: if (here) confF.contentY = Math.max(0, Math.min(y - ov.wnd.px(40), confF.contentHeight - confF.height))
                    width: confCol.width
                    height: isC ? cBox.height : ctx.height
                    Text {   // context: the few lines around, dim
                        id: ctx
                        visible: !sg.isC
                        width: parent.width; textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                        readonly property var ls: sg.isC ? [] : sg.modelData.lines
                        text: ls.length <= 6 ? ls.join("\n") : ls.slice(0, 2).join("\n") + "\n   … " + (ls.length - 4) + " lines …\n" + ls.slice(-2).join("\n")
                        font.family: Theme.mono; font.pixelSize: ov.wnd.px(10.5); lineHeight: 1.2; color: Theme.muted
                    }
                    Column {
                        id: cBox
                        visible: sg.isC
                        width: parent.width
                        spacing: ov.wnd.px(4)
                        Text { text: "CONFLICT " + (sg.ci + 1) + (sg.pick ? " · " + sg.pick.toUpperCase() : " · open"); font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); font.letterSpacing: ov.wnd.px(1.5); color: sg.here ? Theme.glow : Theme.muted }
                        Row {
                            width: parent.width
                            spacing: ov.wnd.px(8)
                            Repeater {
                                model: sg.isC ? [["ours", ov.viewer.st && ov.viewer.st.state.ours ? ov.viewer.st.state.ours : sg.modelData.oursLabel, sg.modelData.ours], ["theirs", ov.viewer.st && ov.viewer.st.state.theirs ? ov.viewer.st.state.theirs : sg.modelData.theirsLabel, sg.modelData.theirs]] : []
                                Rectangle {
                                    id: side
                                    required property var modelData
                                    readonly property bool taken: sg.pick === side.modelData[0] || sg.pick === "both"
                                    width: (cBox.width - ov.wnd.px(8)) / 2; height: sideCol.height + ov.wnd.px(16)
                                    color: side.taken ? Qt.alpha(Theme.peri, 0.2) : "transparent"
                                    border.width: 1; border.color: side.taken ? Theme.glow : sg.here ? Qt.alpha(Theme.glow, 0.55) : Qt.alpha(Theme.glow, 0.25)
                                    Column {
                                        id: sideCol
                                        x: ov.wnd.px(10); y: ov.wnd.px(8); width: parent.width - ov.wnd.px(20)
                                        spacing: ov.wnd.px(4)
                                        Text { width: parent.width; elide: Text.ElideRight; text: side.modelData[0].toUpperCase() + " · " + side.modelData[1]; font.family: Theme.mono; font.pixelSize: ov.wnd.px(9.5); color: Theme.soft }
                                        Text {
                                            width: parent.width; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere; maximumLineCount: 14; elide: Text.ElideRight
                                            text: side.modelData[2].length ? side.modelData[2].join("\n") : "(nothing)"
                                            font.family: Theme.mono; font.pixelSize: ov.wnd.px(11); lineHeight: 1.2; color: Theme.glow
                                        }
                                    }
                                    MouseArea { anchors.fill: parent; onClicked: { ov.viewer.cur = sg.ci; ov.viewer.choose(side.modelData[0]) } }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    // lists: actions, compare, file history, new files
    ListView {
        id: listV
        visible: ov.viewer.tool === "menu" || ov.viewer.tool === "compare" || ov.viewer.tool === "filelog" || ov.viewer.tool === "newfiles"
        x: ov.wnd.px(16); y: ov.wnd.px(44); width: parent.width - ov.wnd.px(32); height: parent.height - y - ov.wnd.px(12) - (ov.viewer.inputQ ? ov.wnd.px(60) : 0)
        clip: true; boundsBehavior: Flickable.StopAtBounds
        model: visible ? ov.viewer.listD : []
        currentIndex: ov.viewer.cur
        onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
        delegate: Rectangle {
            id: lr
            required property var modelData
            required property int index
            width: listV.width; height: ov.wnd.px(36)
            color: ov.viewer.cur === lr.index ? Qt.alpha(Theme.peri, 0.22) : lrm.containsMouse ? Theme.hover : "transparent"
            Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hairline }
            Rectangle {
                visible: !!lr.modelData.k
                x: ov.wnd.px(8); anchors.verticalCenter: parent.verticalCenter; width: ov.wnd.px(24); height: ov.wnd.px(22)
                color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                Text { anchors.centerIn: parent; text: lr.modelData.k; font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: ov.wnd.px(10.5); color: Theme.glow }
            }
            Text {
                id: lmain
                x: lr.modelData.k ? ov.wnd.px(44) : ov.wnd.px(8); anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, parent.width - x - ov.wnd.px(260)); elide: Text.ElideMiddle
                text: lr.modelData.main
                font.family: ov.viewer.tool === "compare" || ov.viewer.tool === "newfiles" ? Theme.mono : Theme.display; font.pixelSize: ov.wnd.px(ov.viewer.tool === "compare" || ov.viewer.tool === "newfiles" ? 11.5 : 14); color: Theme.glow
            }
            Text { x: lmain.x + lmain.width + ov.wnd.px(14); width: parent.width - x - ov.wnd.px(150); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: lr.modelData.sub; font.family: Theme.serif; font.italic: true; font.pixelSize: ov.wnd.px(14); color: Theme.soft }
            Text { anchors.right: parent.right; anchors.rightMargin: ov.wnd.px(8); anchors.verticalCenter: parent.verticalCenter; text: lr.modelData.right; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); color: Theme.soft2 }
            MouseArea { id: lrm; anchors.fill: parent; hoverEnabled: true; onClicked: ov.viewer.cur = lr.index; onDoubleClicked: ov.viewer.runItem(lr.index) }
        }
    }
    Text { visible: listV.visible && !ov.viewer.listD.length; x: ov.wnd.px(16); y: ov.wnd.px(50); text: "nothing here"; font.family: Theme.serif; font.italic: true; font.pixelSize: ov.wnd.px(20); color: Theme.soft }
    Rectangle {
        visible: !!ov.viewer.inputQ
        x: ov.wnd.px(16); width: parent.width - ov.wnd.px(32); height: ov.wnd.px(48); anchors.bottom: parent.bottom; anchors.bottomMargin: ov.wnd.px(12)
        color: "transparent"; border.width: 1; border.color: Theme.glow
        Text { x: ov.wnd.px(12); y: ov.wnd.px(6); text: ov.viewer.inputQ ? ov.viewer.inputQ.label.toUpperCase() : ""; font.family: Theme.mono; font.pixelSize: ov.wnd.px(9.5); font.letterSpacing: ov.wnd.px(1.5); color: Theme.muted }
        TextInput {
            id: promptField
            x: ov.wnd.px(12); y: ov.wnd.px(20); width: parent.width - ov.wnd.px(24); height: ov.wnd.px(22)
            clip: true; font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: ov.wnd.px(15); color: Theme.glow; selectionColor: Theme.peri
            Connections { target: ov.viewer; function onInputQChanged() { if (ov.viewer.inputQ) { promptField.text = ov.viewer.inputQ.value; promptField.selectAll(); promptField.forceActiveFocus() } } }
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                    const q = ov.viewer.inputQ, v = text.trim()
                    if (!q || (!v && !q.label.includes("optional"))) { e.accepted = true; return }
                    ov.viewer.inputQ = null; ov.viewer.tool = ""; ov.keysItem.forceActiveFocus(); q.run(v)
                } else if (e.key === Qt.Key_Escape) { ov.viewer.inputQ = null; ov.viewer.tool = ""; ov.keysItem.forceActiveFocus() }
                else return
                e.accepted = true
            }
        }
    }
    // rewrite
    Item {
        visible: ov.viewer.tool === "rewrite"
        x: ov.wnd.px(16); y: ov.wnd.px(44); width: parent.width - ov.wnd.px(32); height: parent.height - y - ov.wnd.px(12)
        Text {
            visible: !!ov.viewer.rw && !!ov.viewer.rw.error
            width: parent.width; wrapMode: Text.WordWrap
            text: ov.viewer.rw && ov.viewer.rw.error ? ov.viewer.rw.error : ""
            font.family: Theme.serif; font.italic: true; font.pixelSize: ov.wnd.px(20); color: Theme.soft
        }
        Text {
            visible: !!ov.viewer.rw && !!ov.viewer.rw.anyPushed
            width: parent.width; wrapMode: Text.WordWrap
            text: "Some of these commits are already pushed: rewriting them would need a force push, so it is refused here."
            font.family: Theme.mono; font.pixelSize: ov.wnd.px(10.5); color: Theme.alarmSoft
        }
        ListView {
            id: rwList
            y: ov.viewer.rw && ov.viewer.rw.anyPushed ? ov.wnd.px(24) : 0; width: parent.width; height: parent.height - y - ov.wnd.px(30)
            clip: true; boundsBehavior: Flickable.StopAtBounds
            model: ov.viewer.tool === "rewrite" ? ov.viewer.plan : []
            currentIndex: ov.viewer.cur
            onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
            delegate: Rectangle {
                id: rr
                required property var modelData
                required property int index
                readonly property bool here: ov.viewer.cur === rr.index
                width: rwList.width; height: ov.wnd.px(38)
                color: rr.here ? Qt.alpha(Theme.peri, 0.22) : "transparent"
                opacity: rr.modelData.op === "drop" ? 0.45 : 1
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hairline }
                Rectangle {
                    x: ov.wnd.px(8); anchors.verticalCenter: parent.verticalCenter
                    width: ov.wnd.px(74); height: ov.wnd.px(22)
                    color: rr.modelData.op === "pick" ? "transparent" : Theme.glow; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                    Text { anchors.centerIn: parent; text: ov.viewer.opNames[rr.modelData.op]; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); color: rr.modelData.op === "pick" ? Theme.glow : Theme.ink }
                }
                Text { x: ov.wnd.px(94); width: ov.wnd.px(70); anchors.verticalCenter: parent.verticalCenter; text: rr.modelData.short; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); color: Theme.soft2 }
                Text {
                    visible: !(rr.here && ov.viewer.rwEditing)
                    x: ov.wnd.px(166); width: parent.width - x - ov.wnd.px(70); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                    text: rr.modelData.op === "reword" && rr.modelData.msg ? rr.modelData.msg : rr.modelData.subject
                    font.family: Theme.display; font.pixelSize: ov.wnd.px(13.5); font.strikeout: rr.modelData.op === "drop"; color: Theme.glow
                }
                TextInput {
                    id: rwMsg
                    visible: rr.here && ov.viewer.rwEditing
                    x: ov.wnd.px(166); width: parent.width - x - ov.wnd.px(70); anchors.verticalCenter: parent.verticalCenter
                    clip: true; font.family: Theme.display; font.pixelSize: ov.wnd.px(13.5); color: Theme.glow; selectionColor: Theme.peri
                    onVisibleChanged: if (visible) { text = rr.modelData.msg || rr.modelData.subject; selectAll(); forceActiveFocus() }
                    Keys.onPressed: (e) => {
                        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                            const p = ov.viewer.plan.slice(), c = Object.assign({}, p[rr.index]); c.msg = text.trim(); c.op = c.msg && c.msg !== c.subject ? "reword" : c.op
                            p[rr.index] = c; ov.viewer.plan = p; ov.viewer.rwEditing = false; ov.keysItem.forceActiveFocus()
                        } else if (e.key === Qt.Key_Escape) { ov.viewer.rwEditing = false; ov.keysItem.forceActiveFocus() }
                        else return
                        e.accepted = true
                    }
                }
                Text { anchors.right: parent.right; anchors.rightMargin: ov.wnd.px(8); anchors.verticalCenter: parent.verticalCenter; text: rr.modelData.pushed ? "pushed" : rr.modelData.when; font.family: Theme.mono; font.pixelSize: ov.wnd.px(10); color: rr.modelData.pushed ? Theme.alarmSoft : Theme.soft2 }
                MouseArea { anchors.fill: parent; onClicked: { ov.viewer.cur = rr.index; ov.keysItem.forceActiveFocus() } }
            }
        }
        Text {
            anchors.bottom: parent.bottom
            width: parent.width; wrapMode: Text.WordWrap
            text: "keep leaves a commit · reword changes its message · squash melts it into the one above (keeps that message) · drop removes it. Nothing changes until ctrl ⏎."
            font.family: Theme.mono; font.pixelSize: ov.wnd.px(9.5); color: Theme.muted
        }
    }
}
