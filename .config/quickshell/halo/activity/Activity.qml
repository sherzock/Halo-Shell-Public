// Activity (2026-12-20, the user asked for it): no window; runs while the shell does.
//   Screen time: the app with the focus (its window class) gets 10 s every 10 s while you are not idle
//     (2 min without input; a video or game that inhibits idle still counts). Per day, 35 days, in
//     ~/.local/state/halo/usage.json (written every minute and on exit). Shown in the hub's Activity tab.
//   Games (backends/game-scan.py): a window whose process Steam (or Lutris / Heroic) started as a game, or whose
//     class matches power.game_match (steam_app_N, gamescope). Kept in ~/.local/state/halo/games.json with
//     their name (Steam's app manifest, else the window title); Settings → Power → GAMES lists them.
//   Game mode on its own (power.game_auto) — rethought the same day after Cookie Clicker went black:
//     - on once a game has been open 4 s, off once none has been for 10 s (a game opening / closing windows
//       while it starts made it flap); game-mode.sh applies it live (no reload, no refresh-rate change);
//     - the style per game (power.games[class].style: default | auto | cool | full | off — off = never for it),
//       else power.game_style; off only if it was turned on this way, never one you turned on;
//     - turned off by hand while playing, it stays off until all games close and one opens again.
//   No fps limit (2026-12-20, taken out the same day): it went through MangoHud loaded into every Vulkan program
//     (MANGOHUD=1), and MangoHud aborted inside Steam's runtime — DOOM crashed, Steam's shader compiler too.
//     "cool" saves power with the power-saver profile and vsync instead; since 2026-12-20 game-governor.py
//     adapts the profile, the fans and the CPU's top speed to the game and keeps it under the limits.
//   What it saw and did: $XDG_RUNTIME_DIR/halo-activity.log (gone at reboot).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "../common"

Scope {
    id: act
    readonly property string stateDir: Sys.home + "/.local/state/halo"
    readonly property var pw: Sys.cfg("power")
    readonly property bool autoOn: pw.game_auto !== false

    // ---------- screen time ----------
    FileView { id: usageFile; path: act.stateDir + "/usage.json"; blockLoading: true; printErrors: false }
    FileView { id: gamesFile; path: act.stateDir + "/games.json"; blockLoading: true; printErrors: false }
    property string cls: ""            // the focused window's class
    property bool dirty: false
    IdleMonitor { id: idle; timeout: 120; respectInhibitors: true }
    function day(t) { return Qt.formatDate(t || new Date(), "yyyy-MM-dd") }
    Component.onCompleted: {
        try { Shared.usage = JSON.parse(usageFile.text() || "{}").days || {} } catch (e) { Shared.usage = {} }
        try { Shared.games = JSON.parse(gamesFile.text() || "{}").games || {} } catch (e) { Shared.games = {} }
        scanner.running = true
    }
    Component.onDestruction: save()
    Timer {
        interval: 10000; running: true; repeat: true
        onTriggered: {
            if (!act.cls || idle.isIdle) return
            const d = act.day(), u = Object.assign({}, Shared.usage), today = Object.assign({}, u[d] || {})
            today[act.cls] = (today[act.cls] || 0) + 10
            u[d] = today
            Shared.usage = u
            act.dirty = true
        }
    }
    Timer { interval: 60000; running: true; repeat: true; onTriggered: act.save() }
    function save() {
        if (!dirty) return
        dirty = false
        const keep = {}, cut = day(new Date(Date.now() - 35 * 86400000))
        for (const d in Shared.usage) if (d >= cut) keep[d] = Shared.usage[d]
        Quickshell.execDetached(["mkdir", "-p", stateDir])
        usageFile.setText(JSON.stringify({ days: keep }) + "\n")
    }

    // ---------- games ----------
    Connections {
        target: Hyprland
        function onRawEvent(ev) {
            if (ev.name === "activewindow") act.cls = ev.data.slice(0, ev.data.indexOf(","))
            else if (ev.name === "openwindow" || ev.name === "closewindow") scan.restart()
        }
    }
    Timer { id: scan; interval: 700; onTriggered: if (!scanner.running) scanner.running = true }
    Process {
        id: scanner
        command: ["python3", Sys.backends + "/game-scan.py", act.pw.game_match || ""]
        stdout: StdioCollector { onStreamFinished: act.gotScan(text) }
    }
    property bool scanned: false
    property var open: []              // [{cls, title, pid, appid, fullscreen}]
    property var since: ({})           // cls → when it was first seen open (ms)
    function gotScan(t) {
        let r
        try { r = JSON.parse(t) } catch (e) { return }
        if (!scanned) cls = r.focused || ""
        const first = !scanned
        scanned = true
        const before = Shared.gamesOpen, now = r.games.map(g => g.cls), snc = {}
        for (const g of r.games) {
            snc[g.cls] = since[g.cls] || Date.now()
            if (!Shared.games[g.cls]) learn(g)
        }
        since = snc
        open = r.games
        if (now.join() !== before.join()) log("games open: [" + now.join(", ") + "]")
        Shared.gamesOpen = now
        // their processes, for game mode's governor (it puts them ahead of the rest; 2026-12-20)
        Quickshell.execDetached(["sh", "-c", 'printf "%s\\n" "$@" > "$0"', Sys.run + "/game-pids"]
            .concat(r.games.filter(g => styleFor(g.cls) !== "off" && g.pid).map(g => String(g.pid))))
        if (!autoOn || first) return      // at the shell's start: what's open was already open (game mode as it is)
        const want = now.filter(c => styleFor(c) !== "off")
        const had = before.filter(c => styleFor(c) !== "off")
        if (want.length && !had.length) { offT.stop(); onT.restart() }
        else if (!want.length && had.length) { onT.stop(); offT.restart() }
    }

    // ---------- per game: its style ----------
    function prefs(c) { const g = (pw.games || {})[c]; return g && typeof g === "object" ? g : {} }
    function styleFor(c) {
        const s = prefs(c).style
        const ok = ["auto", "cool", "full"]
        return ok.indexOf(s) >= 0 || s === "off" ? s : ok.indexOf(pw.game_style) >= 0 ? pw.game_style : "auto"
    }
    function name(c) { return (Shared.games[c] || {}).name || c }
    Timer {
        id: onT; interval: 4000
        onTriggered: {
            const want = Shared.gamesOpen.filter(c => act.styleFor(c) !== "off")
            if (!want.length) return
            const c = want.indexOf(act.cls) >= 0 ? act.cls : want[0]
            act.log("game mode auto-on: " + act.name(c) + " · " + act.styleFor(c))
            Quickshell.execDetached([Sys.backends + "/game-mode.sh", "auto-on", act.name(c), act.styleFor(c)])
        }
    }
    Timer {
        id: offT; interval: 10000
        onTriggered: {
            if (Shared.gamesOpen.some(c => act.styleFor(c) !== "off")) return
            act.log("game mode auto-off")
            Quickshell.execDetached([Sys.backends + "/game-mode.sh", "auto-off"])
        }
    }
    // ---------- the games seen ----------
    function learn(g) {
        const all = Object.assign({}, Shared.games)
        all[g.cls] = { name: String(g.title || g.cls).slice(0, 60), appid: g.appid || "" }
        Shared.games = all
        saveGames()
        if (g.appid) steamName.createObject(act, { cls: g.cls, command: [Sys.backends + "/steam-name.sh", g.appid], running: true })
    }
    function saveGames() {
        Quickshell.execDetached(["mkdir", "-p", stateDir])
        gamesFile.setText(JSON.stringify({ games: Shared.games }, null, 1) + "\n")
    }
    Component {
        id: steamName
        Process {
            id: sn
            property string cls
            stdout: StdioCollector {
                onStreamFinished: {
                    const n = text.trim()
                    if (n && Shared.games[sn.cls]) {
                        const g = Object.assign({}, Shared.games)
                        g[sn.cls] = Object.assign({}, g[sn.cls], { name: n })
                        Shared.games = g
                        act.saveGames()
                    }
                    sn.destroy()
                }
            }
        }
    }

    // what it saw and did, for when something looks wrong: $XDG_RUNTIME_DIR/halo-activity.log (gone at reboot)
    function log(msg) {
        Quickshell.execDetached(["sh", "-c", "printf '%s %s\\n' \"$(date +%T)\" \"$1\" >> \"${XDG_RUNTIME_DIR:-/tmp}/halo-activity.log\"", "sh", msg])
    }
}
