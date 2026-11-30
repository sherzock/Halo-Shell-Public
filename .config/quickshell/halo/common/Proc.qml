// Proc (2026-11-28): a Process that says when it fails. Same as Process, plus: a non-zero exit, or anything
// written to stderr (a Python traceback, "command not found"…), goes to Sys.problem — the shell's log and
// `halo problems` — instead of vanishing and leaving the panel empty without a trace.
//   part         who runs it (hub, bar, music…), for the log
//   quietExit    a non-zero exit is a normal answer here (e.g. "not found"): don't report it
//   quietStderr  the tool chats on stderr when all is fine: don't report that
// A part that needs stderr itself can still set its own `stderr:`.
import QtQuick
import Quickshell.Io

Process {
    id: p
    property string part: "shell"
    property bool quietExit: false
    property bool quietStderr: false
    function label() {
        const c = p.command || []
        let i = 0, w = String(c[0] || "?")
        if ((w === "sh" || w === "bash") && c[1] === "-c") return String(c[2] || "").trim().split(/\s+/)[0].replace(/^.*\//, "").slice(0, 48)
        if (/(^|\/)python3?$/.test(w) || w === "sh" || w === "bash") { i = 1; w = String(c[1] || w) }
        // the script plus its sub-command ("wifi-backend.sh connect"), when the next word is one
        const sub = String(c[i + 1] || "")
        return (w.replace(/^.*\//, "") + (/^[a-z][a-z-]{1,20}$/.test(sub) ? " " + sub : "")).slice(0, 60)
    }
    // unreadable output (2026-11-28): `catch (e) { myProc.bad(e, text) }` where the part parses stdout; no output at
    // all is a normal answer for some backends and isn't reported
    function bad(err, out) {
        if (String(out === undefined ? "" : out).trim() === "") return
        Sys.problem(p.part, p.label() + " gave unreadable output", String(err) + " · " + String(out).trim().slice(0, 120))
    }
    stderr: StdioCollector {
        onStreamFinished: if (!p.quietStderr && text.trim() !== "") Sys.problem(p.part, p.label() + " wrote an error", text)
    }
    // 9 / 15 (and 128 + those, from a shell): killed — the shell itself stops long-running backends when a panel or
    // tab closes (2026-11-28: sysmon-backend.py "exited with 15" on every tab change). Not a failure.
    onExited: (code, status) => {
        if (code !== 0 && !p.quietExit && [9, 15, 137, 143].indexOf(code) === -1)
            Sys.problem(p.part, p.label() + " exited with " + code, "")
    }
}
