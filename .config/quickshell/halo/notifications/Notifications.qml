// Notifications (2026-11-24): HALO notification server, popups and centre. Part of the HALO shell;
// notifications/shell.qml runs it alone. Behaviour ported from the old notifications/Notifications.qml,
// look from mockup 02 (cards top-right, 22 px from the edge, 360 px, 10 px apart, overshoot lines).
//
// Kept from the old rice:
//   - org.freedesktop.Notifications server: actions, inline reply, images, body markup, hint
//     x-canonical-private-synchronous (replaces the previous one of the same app + value)
//   - popups: 4 s, low 3 s (settings.json notifications.timeout / timeout_low; 10 / 5 until 2026-11-25, 6 / 4
//     until 2026-12-03, shortened at the user's request; an app can ask for less, not more), critical until
//     closed; the □× on each card closes it (a popup goes to the centre, in the centre it's dismissed);
//     hover (or typing a reply) pauses the drain; click = default action
//   - do not disturb (~/.local/state/hypr-notifications/dnd, shared with the old rice), quiet hours
//     (notifications.quiet {enabled, from, to}) and fullscreen (notifications.dnd_fullscreen): only
//     critical ones pop up; the rest go to the centre ("N held")
//   - per-app rules notifications.apps { "App": "quiet" | "mute" }; sounds (not for low, suppress-sound,
//     or chat/music apps that make their own)
//   - private mode while the screen is shared (privacy-watch.py → setPrivate): "New notification" only
//   - reply to the latest message (SUPER⇧N → IPC reply): the card grabs the keyboard, Enter sends,
//     Esc cancels; "sent ✓" for a moment
//   - every app that sends one is named in ~/.local/state/hypr-notifications/apps.json (2026-12-02): Settings →
//     Notifications → APPS lists them for their mode, also once the history is cleared or for muted apps
//   - history in ~/.local/state/hypr-notifications/history.json (archived = no actions) and the state
//     file $XDG_RUNTIME_DIR/hypr-notifications.json for old scripts
// Later (2026-12-11, the user): every card has "later" → 10 min · 1 hour · tomorrow (09:00); the notification
//   leaves and comes back then, sent again with notify-send (so it pops up, sounds and lands in the history like
//   new; its buttons don't survive: the app that made them has moved on). Kept in
//   ~/.local/state/hypr-notifications/snoozed.json, so a restart or a reboot doesn't lose them; what fell due
//   while the shell was off comes back at its start. Centre: L, then 1 / 2 / 3 (Esc cancels).
// Back from silence (2026-12-11): when do not disturb, quiet hours or fullscreen end with notifications held,
//   one card sums them up ("while on do not disturb · 3 Discord · 1 Calendar", open → the centre) instead of nothing.
//   Not after fullscreen (2026-12-18, the user found it annoying: it came every time a game or video was left);
//   what came meanwhile is in the centre and in the bar's count.
// Centre (not mocked; same language): a panel under the bar, grouped by app, keyboard first —
//   ↑/↓ select · Enter open · L later · Del dismiss · ⇧Del clear all (undo 5 s) · / search · D DND · Esc close.
// IPC target "notif" keeps the old names: toggleCenter closeCenter toggleDnd setDndOn isDnd setPrivate
// clear reply setOffset.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Notifications
import Quickshell.Hyprland
import "../common"

Scope {
    id: root

    // ================= state =================
    readonly property string stateDir: Sys.home + "/.local/state/hypr-notifications"
    readonly property var ncfg: Sys.cfg("notifications")
    property bool dnd: dndFile.text().trim() === "1"
    property bool centerOpen: false
    // on the monitor with focus (2026-11-26): popups follow it, the centre stays where it opened
    property var centerScr: Quickshell.screens[0]
    Connections { target: root; function onCenterOpenChanged() { if (root.centerOpen) root.centerScr = Sys.focusedScreen } }
    property bool privateMode: false
    property int offset: 0
    // corner (2026-11-30, settings notifications.corner): the popups and the centre sit on that side and
    // slide in from it; the overshoot room stays on the screen-edge side
    readonly property string corner: ["top-left", "top-right", "bottom-left", "bottom-right"].indexOf(Sys.cfg("notifications").corner) >= 0
                                     ? Sys.cfg("notifications").corner : "top-right"
    readonly property bool onLeft: corner.endsWith("left")
    readonly property bool onBottom: corner.startsWith("bottom")
    readonly property real side: onLeft ? -1 : 1   // the direction cards come from and leave to
    property int replyTo: -1
    property var arrived: ({})
    property int held: 0
    property real now: Date.now()   // real: ms since 1970 overflow an int
    Timer { interval: 30000; running: true; repeat: true; onTriggered: root.now = Date.now() }

    readonly property var list: server.trackedNotifications.values
    property var archived: []
    readonly property var all: demo ? demoItems : archived.concat(list)
    // demo (2026-11-25, README captures — tools/readme-shots.sh / readme-video.sh): sample notifications
    // instead of the real ones, so no one's messages end up in public screenshots. Nothing of it is saved
    // to the history; IPC notif demo(true|false) and demoPop(i) (shows sample i as a popup).
    property bool demo: false
    property var demoItems: []
    function mkDemo() {
        const now = Date.now()
        const s = [
            ["Spotify", "spotify", "Now playing", "Boards of Canada — Roygbiv", 2],
            ["Calendar", "x-office-calendar", "Concert at 21:00", "Sala Apolo · in 2 hours", 6],
            ["Telegram", "org.telegram.desktop", "Ana", "are we still on for tonight?", 9],
            ["Screenshot", "applets-screenshooter", "Screenshot copied", "2048 × 1280 · saved to ~/Pictures/Screenshots", 14],
            ["Vesktop", "vesktop", "#dotfiles", "that eclipse lock screen is so clean", 25],
            ["HALO", "preferences-desktop-theme", "Theme applied", "light · accent from the wallpaper", 41],
            ["Battery", "battery-caution", "Battery at 20 %", "plug in soon · power saver is on", 63]
        ]
        const items = s.map((e, i) => ({ id: 990000 + i, appName: e[0], summary: e[2], body: e[3], image: "", appIcon: e[1],
                                         urgency: 1, actions: [], hints: {}, archivedAt: now - e[4] * 60000,
                                         hasInlineReply: false, dismiss: () => {} }))
        const a = Object.assign({}, arrived)
        for (const n of items) a[n.id] = n.archivedAt
        arrived = a
        demoItems = items.slice().reverse()   // `all` is oldest first
    }
    function setDemo(on) { if (on) mkDemo(); else { demoItems = []; popups.clear() } demo = on; now = Date.now() }
    property var pendingClear: []

    FileView { id: dndFile; path: root.stateDir + "/dnd"; printErrors: false; blockLoading: true }
    FileView { id: seenFile; path: root.stateDir + "/apps.json"; blockLoading: true; watchChanges: true; onFileChanged: reload(); printErrors: false }   // settings forgets names
    function noteApp(name) {
        if (!name || root.demo) return
        let names = []
        try { names = JSON.parse(seenFile.text() || "{}").names || [] } catch (e) {}
        if (names.indexOf(name) >= 0) return
        Quickshell.execDetached(["mkdir", "-p", root.stateDir])
        seenFile.setText(JSON.stringify({ names: names.concat([name]).slice(-200) }) + "\n")
    }
    FileView { id: histFile; path: root.stateDir + "/history.json"; blockLoading: true; printErrors: false }
    FileView { id: stateOut; path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/hypr-notifications.json"; printErrors: false }

    // quiet hours / fullscreen
    property bool quietNow: false
    function checkQuiet() {
        const q = ncfg.quiet || {}
        if (!q.enabled) { quietNow = false; return }
        const h = new Date().getHours(), from = q.from === undefined ? 23 : q.from, to = q.to === undefined ? 8 : q.to
        quietNow = from === to ? false : from < to ? (h >= from && h < to) : (h >= from || h < to)
    }
    onNcfgChanged: checkQuiet()
    Timer { interval: 30000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.checkQuiet() }
    readonly property bool fsNow: ncfg.dnd_fullscreen !== false && !!Hyprland.focusedWorkspace && Hyprland.focusedWorkspace.hasFullscreen
    readonly property string autoWhy: quietNow ? "quiet hours" : fsNow ? "fullscreen" : ""
    readonly property bool silenced: dnd || autoWhy !== ""
    property var heldApps: ({})        // app → count, for the summary when the silence ends
    property string lastWhy: ""
    onSilencedChanged: {
        if (silenced) return
        if (held > 0 && !centerOpen && lastWhy !== "fullscreen") {
            const parts = Object.keys(heldApps).sort((a, b) => heldApps[b] - heldApps[a]).map(a => heldApps[a] + " " + a)
            backToast.show("while " + (lastWhy === "fullscreen" ? "in fullscreen" : lastWhy === "quiet hours" ? "in quiet hours" : "on do not disturb")
                           + " · " + parts.slice(0, 3).join(" · ") + (parts.length > 3 ? " · +" + (parts.length - 3) : ""), "open", 9000)
        }
        held = 0; heldApps = {}
    }

    // ---- later (snooze) ----
    property int snoozeFor: -1         // the card showing its 10 min · 1 hour · tomorrow choice
    property var snoozed: []           // [{app, summary, body, icon, image, urgency, at}]
    FileView { id: snoozeFile; path: root.stateDir + "/snoozed.json"; blockLoading: true; printErrors: false }
    function loadSnoozed() { try { snoozed = JSON.parse(snoozeFile.text() || "[]") } catch (e) { snoozed = [] } }
    function saveSnoozed() {
        Quickshell.execDetached(["mkdir", "-p", root.stateDir])
        snoozeFile.setText(JSON.stringify(snoozed) + "\n")
    }
    function snooze(n, what) {
        snoozeFor = -1
        if (!n) return
        const at = new Date()
        if (what === "tomorrow") { at.setDate(at.getDate() + 1); at.setHours(9, 0, 0, 0) }
        else at.setTime(at.getTime() + what * 60000)
        if (!demo) {
            const img = /^(\/|file:\/\/)/.test(n.image || "") ? String(n.image).replace(/^file:\/\//, "") : ""
            snoozed = snoozed.concat([{ app: n.appName || "", summary: n.summary || "", body: n.body || "", icon: n.appIcon || "",
                                        image: img, urgency: Number(n.urgency), at: at.getTime() }])
            saveSnoozed()
        }
        popups.drop(n.id)
        if (centerOpen) leaveCentre(n); else n.dismiss()
        Sys.sound("close")
    }

    // ---- the inbox's motion (2026-12-16, the motion review) ----
    // `flat` is a JS array, so every change (a dismiss, a key in the search) rebuilt every card and each one
    // faded in again: the whole inbox blinked, and the dismissed card vanished in a frame. Now a card fades in
    // only the first time it shows in this opening (`seen`), and a dismissed one slides out and folds its gap
    // (the popups' exit) before it really goes; the timer covers a card rebuilt meanwhile.
    property var seen: ({})
    property var leavingIds: []
    function leaveCentre(n) {
        if (!n) return
        if (Sys.still) { n.dismiss(); return }
        if (!leavingIds.includes(n.id)) leavingIds = leavingIds.concat([n.id])
        leaveT.restart()
    }
    Timer {
        id: leaveT
        interval: 600
        onTriggered: {
            const ids = root.leavingIds
            root.leavingIds = []
            for (const n of root.list.slice()) if (ids.includes(n.id)) n.dismiss()
        }
    }
    function wakeSnoozed() {
        const t = Date.now(), due = snoozed.filter(x => x.at <= t)
        if (!due.length) return
        snoozed = snoozed.filter(x => x.at > t)
        saveSnoozed()
        for (const x of due) {
            const args = ["notify-send", "-a", x.app || "Later", "-u", x.urgency === 0 ? "low" : x.urgency === 2 ? "critical" : "normal"]
            if (x.icon) args.push("-i", x.icon)
            if (x.image) args.push("-h", "string:image-path:" + x.image)
            Quickshell.execDetached(args.concat(["--", x.summary || x.app || "Later", x.body || ""]))
        }
    }
    Timer { interval: 20000; running: root.snoozed.length > 0; repeat: true; triggeredOnStart: true; onTriggered: root.wakeSnoozed() }
    readonly property string snoozeNext: {
        if (!snoozed.length) return ""
        const t = Math.min.apply(null, snoozed.map(x => x.at)), d = new Date(t)
        return snoozed.length + " later · next " + (d.toDateString() === new Date(now).toDateString() ? Sys.hm(d) : "tomorrow " + Sys.hm(d))
    }

    function setDnd(on) {
        dnd = on
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && echo "$2" > "$1/dnd"', "sh", stateDir, on ? "1" : "0"])
        if (on) popups.clear()
    }

    // publish: Shared (bar) + the runtime file (old scripts)
    readonly property int visibleCount: all.length - pendingClear.length
    function publish() {
        Shared.notifCount = visibleCount
        Shared.dnd = dnd
        Shared.autoQuiet = autoWhy
        Shared.held = held
        if (String(stateOut.path) !== "") stateOut.setText(JSON.stringify({ count: visibleCount, dnd: dnd, auto: autoWhy, held: held }) + "\n")
    }
    onVisibleCountChanged: publish()
    onDndChanged: { publish(); if (dnd) lastWhy = "do not disturb" }
    onAutoWhyChanged: { publish(); if (autoWhy !== "") lastWhy = autoWhy }
    onHeldChanged: publish()
    onListChanged: saveTimer.restart()
    Component.onCompleted: { Shared.notifServing = true; loadHistory(); loadSnoozed(); Qt.callLater(publish) }
    Component.onDestruction: Shared.notifServing = false

    // ---- history ----
    function mkArchived(e, i) {
        const id = "a" + i + "-" + e.time
        return { id: id, appName: e.appName || "", summary: e.summary || "", body: e.body || "", image: e.image || "",
                 appIcon: e.appIcon || "", urgency: e.urgency || 1, actions: [], hints: {}, archivedAt: e.time,
                 hasInlineReply: false, dismiss: () => root.dropArchived(id) }
    }
    function loadHistory() {
        let h = []
        try { h = JSON.parse(histFile.text()).items || [] } catch (e) { Sys.unreadable("notifications", histFile.path, histFile.text(), e) }
        const arr = h.map((e, i) => mkArchived(e, i))
        const a = Object.assign({}, arrived)
        for (const n of arr) a[n.id] = n.archivedAt
        arrived = a
        archived = arr
    }
    function dropArchived(id) { archived = archived.filter(n => n.id !== id); saveTimer.restart() }
    Timer { id: saveTimer; interval: 1000; onTriggered: root.saveHistory() }
    function saveHistory() {
        if (demo) return   // never write the samples into the history
        const keepImg = (p) => /^(\/|file:\/\/)/.test(p || "") ? p : ""
        const items = root.all.filter(n => !root.pendingClear.includes(n.id)).slice(-100).map(n => ({
            appName: n.appName, summary: n.summary, body: n.body, image: keepImg(n.image), appIcon: n.appIcon || "",
            urgency: Number(n.urgency), time: root.arrived[n.id] || Date.now() }))
        Quickshell.execDetached(["mkdir", "-p", root.stateDir])
        histFile.setText(JSON.stringify({ items: items }) + "\n")
    }

    // ---- clearing (soft = undoable for 5 s) ----
    function softClear(items) {
        if (!items.length) return
        commitClear()
        pendingClear = items.map(n => n.id)
        popups.clear()
        toast.show("cleared " + items.length + (items.length === 1 ? " notification." : " notifications."), "undo", 5000)
    }
    function commitClear() {
        const ids = pendingClear
        if (!ids.length) return
        pendingClear = []
        for (const n of root.list.slice()) if (ids.includes(n.id)) n.dismiss()
        archived = archived.filter(n => !ids.includes(n.id))
        saveTimer.restart()
    }
    function clearAll() {
        for (const n of root.list.slice()) n.dismiss()
        archived = []
        pendingClear = []
        saveTimer.restart()
        popups.clear()
    }

    function ago(id) {
        const t = arrived[id]
        if (!t) return ""
        const m = Math.floor((now - t) / 60000)
        return m < 1 ? "now" : m < 60 ? m + " min" : m < 1440 ? Qt.formatTime(new Date(t), "h:mm") : Qt.formatDate(new Date(t), "MMM d")
    }
    // 2026-12-03 (they stayed too long): an app's own expire time (seconds in Quickshell) can only make it
    // shorter than the setting, never longer; the defaults went 6 / 4 → 4 / 3 s
    function timeoutFor(n) {
        if (n.urgency === NotificationUrgency.Critical) return 0
        const mine = (n.urgency === NotificationUrgency.Low ? ncfg.timeout_low || 3 : ncfg.timeout || 4) * 1000
        return n.expireTimeout > 0 ? Math.min(mine, n.expireTimeout * 1000) : mine
    }
    function closePopup(id) { popups.drop(id) }
    function quickReply() {
        if (privateMode) return
        const n = list.slice().reverse().find(x => x.hasInlineReply === true)
        if (!n) return
        centerOpen = false
        popups.show(n)
        replyTo = n.id
    }
    Timer { running: root.replyTo >= 0; interval: 120000; onTriggered: root.replyTo = -1 }   // never stuck

    IpcHandler {
        target: "notif"
        function toggleCenter(): void { root.centerOpen = !root.centerOpen }
        function closeCenter(): void { root.centerOpen = false }
        function toggleDnd(): void { root.setDnd(!root.dnd) }
        function setDndOn(on: bool): void { root.setDnd(on) }
        function isDnd(): bool { return root.dnd }
        function setPrivate(on: bool): void { root.privateMode = on }
        function clear(): void { root.clearAll() }
        function setOffset(px: int): void { root.offset = px }
        function reply(): void { root.quickReply() }
        function reloadTheme(): void {}
        function demo(on: bool): void { root.setDemo(on) }
        function demoPop(i: int): void { const n = root.demoItems[root.demoItems.length - 1 - i]; if (root.demo && n) popups.show(n) }
    }
    Connections {
        target: Shared
        function onNotifRequest(what) {
            if (what === "toggleDnd") root.setDnd(!root.dnd)
            else if (what === "toggleCenter") root.centerOpen = !root.centerOpen
            else if (what === "reply") root.quickReply()
        }
    }

    // ================= server =================
    NotificationServer {
        id: server
        keepOnReload: false
        persistenceSupported: true
        bodySupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        actionsSupported: true
        inlineReplySupported: true
        imageSupported: true
        extraHints: ["x-canonical-private-synchronous"]
        onNotification: (n) => {
            const sync = n.hints["x-canonical-private-synchronous"]
            if (sync !== undefined)
                for (const o of root.list.slice())
                    if (o !== n && o.appName === n.appName && o.hints["x-canonical-private-synchronous"] === sync) { popups.drop(o.id); o.dismiss() }
            root.noteApp(n.appName || "Other")
            const rule = (root.ncfg.apps || {})[n.appName || "Other"] || "normal"
            const critical = n.urgency === NotificationUrgency.Critical
            if (rule === "mute" && !critical) { n.dismiss(); return }
            n.tracked = true
            const a = Object.assign({}, root.arrived); a[n.id] = Date.now(); root.arrived = a
            root.now = Date.now()
            if (rule === "quiet" && !critical) return
            if (root.silenced && !critical) {
                root.held++
                const h = Object.assign({}, root.heldApps), k = n.appName || "Other"; h[k] = (h[k] || 0) + 1; root.heldApps = h
                return
            }
            popups.show(n)
            if (n.hints["suppress-sound"]) {}
            else if (critical) Sys.sound("critical")
            else if (n.urgency !== NotificationUrgency.Low && !/telegram|discord|vesktop|spotify|ncspot|signal|whatsapp/i.test(n.appName + " " + n.desktopEntry))
                Sys.sound("notify")
        }
    }

    // visible popups (ids, newest first, at most 3 — older ones stay in the centre)
    ListModel {
        id: popups
        function indexOf(id) { for (let i = 0; i < count; i++) if (get(i).nid === id) return i; return -1 }
        function show(n) {
            const i = indexOf(n.id)
            if (i >= 0) remove(i)
            insert(0, { nid: n.id, leaving: false })
            while (count > 3) remove(count - 1)
            if (n.closed) n.closed.connect(() => drop(n.id))   // demo samples are plain objects
        }
        // drop = the card plays its exit (slides out, then its gap closes) and calls gone() → removed
        function drop(id) { const i = indexOf(id); if (i >= 0) setProperty(i, "leaving", true) }
        function gone(id) { const i = indexOf(id); if (i >= 0) remove(i) }
    }
    function find(id) { return root.list.find(n => n.id === id) || (root.demo ? root.demoItems.find(n => n.id === id) || null : null) }

    // ================= card =================
    component Card: Item {
        id: card
        required property var notif
        property bool popup: false
        property bool selected: false
        property bool sent: false
        readonly property bool critical: !!notif && notif.urgency === NotificationUrgency.Critical
        readonly property bool masked: root.privateMode && popup
        readonly property bool replying: popup && !!notif && root.replyTo === notif.id
        readonly property bool choosing: !!notif && root.snoozeFor === notif.id
        readonly property bool paused: hover.hovered || replying || sent || choosing || reply.input.activeFocus
        readonly property var defaultAction: notif && notif.actions ? notif.actions.find(a => a.identifier === "default") || null : null
        readonly property var buttons: notif && notif.actions ? notif.actions.filter(a => a.identifier !== "default").slice(0, 3) : []
        // the icon (2026-11-25): a closing notification clears its image before its card has slid out, so
        // the card keeps the last one it showed (lastImg) and draws that while leaving or emptied
        readonly property string liveImg: !notif ? "" : notif.image || (notif.appIcon ? Quickshell.iconPath(notif.appIcon, true) : "")
        property string lastImg: ""
        onLiveImgChanged: if (liveImg !== "" && !out) lastImg = liveImg
        readonly property string img: masked ? "" : (out || !notif || liveImg === "") ? (lastImg || snap.img) : liveImg
        // what the card shows, kept: a closed notification's object goes away while its card is still
        // sliding out (2026-11-25), so the exit draws from this copy instead of going blank
        property var snap: ({ app: "", summary: "", body: "", img: "" })
        function keep() { if (notif) snap = { app: notif.appName || "", summary: notif.summary || "", body: notif.body || "", img: img } }
        onNotifChanged: keep()
        property real remaining: 1
        signal hidden()
        width: parent ? parent.width : Theme.s(Theme.notifWidth)
        implicitHeight: col.implicitHeight + Theme.s(22) + drain.height

        onReplyingChanged: if (replying) reply.input.forceActiveFocus()
        Timer {   // focus can be lost while the compositor hands the keyboard over: retry until we have it
            interval: 60; repeat: true; running: card.replying && !reply.input.activeFocus
            onTriggered: reply.input.forceActiveFocus()
        }
        Component.onDestruction: if (popup && notif && root.replyTo === notif.id) root.replyTo = -1

        // drain at 30 fps (linear); pauses on hover / reply
        readonly property int timeout: popup && notif ? root.timeoutFor(notif) : 0
        Timer {
            id: drainTick
            interval: 33; repeat: true
            running: card.popup && card.timeout > 0 && !card.paused && card.remaining > 0
            property real last: Date.now()
            onRunningChanged: last = Date.now()
            onTriggered: {
                const n = Date.now()
                card.remaining = Math.max(0, card.remaining - (n - last) / card.timeout)
                last = n
                if (card.remaining === 0) card.hidden()
            }
        }

        // motion (2026-11-25). In: from +56 px right and 96 %, out of a fade, with a soft settle (.55 s);
        // its gap opens as it comes (collapse 1 → 0), so the cards below glide down and the window grows
        // with them (a Column move transition restarted on every step and the window clipped them). Out (timeout, close,
        // dismiss): slides on to the right and fades, accelerating (.26 s), then its gap closes (.3 s) so
        // the others glide up — no more vanishing in one frame. The centre's cards just fade in.
        property bool out: false              // set by the popup stack (its model's "leaving" role)
        signal gone()
        property real collapse: popup ? 1 : 0
        readonly property real full: implicitHeight   // its height when fully open: the popup window sizes by this
        height: implicitHeight * (1 - collapse)
        clip: collapse > 0
        opacity: 0
        transform: [
            Translate { id: shift; x: card.popup ? root.side * Theme.s(56) : 0 },
            Scale { id: zoom; origin.x: root.onLeft ? 0 : card.width; origin.y: 0; xScale: card.popup ? 0.96 : 1; yScale: xScale }
        ]
        Component.onCompleted: {
            if (liveImg !== "") lastImg = liveImg
            if (!popup && notif && root.seen[notif.id]) { collapse = 0; opacity = 1; return }   // rebuilt, not new
            if (!popup && notif) root.seen[notif.id] = true
            if (Sys.still) { shift.x = 0; zoom.xScale = 1 }   // reduce motion: it only fades and opens its gap
            enter.start()
        }
        onOutChanged: if (out) { enter.stop(); exit.start() }
        ParallelAnimation {
            id: enter
            NumberAnimation { target: card; property: "collapse"; to: 0; duration: 380; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
            NumberAnimation { target: card; property: "opacity"; to: 1; duration: 420; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
            NumberAnimation { target: shift; property: "x"; to: 0; duration: 550; easing.type: Easing.BezierSpline; easing.bezierCurve: [0.22, 1, 0.36, 1.03, 1, 1] }
            NumberAnimation { target: zoom; property: "xScale"; to: 1; duration: 550; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
        }
        SequentialAnimation {
            id: exit
            ParallelAnimation {
                NumberAnimation { target: shift; property: "x"; to: Sys.still ? 0 : root.side * Theme.s(72); duration: 260; easing.type: Easing.InCubic }
                NumberAnimation { target: card; property: "opacity"; to: 0; duration: 240; easing.type: Easing.InQuad }
            }
            NumberAnimation { target: card; property: "collapse"; to: 1; duration: 300; easing.type: Easing.BezierSpline; easing.bezierCurve: Theme.easeEnter }
            ScriptAction { script: card.gone() }
        }

        Panel {
            anchors.fill: parent
            padding: 0
            fill: card.popup ? Qt.alpha(Theme.panelFill, 0.86) : card.selected ? Theme.hover : "transparent"
            borderColor: card.critical ? Theme.alarmMid : card.selected ? Theme.lilac : card.popup ? Qt.alpha(Theme.glow, 0.42) : Theme.hairline
            overshoot: card.popup
        }
        HoverHandler { id: hover }
        TapHandler {
            onTapped: {
                if (card.defaultAction) card.defaultAction.invoke()
                if (card.popup) card.hidden()
                else if (card.defaultAction && card.notif.dismiss) card.notif.dismiss()
            }
        }
        Row {
            x: Theme.s(12); y: Theme.s(12)
            width: parent.width - Theme.s(24)
            spacing: Theme.s(12)
            // app mark: the image if there is one (square, blueprint), else an orb with the initial
            Item {
                width: Theme.s(34); height: width
                Orb {
                    visible: icon.status !== Image.Ready
                    anchors.fill: parent
                    size: parent.width; glowStrength: 0.4; glowReach: 0.25
                    variant: card.critical ? "alarm" : "peri"
                    Text {
                        anchors.centerIn: parent
                        text: (card.notif && card.notif.appName ? card.notif.appName : card.snap.app || "?").charAt(0).toUpperCase()
                        font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: Theme.t(12)
                        color: Theme.onOrb
                    }
                }
                Image {
                    id: icon
                    anchors.fill: parent
                    visible: status === Image.Ready
                    source: card.img
                    sourceSize: Qt.size(width * 2, height * 2)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    Rectangle { anchors.fill: parent; color: "transparent"; border.width: 1; border.color: Theme.hairline }
                }
            }
            Column {
                id: col
                width: parent.width - Theme.s(46)
                spacing: Theme.s(2)
                Item {
                    width: parent.width; height: head.implicitHeight
                    Label {
                        id: head
                        caps: false; size: 10; trackingEm: 0.02
                        width: parent.width - Theme.s(30); elide: Text.ElideRight
                        text: (card.notif ? card.notif.appName || "notification" : card.snap.app || "notification").toLowerCase() + " · " + (card.notif ? root.ago(card.notif.id) : "now")
                    }
                    // close (2026-12-03: was a bare 13 px "×" nobody saw): a popup only leaves the screen — it stays
                    // in the centre, like when its time runs out; in the centre it dismisses
                    Rectangle {
                        anchors.right: parent.right
                        anchors.verticalCenter: head.verticalCenter
                        width: Theme.s(22); height: width
                        color: xm.containsMouse ? Qt.alpha(Theme.peri, 0.25) : "transparent"
                        border.width: 1; border.color: Qt.alpha(Theme.glow, xm.containsMouse ? 0.7 : 0.35)
                        Text { anchors.centerIn: parent; text: "×"; font.pixelSize: Theme.t(15); color: Theme.glow }
                        MouseArea {
                            id: xm
                            anchors.fill: parent; anchors.margins: -Theme.s(4)
                            hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (card.popup && card.notif) root.closePopup(card.notif.id)
                                else if (card.notif) root.leaveCentre(card.notif)
                            }
                        }
                    }
                }
                Text {
                    width: parent.width
                    text: card.masked ? "New notification" : card.notif ? card.notif.summary || "" : card.snap.summary
                    font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: Theme.t(15)
                    color: Theme.glow
                    wrapMode: Text.Wrap; maximumLineCount: 2; elide: Text.ElideRight
                }
                Serif {
                    visible: text !== ""
                    width: parent.width
                    size: 18; lineHeight: 1.0
                    color: Theme.light ? Theme.soft : Theme.darkBright
                    text: card.masked ? "" : card.notif ? card.notif.body || "" : card.snap.body
                    textFormat: Text.StyledText
                    linkColor: Theme.lilac
                    onLinkActivated: (l) => Qt.openUrlExternally(l)
                    wrapMode: Text.Wrap; maximumLineCount: card.popup ? 4 : 6; elide: Text.ElideRight
                }
                // actions
                Flow {
                    visible: !card.masked && !card.sent && !card.replying && !card.out && !!card.notif
                    width: parent.width
                    spacing: Theme.s(6)
                    topPadding: Theme.s(8)
                    // later: the choice replaces the buttons while it's open
                    Repeater {
                        model: card.choosing ? [["10 min", 10], ["1 hour", 60], ["tomorrow", "tomorrow"]] : []
                        Btn {
                            required property var modelData
                            required property int index
                            text: (card.popup ? "" : (index + 1) + " · ") + modelData[0]
                            onClicked: root.snooze(card.notif, modelData[1])
                        }
                    }
                    Btn { visible: card.choosing; text: "cancel"; onClicked: root.snoozeFor = -1 }
                    Btn {
                        visible: !card.choosing && !!card.notif && card.notif.hasInlineReply === true
                        text: "reply · super⇧N"
                        onClicked: { root.replyTo = card.notif.id; if (!card.popup) { root.centerOpen = false; popups.show(card.notif) } }
                    }
                    Repeater {
                        model: card.choosing ? [] : card.buttons
                        Btn {
                            required property var modelData
                            text: modelData.text
                            onClicked: { modelData.invoke(); if (card.popup) card.hidden() }
                        }
                    }
                    Btn {
                        visible: !card.choosing && !!card.notif && card.notif.hasInlineReply === true
                        text: "mark read"
                        onClicked: { if (card.popup) card.notif.dismiss(); else root.leaveCentre(card.notif) }
                    }
                    Btn {
                        visible: !card.choosing
                        text: card.popup ? "later" : "later · L"
                        onClicked: root.snoozeFor = card.notif.id
                    }
                }
                Item { width: 1; height: reply.visible ? Theme.s(10) : 0 }
                Field {
                    id: reply
                    visible: card.replying && !card.sent
                    width: parent.width
                    height: visible ? Theme.s(32) : 0
                    size: 11
                    placeholder: card.notif && card.notif.inlineReplyPlaceholder ? card.notif.inlineReplyPlaceholder : "type a reply · ⏎ send"
                    border.color: Theme.lilac
                    onAccepted: (t) => {
                        if (!t.trim() || !card.notif) return
                        card.notif.sendInlineReply(t)
                        card.sent = true
                        root.replyTo = -1
                        sentTimer.start()
                    }
                    onCancelled: root.replyTo = -1
                }
                Label {
                    visible: card.sent
                    topPadding: Theme.s(8)
                    caps: false; size: 10.5; color: Theme.lilac
                    text: "sent ✓"
                }
                Timer { id: sentTimer; interval: 1400; onTriggered: { card.sent = false; card.hidden() } }
            }
        }
        // drain line: 2 px track .08, fill lilac (critical: none — it stays)
        Rectangle {
            id: drain
            visible: card.popup
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 1 }
            height: visible ? Theme.s(2) : 0
            color: Qt.alpha(Theme.glow, 0.08)
            Rectangle {
                height: parent.height
                width: parent.width * (card.timeout > 0 ? card.remaining : (card.critical ? 1 : 0))
                color: card.critical ? Theme.alarmMid : Theme.lilac
            }
        }
    }

    // ================= popups window =================
    PanelWindow {
        id: popupWin
        FitProbe { name: "notifications"; window: popupWin }   // halo fit (tools/test-screens.sh)
        screen: Sys.notifyScreen   // 2026-12-24: display.notify_on (Settings → Screens); the focused one by default
        visible: popups.count > 0 || (root.silenced && root.held > 0) || backToast.visible
        WlrLayershell.namespace: "notifications"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: root.replyTo >= 0 ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
        exclusionMode: ExclusionMode.Normal
        anchors { top: !root.onBottom; bottom: root.onBottom; right: !root.onLeft; left: root.onLeft }
        margins {
            // the card's edge a clear step past the windows' edge (2026-12-13, Sys.winEdge; was s(16) + overshoot)
            top: Sys.winEdge + Theme.s(14) - Theme.s(Theme.overshootLen) + root.offset
            bottom: Sys.winEdge + Theme.s(14) - Theme.s(Theme.overshootLen) + root.offset
            right: Theme.s(Theme.notifEdge) - Theme.s(Theme.overshootLen); left: Theme.s(Theme.notifEdge) - Theme.s(Theme.overshootLen)
        }
        implicitWidth: Theme.s(Theme.notifWidth) + 2 * Theme.s(Theme.overshootLen)
        // sized by the cards' FULL heights, not the animated ones (2026-11-25): resizing the layer surface on
        // every frame of a card's collapse made the popups stutter ("como si les costara cargar"). The window
        // jumps once to what it will need (a leaving card counts until it is gone) and the motion happens inside.
        readonly property real fullH: {
            let h = 0, n = 0
            for (const c of stack.children) {
                const ch = c.full !== undefined ? c.full : c.height
                if (!c.visible || ch <= 0) continue   // the Repeater itself, hidden cards
                h += ch
                n++
            }
            return h + Math.max(0, n - 1) * stack.spacing
        }
        implicitHeight: Math.max(1, Math.max(stack.implicitHeight, fullH) + 2 * Theme.s(Theme.overshootLen))
        color: "transparent"

        Column {
            id: stack
            x: Theme.s(Theme.overshootLen); y: Theme.s(Theme.overshootLen)
            width: Theme.s(Theme.notifWidth)
            spacing: Theme.s(Theme.notifGap)
            Repeater {
                model: popups
                Card {
                    required property int nid
                    required property bool leaving
                    notif: root.find(nid)
                    popup: true
                    visible: notif !== null || leaving
                    out: leaving
                    onHidden: popups.drop(nid)
                    onGone: popups.gone(nid)
                }
            }
            // back from silence: what came meanwhile, in one card (open → the centre)
            Toast {
                id: backToast
                width: parent.width
                onAction: root.centerOpen = true
            }
            // DND pill: "do not disturb · 2 held · critical still shows"
            Rectangle {
                visible: root.silenced && (root.held > 0 || popups.count > 0)
                anchors.right: parent.right
                width: dndTxt.implicitWidth + Theme.s(20); height: Theme.s(26)
                color: Qt.alpha(Theme.ink, 0.7)
                border.width: 1; border.color: Qt.alpha(Theme.glow, 0.35)
                Label {
                    id: dndTxt
                    anchors.centerIn: parent
                    caps: false; trackingEm: 0.02; color: Theme.glow
                    text: (root.dnd ? "do not disturb" : root.autoWhy) + (root.held ? " · " + root.held + " held" : "") + " · critical still shows"
                }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.centerOpen = true }
            }
        }
    }

    // ================= centre =================
    readonly property var flat: {
        const q = (search.text || "").trim().toLowerCase()
        const out = []
        for (const n of all.slice().reverse()) {
            if (pendingClear.includes(n.id)) continue
            if (q && !((n.appName + " " + n.summary + " " + n.body).toLowerCase().includes(q))) continue
            out.push(n)
        }
        // grouped by app, the most recent group first (order of first appearance)
        const order = []
        for (const n of out) if (!order.includes(n.appName || "Other")) order.push(n.appName || "Other")
        return order.reduce((acc, app) => acc.concat(out.filter(n => (n.appName || "Other") === app)), [])
    }
    property int sel: 0
    onFlatChanged: sel = Math.max(0, Math.min(sel, flat.length - 1))
    onCenterOpenChanged: { seen = {}; if (centerOpen) { sel = 0; held = 0; heldApps = {}; Sys.sound("open") } else { search.text = ""; snoozeFor = -1; commitClear() } }

    PanelWindow {
        id: center
        FitProbe { name: "notif-centre"; window: center }   // halo fit (tools/test-screens.sh)
        screen: root.centerScr
        // stays up while its content leaves (2026-12-16): it was the one menu that appeared and vanished in a frame
        visible: root.centerOpen || centerIn.leaving
        WlrLayershell.namespace: "notifications-menu"
        Cover { name: "notifications-menu"; on: root.centerOpen }   // the desktop steps back meanwhile (2026-12-16)
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        exclusionMode: ExclusionMode.Normal
        anchors { top: true; bottom: true; right: !root.onLeft; left: root.onLeft }
        margins {
            // 2026-12-13: the panel's edge was s(4) + overshoot ≈ the windows' edge — they lined up as it opened;
            // now a clear step past it (Sys.winEdge), like the hub and the popups
            top: root.onBottom ? Theme.s(64) : Sys.winEdge + Theme.s(14) - Theme.s(Theme.overshootLen)
            bottom: root.onBottom ? Sys.winEdge + Theme.s(14) - Theme.s(Theme.overshootLen) : Theme.s(64)
            right: Theme.s(Theme.notifEdge) - Theme.s(Theme.overshootLen); left: Theme.s(Theme.notifEdge) - Theme.s(Theme.overshootLen)
        }
        implicitWidth: Theme.s(420) + 2 * Theme.s(Theme.overshootLen)
        color: "transparent"

        Panel {
            id: cpanel
            x: Theme.s(Theme.overshootLen); y: Theme.s(Theme.overshootLen)
            width: Theme.s(420)
            height: Math.min(parent.height - 2 * Theme.s(Theme.overshootLen), body.implicitHeight + 2 * padding)
            padding: Theme.s(18)
            focus: true
            Keys.onPressed: (e) => {
                const n = root.flat[root.sel]
                if (root.snoozeFor >= 0) {   // the later choice is open: 1 / 2 / 3, anything else closes it
                    const pick = { [Qt.Key_1]: 10, [Qt.Key_2]: 60, [Qt.Key_3]: "tomorrow" }[e.key]
                    if (pick !== undefined) root.snooze(root.all.find(x => x.id === root.snoozeFor), pick)
                    else root.snoozeFor = -1
                    e.accepted = true
                    return
                }
                if (e.key === Qt.Key_Escape) { if (search.text) search.text = ""; else root.centerOpen = false }
                else if (e.key === Qt.Key_L && n) root.snoozeFor = n.id
                else if (e.key === Qt.Key_Down || e.key === Qt.Key_J) root.sel = Math.min(root.flat.length - 1, root.sel + 1)
                else if (e.key === Qt.Key_Up || e.key === Qt.Key_K) root.sel = Math.max(0, root.sel - 1)
                else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && n) {
                    const d = n.actions ? n.actions.find(a => a.identifier === "default") : null
                    if (d) { d.invoke(); n.dismiss(); root.centerOpen = false }
                }
                else if (e.key === Qt.Key_Delete && (e.modifiers & Qt.ShiftModifier)) root.softClear(root.flat)
                else if ((e.key === Qt.Key_Delete || e.key === Qt.Key_X) && n) root.leaveCentre(n)
                else if (e.key === Qt.Key_Slash) search.forceActiveFocus()
                else if (e.key === Qt.Key_D) root.setDnd(!root.dnd)
                else if (e.key === Qt.Key_R && n && n.hasInlineReply) { root.centerOpen = false; popups.show(n); root.replyTo = n.id }
                else return
                e.accepted = true
            }
            onVisibleChanged: if (visible) forceActiveFocus()

            Column {
                id: body
                width: parent.width
                spacing: Theme.s(14)
                Row {
                    width: parent.width
                    spacing: Theme.s(8)
                    Label { text: "[N] notifications · " + root.visibleCount; width: parent.width - dndChip.width - clearChip.width - 2 * parent.spacing; anchors.verticalCenter: parent.verticalCenter }
                    // clear all (2026-11-25, the user asked for a button; same as ⇧Del: undoable for 5 s)
                    Chip { id: clearChip; text: "clear all"; enabled: root.flat.length > 0; opacity: enabled ? 1 : 0.4; onClicked: root.softClear(root.flat) }
                    Chip { id: dndChip; text: root.dnd ? "dnd on" : "dnd off"; checked: root.dnd; onClicked: root.setDnd(!root.dnd) }
                }
                Display { text: root.visibleCount ? "INBOX" : "QUIET"; size: 56; trackingEm: -0.05 }
                // what is snoozed: "2 later · next 18:40" (it comes back by itself)
                Label { visible: root.snoozeNext !== ""; caps: false; size: 10.5; color: Theme.soft; text: root.snoozeNext }
                Field {
                    id: search
                    width: parent.width
                    placeholder: "/ search"
                    onCancelled: { search.text = ""; cpanel.forceActiveFocus() }
                    onAccepted: cpanel.forceActiveFocus()
                }
                Serif {
                    visible: root.flat.length === 0
                    italic: true; size: 24; color: Theme.soft
                    text: search.text ? "nothing matches." : "nothing new."
                }
                ListView {
                    id: lv
                    width: parent.width
                    height: Math.min(contentHeight, cpanel.parent.height - Theme.s(320))
                    clip: true
                    spacing: Theme.s(8)
                    model: root.flat
                    currentIndex: root.sel
                    highlightFollowsCurrentItem: false
                    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                    // a card folding its gap at the top left the view scrolled by that card once the list was rebuilt
                    // (2026-12-16): back onto the chosen one
                    onCountChanged: Qt.callLater(() => { if (count > 0) positionViewAtIndex(currentIndex, currentIndex === 0 ? ListView.Beginning : ListView.Contain) })
                    delegate: Card {
                        required property var modelData
                        required property int index
                        notif: modelData
                        out: !!modelData && root.leavingIds.includes(modelData.id)
                        selected: index === root.sel && cpanel.activeFocus
                        width: lv.width
                    }
                }
                Label {
                    caps: false; size: 10; trackingEm: 0.02
                    width: parent.width; wrapMode: Text.Wrap
                    text: "↑↓ select · ⏎ open · l later · del dismiss · ⇧del clear all · r reply · / search · d dnd · esc"
                }
            }
        }
        Enter { id: centerIn; target: cpanel; when: root.centerOpen; duration: 520; exitDuration: 240 }
        Toast {
            id: toast
            anchors { right: cpanel.right; top: cpanel.bottom; topMargin: Theme.s(10) }
            width: cpanel.width
            onAction: root.pendingClear = []
            onDismissed: root.commitClear()
        }
    }
}
