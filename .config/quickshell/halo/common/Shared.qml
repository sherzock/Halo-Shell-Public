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

    // bar
    property bool barHidden: false
    property bool barTucked: false         // auto-hide: away only for now, back as soon as a panel opens (2026-12-13)
    property bool barLoaded: false
    // where the bar sits and how far it reaches into the screen from that edge, logical px (2026-11-30: the
    // desktop widgets keep clear of a side / bottom bar)
    property string barEdge: "top"
    property real barReach: 0

    // requests for the notifications part from other parts (the bar's N.): toggleCenter | toggleDnd | reply
    signal notifRequest(string what)
    // requests for the shelf (the desktop's key hints): toggle | open | close | paste
    signal shelfRequest(string what)
    signal privacyRequest()          // hub "privacy" tab / button → the Privacy screen (its own part)
    signal settingsRequest()         // hub "Settings" button → the Settings part (2026-11-25)

    // level flashes (osd → island / osd window)
    signal flash(string kind, var data)
}
