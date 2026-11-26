// Toast (2026-11-24): a short message in a Panel with an optional action (undo…) and a draining line
// (countdowns are linear). Keyboard: the action is focusable; Esc dismisses. The drain ticks at 30 fps
// from its own timer — no Qt animation at the monitor rate. show(text, action, ms).
import QtQuick

Panel {
    id: t
    property string text: ""
    property string actionText: ""
    property int duration: 5000
    property real remaining: 1     // 1 → 0
    signal action()
    signal dismissed()
    visible: remaining > 0 && text !== ""
    width: Theme.s(360)
    implicitHeight: col.implicitHeight + 2 * padding

    function show(msg, act, ms) {
        text = msg; actionText = act || ""; duration = ms || 5000
        remaining = 1; tick.started = Date.now(); tick.restart()
    }
    function dismiss() { tick.stop(); remaining = 0; dismissed() }
    Keys.onEscapePressed: dismiss()

    Timer {
        id: tick
        property real started: 0
        interval: 33; repeat: true
        onTriggered: {
            t.remaining = Math.max(0, 1 - (Date.now() - started) / t.duration)
            if (t.remaining === 0) { stop(); t.dismissed() }
        }
    }
    Row {
        id: col
        width: parent.width
        spacing: Theme.s(12)
        Serif {
            width: parent.width - (act.visible ? act.width + parent.spacing : 0)
            anchors.verticalCenter: parent.verticalCenter
            text: t.text; size: 17; wrapMode: Text.Wrap
        }
        Btn {
            id: act
            visible: t.actionText !== ""
            text: t.actionText
            anchors.verticalCenter: parent.verticalCenter
            onClicked: { t.action(); t.dismiss() }
        }
    }
    Rectangle {      // drain
        parent: t
        anchors.bottom: parent.bottom; anchors.left: parent.left
        height: Theme.s(2); width: parent.width * t.remaining
        color: Theme.lilac
    }
}
