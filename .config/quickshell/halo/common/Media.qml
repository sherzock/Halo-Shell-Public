pragma Singleton
// Media (2026-12-03): which MPRIS player HALO shows. It was copied in the bar's island, the hub's Control tab, the
// now playing plugin and the visualizer's music panel — four copies of one rule that could drift apart. The rule
// (from the old music menu): a player that is not a browser beats a browser, then one that plays beats a paused
// one; on a tie the first wins.
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

Singleton {
    readonly property var browserRe: /firefox|zen|chrom|brave|vivaldi|opera|plasma-browser|edge/i
    function isBrowser(p) { return !!p && browserRe.test(p.identity + " " + p.dbusName + " " + p.desktopEntry) }
    function rank(p) { return (isBrowser(p) ? 0 : 2) + (p.isPlaying ? 1 : 0) }
    readonly property var player: {
        let best = null
        for (const p of Mpris.players.values) if (!best || rank(p) > rank(best)) best = p
        return best
    }
    readonly property bool playing: !!player && player.isPlaying
}
