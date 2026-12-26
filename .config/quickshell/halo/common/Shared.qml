pragma Singleton
// Shared (2026-11-24): live state that one HALO part produces and another shows, inside the one process
// (the old rice passed it through files in $XDG_RUNTIME_DIR; notifications still write that file for
// the old scripts). Producers: notifications (count/dnd), osd (level flashes), bar (hidden).
//   flash(kind, data): a short-lived event for the island — kind = volume | mic | brightness | charge,
//   data = { value: 0..100, label, muted }. The bar's island shows it; when the bar is hidden
//   (fullscreen) the OSD window shows it instead.
import QtQuick
import Quickshell

Singleton {
    // notifications
    property int notifCount: 0
    property bool dnd: false
    property string autoQuiet: ""          // "quiet hours" | "fullscreen" | ""
    property int held: 0                   // arrived while silenced
    property bool notifServing: false      // the HALO server owns org.freedesktop.Notifications

    // activity (activity/Activity.qml, 2026-12-20): screen time {"yyyy-MM-dd": {windowClass: seconds}}, the
    // games seen {windowClass: {name}}, the game windows open now (classes)
    property var usage: ({})
    property var games: ({})
    property var gamesOpen: []
    // held packages (upkeep/Upkeep.qml, backends/pin-check.py): [{pkg, why, since, pinned, installed, good, news, resolved}]
    property var pins: []

    // bar
    property bool barHidden: false
    property bool barTucked: false         // auto-hide: away only for now, back as soon as a panel opens (2026-12-13)
    property bool barLoaded: false
    // where the bar sits and how far it reaches into the screen from that edge, logical px (2026-11-30: the
    // desktop widgets keep clear of a side / bottom bar)
    property string barEdge: "top"
    property real barReach: 0

    // panels that cover the desktop (2026-12-16, the design review): each registers while it is open (common/Cover
    // inside its window) and the desktop widgets step back — the big clock showed through LAUNCH, KEYS, the hub…
    property var covers: ({})
    readonly property bool covered: Object.keys(covers).length > 0
    function cover(name, on) {
        if (!!covers[name] === on) return
        const c = Object.assign({}, covers)
        if (on) c[name] = true; else delete c[name]
        covers = c
    }

    // requests for the notifications part from other parts (the bar's N.): toggleCenter | toggleDnd | reply
    signal notifRequest(string what)
    // requests for the shelf (the desktop's key hints): toggle | open | close | paste
    signal shelfRequest(string what)
    signal privacyRequest()          // hub "privacy" tab / button → the Privacy screen (its own part)
    signal settingsRequest()         // hub "Settings" button → the Settings part (2026-11-25)

    // level flashes (osd → island / osd window)
    signal flash(string kind, var data)
}
