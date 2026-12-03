// [02] PLAYING, the "nowplaying" plugin (2026-12-03: was a widget of desktop/Desktop.qml). The player (music
// players before browsers; a browser only on YouTube Music — setting "browsers") and its synced lyrics
// (waybar/scripts/lyrics-backend.py: .lrc, cache, LRCLIB; setting "lyrics": off = no lookups at all); in lofi mode
// the radio's title (lofi-mode.sh title). Placed by plugin.json (mockup px 64, 500). `halo` is the desktop's:
// s(), shown, lofi (lofi mode is on), lofiStream (it plays its stream).
// Motion: lyrics glide .7 s; the position is read at 10 Hz only while lyrics are on screen.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import "../../common"

Item {
    id: np
    property var halo
    readonly property var cfg: halo ? halo.cfg : ({})
    function px(v) { return halo ? halo.s(v) : v }
    readonly property bool shown: !!halo && halo.shown
    readonly property bool lofiOn: !!halo && halo.lofi
    width: px(470); height: px(320)
    visible: music || (lofiOn && lofiTitle !== "")
    readonly property bool lofiOnly: !music

    // ---------- player + lyrics ----------
    readonly property var browserRe: /firefox|zen|chrom|brave|vivaldi|opera|plasma-browser|edge/i
    function isBrowser(p) { return browserRe.test(p.identity + " " + p.dbusName + " " + p.desktopEntry) }
    function rank(p) { return (isBrowser(p) ? 0 : 2) + (p.isPlaying ? 1 : 0) }
    readonly property var player: {
        let best = null
        for (const p of Mpris.players.values) if (!best || rank(p) > rank(best)) best = p
        return best
    }
    readonly property bool playing: player !== null && player.isPlaying
    // a browser counts only on YouTube Music: a video is not a song
    readonly property bool allowed: player !== null && player.trackTitle !== ""
        && (!isBrowser(player) || (cfg.browsers !== false && /music\.youtube\.com/.test(String(player.metadata["xesam:url"] || ""))))
    readonly property bool music: playing && allowed
    property var lyrics: []
    readonly property string trackKey: player ? player.trackArtist + "\n" + player.trackTitle : ""
    onTrackKeyChanged: { lyrics = []; lyricsWait.restart() }
    readonly property bool wantLyrics: cfg.lyrics !== false
    onWantLyricsChanged: { lyrics = []; lyricsWait.restart() }
    Component.onCompleted: lyricsWait.restart()
    Timer { id: lyricsWait; interval: 400; onTriggered: np.fetchLyrics() }
    function fetchLyrics() {
        if (!allowed || !wantLyrics) return
        if (lyricsProc.running) { lyricsProc.again = true; return }
        lyricsProc.key = trackKey
        lyricsProc.command = ["python3", Sys.scripts + "/lyrics-backend.py", player.trackTitle, player.trackArtist,
                              player.trackAlbum || "", String(player.length > 0 ? player.length : 0),
                              String(player.metadata["xesam:url"] || "")]
        lyricsProc.running = true
    }
    Proc { part: "nowplaying";
        id: lyricsProc
        property string key
        property bool again: false
        stdout: StdioCollector { onStreamFinished: { try { if (lyricsProc.key === np.trackKey && np.wantLyrics) np.lyrics = JSON.parse(text).lines || [] } catch (e) { lyricsProc.bad(e, text) } } }
        onExited: if (again) { again = false; np.fetchLyrics() }
    }
    property real pos: 0
    Timer {   // 10 Hz position only while lyrics are on screen; the text changes once a line
        running: np.shown && np.music && np.lyrics.length > 0
        interval: 100; repeat: true; triggeredOnStart: true
        onTriggered: { np.player.positionChanged(); np.pos = np.player.position }
    }
    readonly property int line: {
        let i = -1
        for (let k = 0; k < lyrics.length && lyrics[k].t <= pos + 0.15; k++) i = k
        return i
    }

    // ---------- lofi radio title ----------
    property string lofiTitle: ""
    Proc { part: "nowplaying"; id: lofiTitleProc; command: [Sys.scripts + "/lofi-mode.sh", "title"]; stdout: StdioCollector { onStreamFinished: np.lofiTitle = text.trim() } }
    Timer {
        interval: 15000; repeat: true; triggeredOnStart: true
        running: np.shown && np.lofiOn && !!np.halo && np.halo.lofiStream
        onTriggered: if (!lofiTitleProc.running) lofiTitleProc.running = true
    }

    // ================= the widget =================
    Label {
        id: pl
        size: 10.5 * (np.halo ? np.halo.u : 1) / Theme.scale
        text: np.lofiOnly ? "[02] LOFI · RADIO" : "[02] PLAYING" + (np.lyrics.length ? " · SYNCED LYRICS" : "")
    }
    Row {
        id: track
        anchors { top: pl.bottom; topMargin: np.px(12) }
        spacing: np.px(14)
        Orb {
            anchors.verticalCenter: parent.verticalCenter
            size: np.px(44); glowReach: 0.5; glowStrength: 0.6
            variant: np.lofiOn ? "warm" : "peri"
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            Text {
                width: Math.min(implicitWidth, np.px(400)); elide: Text.ElideRight
                text: np.lofiOnly ? np.lofiTitle : np.player ? np.player.trackTitle : ""
                font.family: Theme.serif; font.pixelSize: np.px(28); color: Theme.glow
            }
            Text {
                topPadding: np.px(4)
                text: np.lofiOnly ? "lofi mode · stream" : np.player ? [np.player.trackArtist, (np.player.identity || "").toLowerCase()].filter(x => x).join(" · ") : ""
                font.family: Theme.mono; font.pixelSize: np.px(11); color: Theme.muted
            }
        }
    }
    // lyrics: 40 px lines, the current one big and white; the column glides (.7 s)
    Item {
        visible: !np.lofiOnly && np.lyrics.length > 0
        anchors { top: track.bottom; topMargin: np.px(18) }
        width: parent.width; height: np.px(176)
        clip: true
        Column {
            y: np.px(40) - Math.max(0, np.line) * np.px(40)
            Behavior on y { NumberAnimation { duration: 700; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter } }
            Repeater {
                model: np.lyrics
                Text {
                    required property var modelData
                    required property int index
                    readonly property int d: index - Math.max(0, np.line)
                    width: np.width; height: np.px(40)
                    // out of the window: opacity 0, never visible:false — a Column gives no slot to invisible
                    // children, so every line passed collapsed and the whole column rose twice as fast as y moved
                    // it (2026-11-27: no lyrics left by mid-song)
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    text: modelData.text || "♪"
                    font.family: Theme.display; font.weight: d === 0 ? Font.Bold : Font.Medium
                    // the size as its own property: tracking read font.pixelSize from the same font group, which
                    // Qt counts as a binding loop (2026-11-26, warned on every line change)
                    readonly property real px: np.px(d === 0 ? 26 : 19)
                    font.pixelSize: px
                    font.letterSpacing: Theme.tracking(-0.02, px)
                    color: d === 0 ? (Theme.light ? Theme.glow : Theme.white) : Theme.glow
                    // the mockup's mask: fade at the top and the bottom of the window
                    opacity: d < -2 || d > 5 ? 0 : d === 0 ? 1 : d < 0 ? (d === -1 ? 0.3 : 0.08) : d <= 2 ? 0.55 : Math.max(0, 0.55 - 0.18 * (d - 2))
                    Behavior on opacity { NumberAnimation { duration: 500 } }
                }
            }
        }
    }
}
