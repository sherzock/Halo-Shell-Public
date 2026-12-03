// Picker (2026-12-03, split out of Repo.qml — the repo plugin's viewer): shown when REPO_PATH is not a repo: the known repos (repos.idx) to open one.
// No logic here: what things do is in Repo.qml (`viewer`).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import "../../common"

Rectangle {
    id: picker
    required property var viewer        // the Repo app (state + actions, Repo.qml)
    required property var wnd           // its window (px / u)
    required property Item keysItem     // where the keys go back to
    visible: !picker.viewer.repo
    anchors.fill: parent
    color: Theme.ink
    Text { x: picker.wnd.px(25); y: picker.wnd.px(48); text: picker.viewer.prevRepo ? "[REPO] PICK ANOTHER" : "[REPO] NOT IN ONE · PICK"; font.family: Theme.mono; font.pixelSize: picker.wnd.px(10.5); font.letterSpacing: picker.wnd.px(2); color: Theme.muted }
    Text { x: picker.wnd.px(23); y: picker.wnd.px(58); text: "open a repo"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: picker.wnd.px(52); font.letterSpacing: -picker.wnd.px(52) * 0.05; color: Theme.glow }
    Column {
        x: picker.wnd.px(25); y: picker.wnd.px(160); width: picker.wnd.px(700)
        Repeater {
            model: picker.viewer.known
            Rectangle {
                id: kr
                required property string modelData
                required property int index
                width: parent.width; height: picker.wnd.px(30)
                color: picker.viewer.pickSel === index ? Qt.alpha(Theme.peri, 0.22) : "transparent"
                Text { x: picker.wnd.px(8); width: picker.wnd.px(240); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: kr.modelData.split("/").pop(); font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: picker.wnd.px(14); color: Theme.glow }
                Text { x: picker.wnd.px(260); anchors.verticalCenter: parent.verticalCenter; text: kr.modelData.replace(Sys.home, "~"); font.family: Theme.mono; font.pixelSize: picker.wnd.px(10.5); color: Theme.muted }
                MouseArea { anchors.fill: parent; onClicked: picker.viewer.pick(kr.index) }
            }
        }
    }
    Text { x: picker.wnd.px(25); y: picker.wnd.px(796); text: picker.viewer.prevRepo ? "↑ ↓ pick · ⏎ open · esc back to " + picker.viewer.prevRepo.split("/").pop() : "↑ ↓ pick · ⏎ open · esc close"; font.family: Theme.mono; font.pixelSize: picker.wnd.px(10.5); color: Theme.soft2 }
}
