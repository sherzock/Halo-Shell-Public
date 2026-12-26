// Upkeep (2026-12-20): no window; small checks on this computer now and then.
//   Held packages (backends/pin-check.py, ~/.config/hypr/pins.json): 2 min after the shell starts and every
//   6 h, a look at the repos (checkupdates' own copy of the databases, no root) for a new version of a held
//   package or of what broke it — one notification per new version. Shared.pins for Settings → System.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../common"

Scope {
    id: up
    Timer { interval: 120000; running: true; onTriggered: pins.running = true }
    Timer { interval: 6 * 3600 * 1000; running: true; repeat: true; onTriggered: if (!pins.running) pins.running = true }
    // what's known already, at once (no network): Settings shows it before the first real look
    Process {
        running: true
        command: ["python3", Sys.backends + "/pin-check.py", "--offline"]
        stdout: StdioCollector { onStreamFinished: up.got(text) }
    }
    Process {
        id: pins
        command: ["python3", Sys.backends + "/pin-check.py"]
        stdout: StdioCollector { onStreamFinished: up.got(text) }
    }
    function got(t) { try { Shared.pins = JSON.parse(t) } catch (e) {} }
}
