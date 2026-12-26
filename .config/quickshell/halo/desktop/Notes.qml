// Notes (2026-11-24): sticky notes + the desktop's clickable key hints, on their own layer "desktop-notes"
// (Bottom, over the wallpaper, under windows; blur from the existing Hyprland rule). Only while the
// workspace is empty, like the rest of the desktop. Ported from the old desktop/Notes.qml:
//   right-click the desktop → New note; right-click a note → Delete; drag the header, resize the corner;
//   a note left empty when it loses focus goes away silently; deleted on purpose → a "Note deleted"
//   notification with an Undo button (2026-12-18, was a toast: the user wanted a real notification, so it
//   also waits in the notification centre). Each deletion keeps its own copy, so any of them can come back.
//   Saved in ~/.local/share/hypr-notes/notes.json (same file and format as the old rice).
// Look (mockup 02): a translucent box with the overshoot corners, "NOTE · drag here ×" header (mono),
// the text in Instrument Serif 20.
// Keyboard: `quickshell ipc -c halo call desktop newNote` makes one and takes the keyboard (Exclusive until
// you leave); in a note: Esc leaves, Ctrl+Del deletes (undo), Ctrl+arrows move it, Ctrl+⇧arrows resize it,
// Ctrl+Tab goes to the next note. The menu: ↑↓ / ⏎ / Esc.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../common"

Scope {
    id: root
    required property bool shown
    property bool lofiOn: false
    property var screen

    readonly property string dir: Sys.home + "/.local/share/hypr-notes"
    ListModel { id: notes }
    FileView { id: store; path: root.dir + "/notes.json"; blockLoading: true; printErrors: false }
    property int nextUid: 1
    Component.onCompleted: {
        try {
            for (const n of JSON.parse(store.text()).notes || [])
                notes.append({ uid: root.nextUid++, nx: n.x, ny: n.y, nw: n.w, nh: n.h, sw: n.sw || 0, sh: n.sh || 0, body: n.text || "" })
        } catch (e) { Sys.unreadable("notes", store.path, store.text(), e) }
    }
    Timer { id: saveTimer; interval: 400; onTriggered: root.save() }
    function save() {
        const out = []
        for (let i = 0; i < notes.count; i++) {
            const n = notes.get(i)
            if (n.body.trim() === "") continue          // an empty note is never written (it may still be in the making)
            out.push({ x: Math.round(n.nx), y: Math.round(n.ny), w: Math.round(n.nw), h: Math.round(n.nh), sw: Math.round(n.sw), sh: Math.round(n.sh), text: n.body })
        }
        Quickshell.execDetached(["mkdir", "-p", dir])
        store.setText(JSON.stringify({ notes: out }, null, 2) + "\n")
    }
    // a note's place on this screen: from the size it was left on (unknown in old notes.json: as big as needed to
    // hold it), each edge's distance kept (Sys.edgeMap), never off the screen
    function place(v, size, from, to) {
        if (to <= 0) return v
        const f = from > 0 ? from : Math.max(to, v + size + 8)
        return Math.max(0, Math.min(to - size, Sys.edgeMap(v, size, f, to)))
    }
    function indexOf(uid) { for (let i = 0; i < notes.count; i++) if (notes.get(i).uid === uid) return i; return -1 }

    property int focusUid: -1      // focus this note once its delegate exists
    property bool grab: false      // keyboard taken by IPC: Exclusive until the note is left
    function addNote(x, y) {
        const nw = Theme.s(230), nh = Theme.s(140)
        const uid = nextUid++
        focusUid = uid
        notes.append({ uid: uid, nx: Math.max(8, Math.min(x, win.width - nw - 8)), ny: Math.max(8, Math.min(y, win.height - nh - 8)),
                       nw: nw, nh: nh, sw: win.width, sh: win.height, body: "" })
        saveTimer.restart()
    }
    function newNoteByKey() {
        if (!shown) return
        grab = true
        addNote(win.width * 0.55, win.height * 0.26 + notes.count * Theme.s(24))
    }
    // deleted notes waiting for an undo: token → { index, n }. notify-send --wait prints "undo" when the
    // button is pressed (popup or centre) and exits when the notification is closed, which drops the copy.
    property var removed: ({})
    property int nextToken: 1
    Component {
        id: undoAsk
        Process {
            id: ask
            property int token
            stdout: StdioCollector {
                onStreamFinished: {
                    if (text.trim() === "undo") root.restoreNote(ask.token)
                    else delete root.removed[ask.token]
                    ask.destroy()
                }
            }
        }
    }
    function esc(t) { return t.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function removeNote(uid, undoable) {
        const i = indexOf(uid)
        if (i < 0) return
        const n = notes.get(i)
        if (undoable) {
            const token = nextToken++
            removed[token] = { index: i, n: { uid: n.uid, nx: n.nx, ny: n.ny, nw: n.nw, nh: n.nh, sw: n.sw, sh: n.sh, body: n.body } }
            const line = n.body.trim().split("\n")[0]
            const snippet = line.length > 60 ? line.slice(0, 59) + "…" : line
            undoAsk.createObject(root, { token: token, running: true, command: ["notify-send", "-a", "Notes",
                "-h", "boolean:suppress-sound:true", "-A", "undo=Undo", "--wait", "Note deleted", esc(snippet)] })
        }
        notes.remove(i)
        saveTimer.restart()
        stage.forceActiveFocus()
    }
    function restoreNote(token) {
        const r = removed[token]
        if (!r) return
        delete removed[token]
        notes.insert(Math.min(r.index, notes.count), r.n)
        saveTimer.restart()
    }
    function leave() { grab = false; stage.forceActiveFocus() }

    PanelWindow {
        id: win
        FitProbe { name: "notes"; window: win }   // halo fit (tools/test-screens.sh)
        screen: root.screen
        // not through a panel (2026-12-16); fades with the desktop widgets (.35 s) instead of going in a frame
        visible: root.shown && (!Shared.covered || stage.opacity > 0)
        WlrLayershell.namespace: "desktop-notes"
        WlrLayershell.layer: WlrLayer.Bottom
        WlrLayershell.keyboardFocus: root.grab ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.OnDemand
        anchors { top: true; bottom: true; left: true; right: true }   // under the bar, as the old notes
        color: "transparent"
        readonly property real u: Sys.primaryScreen ? Sys.primaryScreen.height / 900 : 1
        function px(v) { return v * u }

        FocusScope {
            id: stage
            anchors.fill: parent
            focus: true
            opacity: Shared.covered ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: Sys.still ? 0 : 350; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
            Keys.onEscapePressed: { menu.visible = false; root.leave() }

            // right click on the desktop: the menu
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onPressed: (m) => {
                    if (m.button === Qt.RightButton) menu.openAt(m.x, m.y, -1)
                    else { menu.visible = false; root.leave() }
                }
            }

            Text {   // the hint (mockup: under the note)
                visible: !menu.visible
                readonly property var first: notes.count ? notes.get(0) : null
                // kept on the screen (2026-12-26, tools/test-screens.sh: px(790) of a portrait 1080×1920 is 1685)
                x: Math.max(0, Math.min(parent.width - implicitWidth - win.px(24), first ? first.nx : win.px(790)))
                y: Math.max(0, Math.min(parent.height - implicitHeight - win.px(24), first ? first.ny + first.nh + Theme.s(36) : win.px(372)))
                text: "right-click the desktop → New note…"
                font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted
            }

            Repeater {
                id: rep
                model: notes
                delegate: Item {
                    id: note
                    required property int index
                    required property var model
                    // where it was left, on this screen (2026-12-24): sw / sh = the screen's size then; on another
                    // size it keeps its distance to the nearest edge and stays inside (notes went off a 21:9 screen)
                    x: root.place(model.nx, model.nw, model.sw, win.width); y: root.place(model.ny, model.nh, model.sh, win.height)
                    width: model.nw; height: model.nh
                    readonly property bool editing: body.activeFocus
                    function store() {
                        notes.setProperty(note.index, "nx", note.x); notes.setProperty(note.index, "ny", note.y)
                        notes.setProperty(note.index, "nw", note.width); notes.setProperty(note.index, "nh", note.height)
                        notes.setProperty(note.index, "sw", win.width); notes.setProperty(note.index, "sh", win.height)
                        note.x = Qt.binding(() => root.place(note.model.nx, note.model.nw, note.model.sw, win.width))
                        note.y = Qt.binding(() => root.place(note.model.ny, note.model.nh, note.model.sh, win.height))
                        saveTimer.restart()
                    }
                    Component.onCompleted: if (model.uid === root.focusUid) { root.focusUid = -1; body.forceActiveFocus() }

                    Panel {
                        anchors.fill: parent
                        padding: 0
                        fill: Theme.light ? Qt.rgba(1, 1, 1, 0.6) : Qt.rgba(16 / 255, 14 / 255, 34 / 255, 0.6)
                        borderColor: note.editing ? Theme.lilac : Qt.alpha(Theme.glow, 0.4)
                    }
                    // header: drag here, × deletes
                    Item {
                        id: head
                        width: parent.width; height: Theme.s(24)
                        Text {
                            x: Theme.s(8); anchors.verticalCenter: parent.verticalCenter
                            text: "NOTE · drag here"
                            font.family: Theme.mono; font.pixelSize: Theme.t(10); color: Theme.soft2
                        }
                        MouseArea {
                            anchors.fill: parent
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                            drag.target: note
                            drag.minimumX: 0; drag.minimumY: 0
                            drag.maximumX: win.width - note.width; drag.maximumY: win.height - note.height
                            onPressed: (m) => { if (m.button === Qt.RightButton) { const p = mapToItem(stage, m.x, m.y); menu.openAt(p.x, p.y, note.model.uid) } }
                            onReleased: note.store()
                        }
                        Text {
                            anchors { right: parent.right; rightMargin: Theme.s(8); verticalCenter: parent.verticalCenter }
                            text: "×"
                            font.pixelSize: Theme.t(13); color: xma.containsMouse ? Theme.glow : Theme.soft2
                            MouseArea { id: xma; anchors.fill: parent; anchors.margins: -Theme.s(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: root.removeNote(note.model.uid, true) }
                        }
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.18) }
                    }
                    Flickable {
                        id: fl
                        anchors { top: head.bottom; left: parent.left; right: parent.right; bottom: parent.bottom; margins: Theme.s(1) }
                        contentHeight: body.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        TextEdit {
                            id: body
                            width: fl.width
                            leftPadding: Theme.s(12); rightPadding: Theme.s(12); topPadding: Theme.s(10); bottomPadding: Theme.s(14)
                            text: note.model.body
                            wrapMode: TextEdit.Wrap
                            font.family: Theme.serif; font.pixelSize: Theme.t(20)
                            color: Theme.glow
                            selectionColor: Theme.peri; selectedTextColor: Theme.white
                            cursorDelegate: Rectangle { width: Theme.stroke(1.5); color: Theme.lilac; visible: body.cursorVisible }
                            onTextChanged: if (text !== note.model.body) { notes.setProperty(note.index, "body", text); saveTimer.restart() }
                            onCursorRectangleChanged: {
                                const r = cursorRectangle
                                if (r.y < fl.contentY) fl.contentY = r.y
                                else if (r.y + r.height > fl.contentY + fl.height) fl.contentY = r.y + r.height - fl.height + Theme.s(14)
                            }
                            onActiveFocusChanged: if (!activeFocus && text.trim() === "") Qt.callLater(() => root.removeNote(note.model.uid, false))
                            Text {
                                visible: body.text === "" && body.activeFocus
                                x: body.leftPadding; y: body.topPadding
                                text: "write something."
                                font: body.font; color: Theme.muted
                            }
                            Keys.onPressed: (e) => {
                                const ctrl = e.modifiers & Qt.ControlModifier, sh = e.modifiers & Qt.ShiftModifier
                                const st = Theme.s(16)
                                if (e.key === Qt.Key_Escape) root.leave()
                                else if (ctrl && e.key === Qt.Key_Delete) root.removeNote(note.model.uid, true)
                                else if (ctrl && e.key === Qt.Key_Tab) { const nx = rep.itemAt((note.index + 1) % notes.count); if (nx) nx.focusBody() }
                                else if (ctrl && !sh && e.key === Qt.Key_Left) { note.x = Math.max(0, note.x - st); note.store() }
                                else if (ctrl && !sh && e.key === Qt.Key_Right) { note.x = Math.min(win.width - note.width, note.x + st); note.store() }
                                else if (ctrl && !sh && e.key === Qt.Key_Up) { note.y = Math.max(0, note.y - st); note.store() }
                                else if (ctrl && !sh && e.key === Qt.Key_Down) { note.y = Math.min(win.height - note.height, note.y + st); note.store() }
                                else if (ctrl && sh && e.key === Qt.Key_Left) { note.width = Math.max(Theme.s(140), note.width - st); note.store() }
                                else if (ctrl && sh && e.key === Qt.Key_Right) { note.width += st; note.store() }
                                else if (ctrl && sh && e.key === Qt.Key_Up) { note.height = Math.max(Theme.s(80), note.height - st); note.store() }
                                else if (ctrl && sh && e.key === Qt.Key_Down) { note.height += st; note.store() }
                                else return
                                e.accepted = true
                            }
                        }
                    }
                    function focusBody() { body.forceActiveFocus() }
                    // resize corner
                    Item {
                        anchors { right: parent.right; bottom: parent.bottom }
                        width: Theme.s(14); height: width
                        Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.s(3); width: Theme.s(6); height: 1; color: Theme.muted }
                        Rectangle { anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: Theme.s(3); width: 1; height: Theme.s(6); color: Theme.muted }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.SizeFDiagCursor
                            property point start
                            property size base
                            onPressed: (m) => { start = mapToItem(stage, m.x, m.y); base = Qt.size(note.width, note.height) }
                            onPositionChanged: (m) => {
                                const p = mapToItem(stage, m.x, m.y)
                                note.width = Math.max(Theme.s(140), Math.min(win.width - note.x, base.width + p.x - start.x))
                                note.height = Math.max(Theme.s(80), Math.min(win.height - note.y, base.height + p.y - start.y))
                            }
                            onReleased: note.store()
                        }
                    }
                }
            }

            // ---------- the menu (right click) ----------
            Panel {
                id: menu
                visible: false
                padding: Theme.s(6)
                property int uid: -1
                property point at
                width: Theme.s(170); height: menuCol.implicitHeight + 2 * padding
                fill: Theme.panelFill
                function openAt(x, y, uid) {
                    menu.uid = uid; menu.at = Qt.point(x, y)
                    menu.x = Math.min(x, win.width - width - 8); menu.y = Math.min(y, win.height - height - 8)
                    visible = true
                    Qt.callLater(() => menuBtn.forceActiveFocus())
                }
                Column {
                    id: menuCol
                    width: parent.width
                    Btn {
                        id: menuBtn
                        width: parent.width
                        text: menu.uid < 0 ? "new note…" : "delete note"
                        onClicked: {
                            menu.visible = false
                            if (menu.uid < 0) root.addNote(menu.at.x, menu.at.y)
                            else root.removeNote(menu.uid, true)
                        }
                        Keys.onEscapePressed: { menu.visible = false; root.leave() }
                    }
                }
            }

            // ---------- key hints (mockup 02, bottom left): they work when clicked ----------
            Row {
                anchors { left: parent.left; leftMargin: win.px(64); bottom: parent.bottom; bottomMargin: win.px(28) }
                spacing: win.px(10)
                KeyCap { keys: Sys.key("System: Lofi mode (focus, warm light, lofi radio, rain)", "SUPER + SHIFT + D", true); label: root.lofiOn ? "lofi mode · on" : "lofi mode"; activeFocusOnTab: false
                         onClicked: Quickshell.execDetached([Sys.backends + "/lofi-mode.sh", "toggle"]) }
                KeyCap { keys: Sys.key("Tools: Shelf (drag files to the left edge)", "SUPER + Y", true); label: "shelf"; activeFocusOnTab: false; onClicked: Shared.shelfRequest("toggle") }
                KeyCap { keys: Sys.key("Notifications: Reply to latest message", "SUPER + SHIFT + N", true); label: "reply to latest"; activeFocusOnTab: false; onClicked: Shared.notifRequest("reply") }
            }
        }
    }
}
