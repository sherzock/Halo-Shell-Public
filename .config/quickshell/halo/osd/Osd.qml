// OSD (2026-11-24): volume, mic, brightness and charger — ported from the old osd/Osd.qml.
// Behaviour kept: volume/mute follow PipeWire (any change, from any app); mic mute; the charger plug
// (sound + level); sounds on Bluetooth connect/disconnect and on internet up/down (nmcli monitor);
// a "click" per volume step; nothing at start-up (PipeWire fills everything in at once).
// New: brightness follows ~/.local/state/brightness (written by waybar/scripts/brightness.sh), so the
// `osd brightness` IPC from hyprland.lua is no longer needed (kept for compatibility).
// Where it shows (HALO): in the bar's island (Shared.flash). Only while the bar is hidden (fullscreen)
// or not loaded does this part show its own window — a narrow vertical gauge at the right edge
// (not mocked; same language: panel + overshoot, haze→glow level, orb at the top of the level).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Bluetooth
import "../common"

Scope {
    id: root
    readonly property var sink: Pipewire.defaultAudioSink
    readonly property var source: Pipewire.defaultAudioSource
    PwObjectTracker { objects: [root.sink, root.source] }

    property bool armed: false
    Timer { id: armTimer; interval: 1500; running: true; onTriggered: root.armed = true }
    onSinkChanged: { armed = false; armTimer.restart() }

    // what is shown (also by the fallback window)
    property string kind: ""
    property var data: ({})
    property bool shown: false
    Timer { id: hideTimer; interval: 1500; onTriggered: root.shown = false }

    function emit(kind, data) {
        if (!armed) return
        root.kind = kind; root.data = data
        Shared.flash(kind, data)
        if (Shared.barHidden || !Shared.barLoaded) { shown = true; hideTimer.restart() }
    }
    function volume() {
        if (!sink || !sink.audio) return
        const v = Math.round(sink.audio.volume * 100)
        emit("volume", { value: sink.audio.muted ? 0 : v, label: sink.audio.muted ? "mute" : String(v), muted: sink.audio.muted })
    }
    function mic() {
        if (!source || !source.audio) return
        const v = Math.round(source.audio.volume * 100)
        emit("mic", { value: source.audio.muted ? 0 : v, label: source.audio.muted ? "mute" : String(v), muted: source.audio.muted })
    }

    Connections {
        target: root.sink ? root.sink.audio : null
        function onVolumeChanged() { root.volume(); if (root.armed) clickTimer.restart() }
        function onMutedChanged() { root.volume(); if (root.armed) clickTimer.restart() }
    }
    Connections {
        target: root.source ? root.source.audio : null
        function onMutedChanged() { root.mic() }
    }
    // the drop of light's pitch follows the level (2026-11-26, tools/make-sounds.py: volume-0 … volume-10,
    // D4 at 0 % → D6 at 100 %; muted = the lowest)
    Timer {
        id: clickTimer; interval: 120
        onTriggered: {
            const a = root.sink && root.sink.audio
            const lvl = !a || a.muted ? 0 : Math.max(0, Math.min(10, Math.round(a.volume * 10)))
            Sys.sound("volume-" + lvl)
        }
    }

    // Bluetooth connect / disconnect sounds
    Variants {
        model: Bluetooth.devices.values
        delegate: Connections {
            required property var modelData
            target: modelData
            function onConnectedChanged() { if (root.armed) Sys.sound(modelData.connected ? "bt-in" : "bt-out") }
        }
    }
    // internet up / down sounds
    property string connectivity: ""
    Process {
        running: true
        command: ["nmcli", "monitor"]
        stdout: SplitParser {
            onRead: (line) => {
                const m = line.match(/^Connectivity is now '(\w+)'/)
                if (!m) return
                const was = root.connectivity
                root.connectivity = m[1]
                if (!root.armed || !was) return
                if (m[1] === "full" && was !== "full") Sys.sound("net-up")
                else if (m[1] === "none" && was === "full") Sys.sound("net-down")
            }
        }
    }
    // charger
    Connections {
        target: UPower
        function onOnBatteryChanged() {
            if (!root.armed) return
            const b = UPower.displayDevice
            const v = b && b.ready ? Math.round(b.percentage * 100) : 0
            Sys.sound(UPower.onBattery ? "power-unplug" : "power-plug")
            root.emit("charge", { value: v, label: v + "%", plugged: !UPower.onBattery })
        }
    }
    // brightness: brightness.sh keeps the level in this file
    FileView {
        id: brightFile
        path: Sys.home + "/.local/state/brightness"
        watchChanges: true
        printErrors: false
        onFileChanged: { reload(); root.brightness() }
    }
    function brightness() {
        const v = parseInt(brightFile.text()) || 0
        if (v > 0) emit("brightness", { value: v, label: String(v) })
    }

    IpcHandler {
        target: "osd"
        function brightness(): void { brightFile.reload(); root.brightness() }
        function volume(): void { root.volume() }
    }

    // ---- fallback window (bar hidden) ----
    PanelWindow {
        id: w
        visible: root.shown
        WlrLayershell.namespace: "osd"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Ignore
        anchors.right: true
        margins.right: Theme.s(Theme.notifEdge)
        implicitWidth: Theme.s(64) + 2 * Theme.s(Theme.overshootLen)
        implicitHeight: Theme.s(236) + 2 * Theme.s(Theme.overshootLen)
        color: "transparent"

        Panel {
            id: gauge
            x: Theme.s(Theme.overshootLen); y: Theme.s(Theme.overshootLen)
            width: Theme.s(64); height: Theme.s(236)
            padding: Theme.s(12)
            readonly property real frac: Math.max(0, Math.min(1, (root.data.value || 0) / 100))
            Column {
                width: parent.width
                spacing: Theme.s(10)
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: ({ volume: "VOL", mic: "MIC", brightness: "BRI", charge: "BAT" })[root.kind] || ""
                    color: root.data.muted ? Theme.alarmSoft : Theme.muted
                }
                Item {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Theme.s(18); height: Theme.s(140)
                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: Theme.s(4); height: parent.height; color: Theme.hairline }
                    Rectangle {
                        anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
                        width: Theme.s(4); height: parent.height * gauge.frac
                        gradient: Gradient {
                            GradientStop { position: 0; color: Theme.glow }
                            GradientStop { position: 0.5; color: Theme.peri2 }
                            GradientStop { position: 1; color: Theme.haze }
                        }
                        Behavior on height { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }
                    Orb {
                        size: Theme.s(14)
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: parent.height * (1 - gauge.frac) - size / 2
                        Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                    }
                }
                Display {
                    anchors.horizontalCenter: parent.horizontalCenter
                    size: 22; trackingEm: -0.03
                    text: root.data.muted ? "—" : (root.data.value ?? "")
                }
            }
        }
    }
}
