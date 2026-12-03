// Seg (2026-12-02): segmented choice. model = [{v, label}]. Tab focuses the row, ←/→ change the value.
import QtQuick

FocusScope {
    id: seg
    property var model: []
    property var value
    signal picked(var v)
    activeFocusOnTab: true
    implicitHeight: row.implicitHeight
    implicitWidth: row.implicitWidth
    function idx() { for (let i = 0; i < model.length; i++) if (model[i].v === value) return i; return 0 }
    Keys.onPressed: (e) => {
        const i = idx()
        if (e.key === Qt.Key_Left && i > 0) { seg.picked(model[i - 1].v); e.accepted = true }
        else if (e.key === Qt.Key_Right && i < model.length - 1) { seg.picked(model[i + 1].v); e.accepted = true }
    }
    Row {
        id: row
        spacing: -1
        Repeater {
            model: seg.model
            Btn {
                required property var modelData
                text: modelData.label
                active: modelData.v === seg.value
                activeFocusOnTab: false
                onClicked: { seg.forceActiveFocus(); seg.picked(modelData.v) }
            }
        }
    }
    Rectangle {
        anchors.fill: parent; anchors.margins: -Theme.s(3)
        color: "transparent"; border.width: 1; border.color: Theme.lilac
        visible: seg.activeFocus
    }
}
