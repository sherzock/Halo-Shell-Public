// Shelf (2026-11-24): the left-edge shelf (mockups 02 / 02b). Part of the HALO shell; shelf/shell.qml runs it
// alone. Behaviour ported from the old shelf/Shelf.qml:
//   drag files, links or text to the left edge of the screen and they stay; drag them out to another app
//   (text/uri-list for files), click copies, double-click opens; new downloads arrive by themselves and
//   the shelf peeks (in-process since 2026-11-27, was shelf/downloads-watch.py; settings shelf.downloads); strip metadata with
//   mat2 (hypr/scripts/scrub.sh → the shelf points to the clean copy); paste the clipboard in.
//   References, not copies: ~/.local/share/hypr-shelf/shelf.json (same file as the old rice).
// Look: closed = nothing on screen (2026-11-25, the user: the tab was in the way) — an invisible 4 px strip
// catches drags, and touching it with the pointer fades in the 14 px tab "SHELF n" (only with something
// inside); it fades out again 0.9 s after the pointer leaves; open = a Panel with "SHELF · drag out, click copies ×" and rows (32 px box: the
// image itself or a word — ZIP, PDF, DIR…, the name, "file · Screenshots" / "new download · just now").
// Keyboard (SUPER+Y opens it with the keyboard): ↑/↓ choose, ⏎ open, C copy, Del remove, V paste the
// clipboard, S strip metadata, X clear all, Esc close. Mouse: hover keeps it open, leaving closes it.
// Tidy downloads (2026-12-11, the user): a minute after a download finishes (the browser's own "open" still finds
// it) backends/downloads-sort.py moves it into its kind's subfolder of Downloads (Images, Documents, Archives…;
// settings shelf.sort_downloads) and the shelf row follows it; every hour the same script may offer to trash
// downloads never opened in shelf.old_downloads days (it asks at most once a week).
// IPC "shelf" keeps the old names: toggle | open | close | paste | clear.
pragma ComponentBehavior: Bound
import QtQuick
import Qt.labs.folderlistmodel
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../common"

Scope {
    id: root
    readonly property string dir: Sys.home + "/.local/share/hypr-shelf"

    // ---------- data: {kind: file|text, path, name, text, src, t} ----------
    ListModel { id: items }
    FileView { id: store; path: root.dir + "/shelf.json"; blockLoading: true; printErrors: false }
    Component.onCompleted: { try { for (const it of JSON.parse(store.text()).items || []) items.append(root.norm(it)) } catch (e) { Sys.unreadable("shelf", store.path, store.text(), e) } }
    function norm(it) { return { kind: it.kind || "text", path: it.path || "", name: it.name || "", text: it.text || "", src: it.src || "", t: it.t || 0 } }
    Timer { id: saveTimer; interval: 300; onTriggered: root.save() }
    function save() {
        const out = []
        for (let i = 0; i < items.count; i++) { const it = items.get(i); out.push({ kind: it.kind, path: it.path, name: it.name, text: it.text, src: it.src, t: it.t }) }
        Quickshell.execDetached(["mkdir", "-p", dir])
        store.setText(JSON.stringify({ items: out }, null, 2) + "\n")
    }
    function has(kind, key) {
        for (let i = 0; i < items.count; i++) {
            const it = items.get(i)
            if (it.kind === kind && (kind === "file" ? it.path === key : it.text === key)) return true
        }
        return false
    }
    function addFile(path, src) {
        if (!path || has("file", path)) return
        items.insert(0, norm({ kind: "file", path: path, name: path.replace(/\/+$/, "").split("/").pop() || path, src: src || "", t: Date.now() }))
        sel = 0; saveTimer.restart()
    }
    function addText(t, src) {
        t = String(t || "")
        if (t.trim() === "" || has("text", t)) return
        items.insert(0, norm({ kind: "text", text: t, src: src || "", t: Date.now() }))
        sel = 0; saveTimer.restart()
    }
    function addUrls(urls) {
        for (const u of urls) {
            const s = String(u)
            if (s.startsWith("file://")) addFile(decodeURIComponent(s.slice(7)), "")
            else addText(s, "")
        }
    }
    function remove(i) { if (i < 0 || i >= items.count) return; items.remove(i); sel = Math.min(sel, items.count - 1); saveTimer.restart() }
    function clear() { items.clear(); save() }

    // clipboard → shelf (copied files as text/uri-list, or text)
    Process {
        id: pasteProc
        command: ["sh", "-c", "if wl-paste --list-types 2>/dev/null | grep -qx text/uri-list; then printf 'U'; wl-paste -t text/uri-list; "
                            + "else printf 'T'; wl-paste -n -t text 2>/dev/null; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const t = text
                if (t.startsWith("U")) root.addUrls(t.slice(1).split(/\r?\n/).filter(l => l && !l.startsWith("#")))
                else root.addText(t.slice(1), "clipboard")
            }
        }
    }

    // new downloads → shelf (the old watcher, settings shelf.downloads)
    readonly property bool watchDownloads: (Sys.cfg("shelf") || {}).downloads !== false
    readonly property bool sortDownloads: (Sys.cfg("shelf") || {}).sort_downloads !== false
    property string downloadsDir: ""
    Process {
        running: true
        command: ["sh", "-c", "xdg-user-dir DOWNLOAD 2>/dev/null || echo \"$HOME/Downloads\""]
        stdout: StdioCollector { onStreamFinished: root.downloadsDir = text.trim() }
    }
    // Downloads (2026-11-27: in-process, was downloads-watch.py — a Python process, ~13 MB). A FolderListModel
    // watches the folder (inotify); a name that wasn't there before is a candidate. It is taken once the folder
    // has been quiet for 1.5 s, it has no browser temp file beside it (Zen/Firefox first write an empty file
    // with the final name plus NAME.part) and it isn't empty. Hidden files, folders and temp files are ignored.
    readonly property var tempExts: [".part", ".crdownload", ".tmp", ".download", ".partial", ".!qb", ".opdownload"]
    function isTemp(n) { const l = n.toLowerCase(); return tempExts.some(e => l.endsWith(e)) }
    FolderListModel {
        id: dlModel
        // never the home itself (a user-dirs.dirs that points Downloads at ~): every file there would be "new"
        folder: (root.watchDownloads || root.sortDownloads) && root.downloadsDir && root.downloadsDir.replace(/\/$/, "") !== Sys.home
                ? "file://" + root.downloadsDir : ""
        showDirs: false
        showHidden: false
        property var known: null          // name → true; null until the first scan (what is there is old)
        property var pending: ({})        // name → true
        function scan() {
            if (status !== FolderListModel.Ready) return
            const now = {}
            for (let i = 0; i < count; i++) now[get(i, "fileName")] = get(i, "fileSize")
            if (known === null) { known = now; return }
            const p = Object.assign({}, pending)
            for (const n in now) if (!(n in known) && !root.isTemp(n)) p[n] = true
            known = now; pending = p
            if (Object.keys(p).length) dlSettle.restart()
        }
        onStatusChanged: scan()
        onCountChanged: scan()
        onFolderChanged: known = null
    }
    Timer {
        id: dlSettle; interval: 1500
        onTriggered: {
            const k = dlModel.known || {}, p = Object.assign({}, dlModel.pending)
            let wait = false
            for (const n in p) {
                if (!(n in k)) { delete p[n]; continue }                                         // gone
                if (root.tempExts.some(e => (n + e) in k)) { wait = true; continue }             // still downloading
                if (k[n] > 0) {
                    if (root.watchDownloads) {
                        root.addFile(root.downloadsDir + "/" + n, "download")
                        root.flash("downloaded.")
                        if (!win.open) win.show("peek")
                    }
                    if (root.sortDownloads) root.toSort = root.toSort.concat([{ path: root.downloadsDir + "/" + n, at: Date.now() + 60000 }])
                }
                delete p[n]
            }
            dlModel.pending = p
            if (wait) restart()
        }
    }

    // ---------- tidy downloads ----------
    property var toSort: []            // [{path, at}]: sorted from `at` on, one at a time
    Timer {
        interval: 10000; repeat: true; running: root.toSort.length > 0 && !sortProc.running
        onTriggered: {
            const due = root.toSort.find(x => x.at <= Date.now())
            if (!due) return
            root.toSort = root.toSort.filter(x => x !== due)
            sortProc.from = due.path
            sortProc.command = ["python3", Sys.backends + "/downloads-sort.py", "sort", due.path]
            sortProc.running = true
        }
    }
    Proc { part: "shelf"
        id: sortProc
        property string from: ""
        stdout: StdioCollector {
            onStreamFinished: {
                const to = text.trim()
                if (!to || to === sortProc.from) return
                for (let i = 0; i < items.count; i++)
                    if (items.get(i).path === sortProc.from) items.setProperty(i, "path", to)
                root.save()
            }
        }
    }
    Timer {   // old downloads never opened: the script decides whether a week has passed
        interval: 3600000; repeat: true; running: true; triggeredOnStart: true
        onTriggered: Quickshell.execDetached(["python3", Sys.backends + "/downloads-sort.py", "remind"])
    }

    // ---------- open / copy / scrub ----------
    property string msg: ""
    function flash(m) { msg = m; msgTimer.restart() }
    Timer { id: msgTimer; interval: 1600; onTriggered: root.msg = "" }
    function openItem(it) {
        if (!it) return
        if (it.kind === "file") Quickshell.execDetached(["xdg-open", it.path])
        else if (/^https?:\/\//.test(it.text.trim())) Quickshell.execDetached(["xdg-open", it.text.trim()])
        else copyItem(it)
    }
    function copyItem(it) {
        if (!it) return
        if (it.kind === "file") Quickshell.execDetached(["sh", "-c", "printf 'file://%s\\r\\n' \"$1\" | wl-copy -t text/uri-list", "sh", it.path])
        else Quickshell.execDetached(["wl-copy", "--", it.text])
        flash("copied.")
    }
    function scrub(i) {
        const it = items.get(i)
        if (scrubProc.running || !it || it.kind !== "file") return
        scrubProc.index = i
        scrubProc.command = [Sys.hyprScripts + "/scrub.sh", "--print", it.path]
        scrubProc.running = true
        flash("stripping metadata…")
    }
    Proc { part: "shelf";
        id: scrubProc
        property int index: -1
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim().split("\n").pop()
                if (p && scrubProc.index >= 0 && scrubProc.index < items.count) {
                    items.set(scrubProc.index, root.norm({ kind: "file", path: p, name: p.split("/").pop(), src: "clean copy", t: Date.now() }))
                    root.save(); root.flash("metadata removed.")
                } else root.flash("couldn't clean it.")
            }
        }
    }
    // what the row says under the name
    function meta(it, now) {
        const ago = s => s < 90 ? "just now" : s < 3600 ? Math.round(s / 60) + " min ago" : s < 86400 ? Math.round(s / 3600) + " h ago" : Math.round(s / 86400) + " d ago"
        if (it.kind === "file") {
            if (it.src === "download") return "new download · " + ago((now - it.t) / 1000)
            const parent = it.path.replace(/\/[^/]*\/?$/, "").split("/").pop() || "/"
            return (/\/$|^[^.]*$/.test(it.name) ? "folder" : "file") + " · " + (it.src === "clean copy" ? "clean copy" : parent)
        }
        if (/^https?:\/\//.test(it.text.trim())) return "link"
        return "text · " + (it.src === "clipboard" ? "from clipboard" : it.text.length + " chars")
    }
    function boxWord(it) {
        if (it.kind !== "file") return /^https?:\/\//.test(it.text.trim()) ? "↗" : "“"
        const n = it.name
        return /\/$|^[^.]*$/.test(n) ? "DIR" : /\.pdf$/i.test(n) ? "PDF" : /\.(mp3|flac|ogg|wav|m4a|opus)$/i.test(n) ? "♪"
             : /\.(mp4|mkv|webm|mov|avi)$/i.test(n) ? "▶" : /\.(zip|tar|gz|xz|zst|7z|rar)$/i.test(n) ? "ZIP"
             : (n.split(".").pop() || "").slice(0, 3).toUpperCase()
    }

    property int sel: 0
    IpcHandler {
        target: "shelf"
        function toggle(): void { if (win.open) win.close(); else win.show("key") }
        function open(): void { win.show("key") }
        function close(): void { win.close() }
        function paste(): void { pasteProc.running = true; win.show("key") }
        function clear(): void { root.clear() }
    }
    Connections {
        target: Shared
        function onShelfRequest(what) {
            if (what === "toggle") { if (win.open) win.close(); else win.show("key") }
            else if (what === "open") win.show("key")
            else if (what === "close") win.close()
            else if (what === "paste") { pasteProc.running = true; win.show("key") }
        }
    }

    PanelWindow {
        id: win
        FitProbe { name: "shelf"; window: win }   // halo fit (tools/test-screens.sh)
        screen: Sys.primaryScreen   // 2026-12-24: the desktop's screen (screens[0]'s order changes on plug)
        readonly property real u: screen ? screen.height / 900 : 1
        function px(v) { return v * u }
        readonly property real panelW: px(236)
        readonly property real panelH: Math.min(height * 0.7, px(84) + Math.max(1, items.count) * px(54) + px(22))

        property bool open: false
        property string how: ""                   // key | mouse | peek
        property bool dragging: false
        property real now: Date.now()
        function show(h) {
            how = h; open = true; closeTimer.stop(); now = Date.now()
            if (h === "peek") peekTimer.restart()
            if (h === "key") { root.sel = Math.max(0, Math.min(root.sel, items.count - 1)); Qt.callLater(() => keys.forceActiveFocus()) }
            Sys.sound("open")
        }
        function close() { if (!open) return; open = false; how = ""; Sys.sound("close") }

        WlrLayershell.namespace: "shelf"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: open && how === "key" ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors { left: true; top: true; bottom: true }
        // closed (2026-12-03, memory): only as wide as the tab, not the panel — a smaller surface; it widens as the
        // panel starts to show and narrows once it has faded out
        implicitWidth: panel.visible ? panelW + px(20) : px(16)
        color: "transparent"
        // closed: only the edge strip and the tab take input (drags, clicks); open: the panel
        // the tab only takes input while it is shown (hidden, it would eat clicks on windows at the edge)
        mask: Region { item: win.open ? panel : strip; Region { item: tabHit } }
        readonly property bool tabShown: !win.open && items.count > 0 && (hov.hovered || tabHold.running)
        Timer { id: tabHold; interval: 900 }
        Connections { target: hov; function onHoveredChanged() { if (!hov.hovered) tabHold.restart() } }
        Item { id: tabHit; x: tab.x; y: tab.y; width: win.tabShown ? tab.width : 0; height: tab.height }

        Item { id: strip; x: 0; width: Theme.s(4); height: parent.height }
        HoverHandler {
            id: hov
            onHoveredChanged: {
                if (hovered) { if (win.open && win.how === "peek") win.how = "mouse"; closeTimer.stop() }
                else if (win.open && win.how !== "key" && !win.dragging) closeTimer.restart()
            }
        }
        Timer { id: closeTimer; interval: 700; onTriggered: if (!hov.hovered && !win.dragging && win.how !== "key") win.close() }
        Timer { id: peekTimer; interval: 3500; onTriggered: if (win.how === "peek" && !hov.hovered) win.close() }

        DropArea {
            anchors.fill: parent
            onEntered: (d) => { d.accept(Qt.CopyAction); win.dragging = true; if (!win.open) win.show("mouse") }
            onExited: { win.dragging = false; closeTimer.restart() }
            onDropped: (d) => {
                win.dragging = false
                if (d.hasUrls && d.urls.length > 0) root.addUrls(d.urls)
                else if (d.hasText) root.addText(d.text, "")
                d.accept(Qt.CopyAction)
                Sys.sound("select")
                closeTimer.restart()
            }
        }

        // ---------- closed: the tab ----------
        Rectangle {
            id: tab
            opacity: win.tabShown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity { NumberAnimation { duration: win.tabShown ? 180 : 320; easing.type: Easing.OutQuad } }
            x: win.tabShown ? -1 : -win.px(6)
            Behavior on x { NumberAnimation { duration: 260; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
            y: (parent.height - height) / 2
            width: win.px(14); height: win.px(110)
            color: Theme.light ? Qt.rgba(1, 1, 1, 0.6) : Qt.rgba(4 / 255, 4 / 255, 6 / 255, 0.6)
            border.width: 1; border.color: tma.containsMouse ? Theme.lilac : Qt.alpha(Theme.glow, 0.4)
            Text {
                anchors.centerIn: parent
                rotation: 90
                text: "SHELF " + items.count
                font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft
            }
            MouseArea { id: tma; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.show("mouse") }
        }

        // ---------- open: the panel ----------
        FocusScope {
            id: keys
            anchors.fill: parent
            Keys.onPressed: (e) => {
                const it = items.count ? items.get(root.sel) : null
                if (e.key === Qt.Key_Escape) win.close()
                else if (e.key === Qt.Key_Down || e.key === Qt.Key_J) root.sel = Math.min(items.count - 1, root.sel + 1)
                else if (e.key === Qt.Key_Up || e.key === Qt.Key_K) root.sel = Math.max(0, root.sel - 1)
                else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) root.openItem(it)
                else if (e.key === Qt.Key_C) root.copyItem(it)
                else if (e.key === Qt.Key_Delete || e.key === Qt.Key_Backspace) root.remove(root.sel)
                else if (e.key === Qt.Key_V) pasteProc.running = true
                else if (e.key === Qt.Key_S) root.scrub(root.sel)
                else if (e.key === Qt.Key_X) root.clear()
                else return
                e.accepted = true
            }
        }
        Item {
            id: panel
            x: win.open ? 0 : -width - win.px(14)
            y: (parent.height - height) / 2
            width: win.panelW; height: win.panelH
            opacity: win.open ? 1 : 0
            visible: opacity > 0
            Behavior on x { NumberAnimation { duration: 350; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
            Behavior on opacity { NumberAnimation { duration: 300 } }
            // the left border is the screen edge (mockup: border-left none)
            Rectangle { anchors.fill: parent; color: Theme.panelFill }
            Rectangle { width: parent.width; height: 1; color: win.dragging ? Theme.lilac : Qt.alpha(Theme.glow, 0.45) }
            Rectangle { y: parent.height - 1; width: parent.width; height: 1; color: win.dragging ? Theme.lilac : Qt.alpha(Theme.glow, 0.45) }
            Rectangle { x: parent.width - 1; width: 1; height: parent.height; color: win.dragging ? Theme.lilac : Qt.alpha(Theme.glow, 0.45) }

            Item {
                id: head
                x: win.px(14); y: win.px(14)
                width: parent.width - 2 * win.px(14); height: win.px(16)
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.msg ? "SHELF · " + root.msg : "SHELF · drag out, click copies"
                    font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft2
                }
                Text {
                    anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                    text: "×"; font.pixelSize: win.px(12); color: cma.containsMouse ? Theme.glow : Theme.soft2
                    MouseArea { id: cma; anchors.fill: parent; anchors.margins: -win.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: win.close() }
                }
            }
            // drop zone while dragging, or when empty
            Rectangle {
                id: zone
                visible: win.dragging || items.count === 0
                x: head.x; y: head.y + head.height + win.px(12)
                width: head.width; height: visible ? win.px(70) : 0
                color: win.dragging ? Qt.alpha(Theme.peri, 0.16) : "transparent"
                border.width: 1; border.color: win.dragging ? Theme.lilac : Qt.alpha(Theme.glow, 0.3)
                Text {
                    anchors.centerIn: parent
                    width: parent.width - win.px(16); horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                    text: win.dragging ? "drop it here." : "drag files, links or text to the left edge."
                    font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(16); color: Theme.soft
                }
            }
            ListView {
                id: list
                x: head.x; y: (zone.visible ? zone.y + zone.height : head.y + head.height) + win.px(12)
                width: head.width; height: parent.height - y - win.px(26)
                clip: true
                spacing: win.px(8)
                model: items
                currentIndex: root.sel
                boundsBehavior: Flickable.StopAtBounds
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                delegate: Rectangle {
                    id: row
                    required property int index
                    required property var model
                    readonly property bool on: root.sel === index && (win.how === "key" || rowMa.containsMouse)
                    readonly property bool isFile: model.kind === "file"
                    readonly property bool isImage: isFile && /\.(png|jpe?g|gif|webp|bmp|svg)$/i.test(model.path)
                    readonly property string uri: isFile ? "file://" + encodeURI(model.path) : ""
                    width: list.width; height: win.px(46)
                    color: on ? Qt.alpha(Theme.peri, 0.14) : "transparent"
                    border.width: 1; border.color: on ? Theme.lilac : Qt.alpha(Theme.glow, 0.25)

                    // drag out: a system drag (text/uri-list for files, text otherwise)
                    Drag.dragType: Drag.Automatic
                    Drag.supportedActions: Qt.CopyAction
                    Drag.mimeData: isFile ? { "text/uri-list": uri + "\r\n", "text/plain": model.path } : { "text/plain": model.text }
                    Drag.imageSource: row.isImage ? row.uri : ""
                    Drag.active: dragH.active
                    DragHandler { id: dragH; target: null }

                    Rectangle {
                        id: thumb
                        x: win.px(8); anchors.verticalCenter: parent.verticalCenter
                        width: win.px(34); height: win.px(24)
                        color: "transparent"; border.width: row.isImage ? 0 : 1; border.color: Qt.alpha(Theme.glow, 0.5)
                        Image {
                            anchors.fill: parent
                            visible: row.isImage
                            source: row.isImage ? row.uri : ""
                            sourceSize { width: 96; height: 64 }
                            fillMode: Image.PreserveAspectCrop
                            asynchronous: true
                        }
                        Text {
                            anchors.centerIn: parent
                            visible: !row.isImage
                            text: root.boxWord(row.model)
                            font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.glow
                        }
                    }
                    Column {
                        anchors { left: thumb.right; leftMargin: win.px(10); right: parent.right; rightMargin: win.px(8); verticalCenter: parent.verticalCenter }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: row.isFile ? row.model.name : row.model.text.replace(/\s+/g, " ").trim()
                            font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(13); color: Theme.glow
                        }
                        Text {
                            width: parent.width; elide: Text.ElideRight
                            text: root.meta(row.model, win.now)
                            font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted
                        }
                    }
                    MouseArea {
                        id: rowMa
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
                        cursorShape: dragH.active ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                        onEntered: root.sel = row.index
                        onClicked: (m) => {
                            if (m.button === Qt.RightButton || m.button === Qt.MiddleButton) root.remove(row.index)
                            else root.copyItem(row.model)
                        }
                        onDoubleClicked: root.openItem(row.model)
                    }
                }
            }
            Text {
                anchors { bottom: parent.bottom; bottomMargin: win.px(9); left: parent.left; leftMargin: win.px(14) }
                visible: items.count > 0 && !win.dragging
                text: win.how === "key" ? "⏎ open · C copy · del · V paste · S scrub" : "double-click opens · right-click removes"
                font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.muted
            }
        }
    }
}
