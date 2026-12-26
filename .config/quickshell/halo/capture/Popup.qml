// Popup (2026-11-24): after a capture, mockup 07b. Its own short-lived process (tools/screenshot.sh,
// SHOT_UI=popup, SHOT_FILE=the image). Behaviour ported from the old shot-popup:
//   E edit (satty; saved to capture.dir and copied) · T text (OCR, tesseract eng+spa on a 3× grey copy;
//   the text is copied) · P pin (the old shot-pin window, a floating image on top) · S save (to capture.dir;
//   a second S opens the folder) · Esc. Closes by itself after 8 s — not while the pointer is on it or OCR
//   runs; every result gives another 8 s. The lilac line on top is that countdown. □× top right closes it
//   (2026-12-03); Super+S again closes it too and takes the new capture.
// Bottom right, OnDemand keyboard (click it first, then the letters work) — it never steals focus.
// 2026-11-27: text and marks in Theme.glow, not darkGlow — the ground here is Theme.ink, so in the light
// theme the always-white darkGlow was white on white.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../common"

Scope {
    id: root
    readonly property string file: Quickshell.env("SHOT_FILE") || ""
    readonly property string saveDir: ((Sys.cfg("capture") || {}).dir || "~/Pictures/Screenshots").replace(/^~/, Sys.home)
    readonly property string stamp: file.replace(/^.*shot-/, "").replace(/\.png$/, "")
    property string status: "copied to clipboard"
    property string ocrText: ""
    property bool busy: false
    property string savedPath: ""
    onStatusChanged: closeT.restart()

    // satty missing (2026-11-25: it was uninstalled and E did nothing, silently): say so instead of quitting
    function edit() { editP.running = true }
    Process {
        id: editP
        command: ["sh", "-c", 'command -v satty >/dev/null || exit 127; mkdir -p "$2" && setsid -f satty --filename "$1" '
            + '--output-filename "$2/screenshot-$3-edit.png" --early-exit --init-tool brush '
            + '--copy-command "wl-copy --type image/png" >/dev/null 2>&1', "sh", root.file, root.saveDir, root.stamp]
        onExited: (code) => { if (code === 127) root.status = "no editor: install satty"; else Qt.quit() }
    }
    function ocr() { if (busy) return; busy = true; status = "reading text…"; ocrText = ""; ocrP.running = true }
    function pin() { Quickshell.execDetached(["sh", "-c", 'SHOT_FILE="$1" exec quickshell -n -p "$2"', "sh", file, Sys.halo + "/capture/pin/shell.qml"]); Qt.quit() }
    function save() {
        if (savedPath) { Quickshell.execDetached(["xdg-open", saveDir]); Qt.quit(); return }
        const dest = saveDir + "/screenshot-" + stamp + ".png"
        saveP.command = ["sh", "-c", 'mkdir -p "$2" && cp "$1" "$3"', "sh", file, saveDir, dest]
        saveP.dest = dest
        saveP.running = true
    }
    Process {
        id: ocrP
        command: ["sh", "-c", '{ magick "$1" -colorspace Gray -resize 300% png:- 2>/dev/null || cat "$1"; } '
                  + '| tesseract - - -l eng+spa --psm 3 2>/dev/null | sed -e "s/[[:space:]]*$//" | cat -s', "sh", root.file]
        stdout: StdioCollector {
            onStreamFinished: {
                const t = text.replace(/^\s+|\s+$/g, "")
                root.busy = false
                if (!t) { root.status = "no text found"; return }
                root.ocrText = t
                Quickshell.execDetached(["wl-copy", "--", t])
                const n = t.split("\n").length
                root.status = "text copied · " + n + (n === 1 ? " line" : " lines")
            }
        }
    }
    Process {
        id: saveP
        property string dest: ""
        onExited: (code) => { if (code === 0) { root.savedPath = dest; root.status = "saved · S opens the folder" } else root.status = "couldn't save" }
    }
    Timer { id: closeT; interval: 8000; running: !hov.hovered && !root.busy; onTriggered: Qt.quit() }

    PanelWindow {
        id: win
        WlrLayershell.namespace: "shot-popup"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        exclusionMode: ExclusionMode.Ignore
        anchors { bottom: true; right: true }
        readonly property real u: screen ? Math.min(screen.height / 900, screen.width / 1440) : 1
        function px(v) { return v * u }
        margins { bottom: px(24); right: px(24) }
        implicitWidth: px(420)
        implicitHeight: box.height
        color: "transparent"

        Rectangle {
            id: box
            width: parent.width
            height: col.height
            color: Qt.alpha(Theme.ink, 0.96)
            border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
            focus: true
            HoverHandler { id: hov }
            Keys.onPressed: (e) => {
                if (e.key === Qt.Key_Escape) Qt.quit()
                else if (e.key === Qt.Key_E) root.edit()
                else if (e.key === Qt.Key_T) root.ocr()
                else if (e.key === Qt.Key_P) root.pin()
                else if (e.key === Qt.Key_S) root.save()
            }
            opacity: 0
            transform: Translate { id: slide; x: win.px(16) }
            Component.onCompleted: intro.start()
            ParallelAnimation {
                id: intro
                NumberAnimation { target: box; property: "opacity"; to: 1; duration: 300 }
                NumberAnimation { target: slide; property: "x"; to: 0; duration: 450; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
            }
            // the countdown line
            Rectangle {
                height: Math.max(1, win.px(1.5)); color: Theme.lilac
                width: parent.width * (closeT.running ? 1 : 0)
                NumberAnimation on width { id: cd; running: closeT.running; from: box.width; to: 0; duration: closeT.interval }
                Connections { target: closeT; function onRunningChanged() { if (closeT.running) cd.restart() } }
            }
            Column {
                id: col
                width: parent.width
                Item {
                    width: parent.width; height: win.px(126)
                    Rectangle {
                        id: th
                        x: win.px(14); y: win.px(16); width: win.px(150); height: win.px(96)
                        color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                        Image {
                            id: img
                            anchors.fill: parent; anchors.margins: 2
                            source: root.file ? "file://" + root.file : ""
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true; smooth: true; mipmap: true; cache: false
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.pin() }
                    }
                    // close (2026-12-03): Esc did it only after a click into the popup
                    Rectangle {
                        anchors.right: parent.right; anchors.rightMargin: win.px(12); y: win.px(12)
                        width: win.px(24); height: width
                        color: xm.containsMouse ? Qt.alpha(Theme.peri, 0.25) : "transparent"
                        border.width: 1; border.color: Qt.alpha(Theme.glow, xm.containsMouse ? 0.7 : 0.4)
                        Text { anchors.centerIn: parent; text: "×"; font.pixelSize: win.px(16); color: Theme.glow }
                        MouseArea { id: xm; anchors.fill: parent; anchors.margins: -win.px(4); hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: Qt.quit() }
                    }
                    Column {
                        x: th.x + th.width + win.px(14); y: win.px(16)
                        width: parent.width - x - win.px(44)
                        spacing: win.px(4)
                        Text { width: parent.width; elide: Text.ElideRight; text: root.status; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(20); font.letterSpacing: -win.px(20) * 0.04; color: Theme.glow }
                        Text { text: "png · " + (img.status === Image.Ready ? img.sourceSize.width + " × " + img.sourceSize.height : "…"); font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft2 }
                        Item { width: 1; height: win.px(12) }
                        Row {
                            spacing: win.px(4)
                            Repeater {
                                model: [["E", "edit"], ["T", root.busy ? "reading" : "text"], ["P", "pin"], ["S", root.savedPath ? "folder" : "save"]]
                                Rectangle {
                                    id: ab
                                    required property var modelData
                                    width: abT.width + win.px(16); height: win.px(34)
                                    color: abm.containsMouse ? Qt.alpha(Theme.peri, 0.2) : "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                                    Text { id: abT; anchors.centerIn: parent; text: ab.modelData[0] + " " + ab.modelData[1]; font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.glow }
                                    MouseArea {
                                        id: abm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                                        onClicked: ({ E: root.edit, T: root.ocr, P: root.pin, S: root.save })[ab.modelData[0]]()
                                    }
                                }
                            }
                        }
                    }
                }
                Rectangle { visible: root.ocrText !== ""; width: parent.width; height: 1; color: Qt.alpha(Theme.glow, 0.2) }
                Column {
                    visible: root.ocrText !== ""
                    x: win.px(14); width: parent.width - win.px(28)
                    topPadding: win.px(14); bottomPadding: win.px(14)
                    spacing: win.px(8)
                    Text { text: "RECOGNIZED · TESSERACT ENG+SPA · COPIED"; font.family: Theme.mono; font.pixelSize: win.px(10); font.letterSpacing: win.px(1.8); color: Theme.soft2 }
                    Text {
                        width: parent.width
                        text: root.ocrText.split("\n").slice(0, 8).join("\n")
                        elide: Text.ElideRight; maximumLineCount: 8
                        font.family: Theme.mono; font.pixelSize: win.px(12); lineHeight: 1.3; color: Theme.glow
                    }
                }
            }
        }
    }
}
