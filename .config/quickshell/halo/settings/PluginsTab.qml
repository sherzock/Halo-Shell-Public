// PluginsTab (2026-12-03, split out of Settings.qml): the logic of Settings → Plugins — the rows of both columns
// (plugCols), the switches, install / uninstall through tools/plugins.py. Settings.qml draws them like any rows.
// `s` is the Settings part (get / set / ask / toast / reloadCfg).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../common"

Scope {
    id: root
    required property var s
    // installed ones on / off, HALO's not installed, broken folders
    // On / off = settings plugins.off (+ plugins.py sync: Hyprland's keys and rules follow); install / uninstall
    // run plugins.py (a link to halo/plugins/ID; uninstalling forgets its settings and its place in the bar).
    // Del on an installed one uninstalls it (asks); your own plugins aren't deleted from here.
    function plugOn(id) { return (root.s.get("plugins.off") || []).indexOf(id) < 0 }
    function flipPlug(id) {
        const off = (root.s.get("plugins.off") || []).filter(x => x !== id)
        root.s.set("plugins.off", plugOn(id) ? off.concat([id]) : off)
        plugSyncT.restart()
    }
    Timer { id: plugSyncT; interval: 400; onTriggered: root.plugRun(["sync"], "") }
    Proc {
        id: plugP
        part: "settings"
        property string done: ""
        onExited: (code) => { root.s.reloadCfg(); Plugins.rescan(); if (plugP.done) root.s.toast = code === 0 ? plugP.done : "that didn't work · halo plugin list" }
    }
    function plugRun(args, done) {
        if (plugP.running) return
        plugP.done = done
        plugP.command = ["python3", Sys.tools + "/plugins.py"].concat(args)
        plugP.running = true
    }
    function plugParts(p) { return ["bar", "desktop", "panel", "app"].filter(k => !!p[k]).join(" + ") }
    function plugCols() {
        const inst = Plugins.list.length ? Plugins.list.map(p => ({ w: "toggle", id: "plug:" + p.id, plug: p.id, bundled: p.bundled,
                label: p.name, note: plugParts(p) + (p.description ? " · " + p.description : "")
                    // what it needs and isn't there (plugin.json "needs", 2026-12-03): cava, git, /dev/uinput…
                    + (p.missing && p.missing.length ? " · needs " + p.missing.map(x => x.split(" ")[0]).join(", ") : ""),
                val: () => root.plugOn(p.id), flip: () => root.flipPlug(p.id) }))
            : [{ w: "info", id: "noplug", label: "None installed", value: () => "install one on the right" }]
        const avail = Plugins.available.map(a => ({ w: "button", id: "avail:" + a.id, label: a.name, btn: "install",
                act: () => root.plugRun(["install", a.id], a.name + " installed") }))
        const tools = { label: "YOUR OWN", rows: [
            { w: "info", id: "plugdir", label: "Folder", value: () => "~/.config/halo/plugins" },
            { w: "button", id: "plugopen", label: "Open the folder", btn: "open", act: () => { Quickshell.execDetached(["sh", "-c", "mkdir -p \"$HOME/.config/halo/plugins\" && xdg-open \"$HOME/.config/halo/plugins\""]) } },
            { w: "button", id: "plugscan", label: "Look again", btn: "rescan", act: () => root.plugRun(["sync"], "plugins read again") },
            { w: "info", id: "plugnew", label: "Start one", value: () => "halo plugin new NAME" } ] }
        const broken = Plugins.bad.length ? [{ label: "NOT LOADED", rows: Plugins.bad.map(b => ({ w: "info", id: "bad:" + b.id, label: b.id, value: () => b.error })) }] : []
        // the settings of every enabled plugin, one group each, in the second column (2026-12-03, the user's call:
        // all in this tab, not a section per plugin); off or uninstalled, its group and keys are gone
        const sets = Plugins.list.filter(p => p.enabled && p.settings.length).map(p => ({ label: p.name.toUpperCase(),
            rows: p.settings.map(st => ({ k: "plugins." + p.id + "." + st.key,
                w: st.type === "bool" ? "toggle" : st.type, label: st.label || st.key, values: st.values, labels: st.labels,
                step: st.step, fmt: st.unit ? (v => v + " " + st.unit) : undefined })) }))
        return [[{ label: "INSTALLED · DEL UNINSTALLS", rows: inst }].concat(avail.length ? [{ label: "FROM HALO", rows: avail }] : []).concat([tools]).concat(broken),
                sets.length ? sets : [{ label: "SETTINGS", rows: [{ w: "info", id: "noplugset", label: "No settings", value: () => "the plugins that are on have none" }] }]]
    }
    function uninstallPlug(r) {
        if (!r.bundled) { root.s.toast = "your own plugin: delete its folder to remove it"; return }
        root.s.ask("Uninstall " + r.label + "? Its settings go with it; you can install it again.", () => root.plugRun(["uninstall", r.plug], r.label + " uninstalled"))
    }

}
