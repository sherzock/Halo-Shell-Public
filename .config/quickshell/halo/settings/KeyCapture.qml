// KeyCapture (2026-12-03, split out of Settings.qml): Settings → Keys — the editable binds (from halo-binds.json,
// written by hyprland.lua's apply_binds), their two columns (keyCols), and changing one: ⏎ waits for new keys
// (Hyprland's binds are off meanwhile: bind_capture), Esc cancels, ⌫ default, Del off; a combination in use is
// refused. `s` is the Settings part (get / set / ask / toast).
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../common"

Scope {
    id: root
    required property var s
    // written by apply_binds() in hyprland.lua: {mod, binds: [{desc, default, keys, editable}]}
    function reload() { bindsFile.reload() }
    FileView { id: bindsFile; path: Sys.run + "/halo-binds.json"; watchChanges: true; onFileChanged: reload(); printErrors: false }
    readonly property var bindsData: { try { return JSON.parse(bindsFile.text() || "{}") } catch (e) { return {} } }
    // the editable ones, grouped by the part before ":" ("Apps: Terminal" → APPS), in hyprland.lua's order
    readonly property var bindGroups: {
        const out = [], at = {}
        for (const b of (bindsData.binds || [])) {
            if (!b.editable) continue
            const i = b.desc.indexOf(":")
            const g = i > 0 ? b.desc.slice(0, i) : "Other"
            if (at[g] === undefined) { at[g] = out.length; out.push({ label: g.toUpperCase(), rows: [] }) }
            out[at[g]].rows.push({ w: "key", id: "bind:" + b.desc, desc: b.desc, label: i > 0 ? b.desc.slice(i + 1).trim() : b.desc,
                                   keys: b.keys, def: b.default })
        }
        return out
    }
    // two columns, split where the row count is closest to half (groups stay whole)
    readonly property var keyCols: {
        const head = { label: "MODIFIER", rows: [
            { k: "keys.mod", w: "seg", labels: { SUPER: "super", ALT: "alt" }, label: "Main modifier" },
            { w: "button", label: "Every keybinding", btn: "defaults…", act: () => root.s.ask("Put every keybinding back to its default?", () => root.s.set("keys.binds", {})) } ] }
        const gs = bindGroups
        if (!gs.length) return [[head, { label: "KEYBINDINGS", rows: [{ w: "info", label: "Not read yet", value: () => "Hyprland writes them at its next reload" }] }]]
        const size = g => g.rows.length + 1
        const total = gs.reduce((a, g) => a + size(g), 3)
        let best = 0, bestDiff = Infinity, n = 3
        for (let i = 0; i <= gs.length; i++) {
            const diff = Math.abs(total - 2 * n)
            if (diff < bestDiff) { bestDiff = diff; best = i }
            if (i < gs.length) n += size(gs[i])
        }
        return [[head].concat(gs.slice(0, best)), gs.slice(best)]
    }
    property string capture: ""     // the desc whose new keys we wait for
    property var hyprBinds: []      // hyprctl binds -j, for the "already in use" check
    Proc { part: "settings"; id: hbP; command: ["hyprctl", "binds", "-j"]; stdout: StdioCollector { onStreamFinished: { try { root.hyprBinds = JSON.parse(text) } catch (e) { root.hyprBinds = [] } } } }
    function startCapture(r) {
        capture = r.desc; root.s.toast = ""
        hbP.running = false; hbP.running = true
        Quickshell.execDetached(["hyprctl", "eval", "bind_capture(true)"])
    }
    function endCapture() {
        if (!capture) return
        capture = ""
        Quickshell.execDetached(["hyprctl", "eval", "bind_capture(false)"])
    }
    function setBind(desc, keysStr, def) {
        const m = JSON.parse(JSON.stringify(root.s.get("keys.binds") || {}))
        if (keysStr === null || keysStr === def) delete m[desc]; else m[desc] = keysStr
        root.s.set("keys.binds", m)
    }
    // Hyprland's name for a key. The number row by scan code (layout-proof: Shift+1 is "!" on most layouts)
    readonly property var keyNames: ({
        [Qt.Key_Return]: "RETURN", [Qt.Key_Enter]: "KP_Enter", [Qt.Key_Space]: "SPACE", [Qt.Key_Tab]: "TAB",
        [Qt.Key_Left]: "left", [Qt.Key_Right]: "right", [Qt.Key_Up]: "up", [Qt.Key_Down]: "down",
        [Qt.Key_Home]: "Home", [Qt.Key_End]: "End", [Qt.Key_PageUp]: "Prior", [Qt.Key_PageDown]: "Next",
        [Qt.Key_Insert]: "Insert", [Qt.Key_Delete]: "Delete", [Qt.Key_Backspace]: "BackSpace", [Qt.Key_Print]: "Print",
        [Qt.Key_Period]: "period", [Qt.Key_Comma]: "comma", [Qt.Key_Minus]: "minus", [Qt.Key_Plus]: "plus",
        [Qt.Key_Slash]: "slash", [Qt.Key_Semicolon]: "semicolon", [Qt.Key_Apostrophe]: "apostrophe"
    })
    function keyName(e) {
        const sc = e.nativeScanCode
        if (sc >= 10 && sc <= 19) return String((sc - 9) % 10)
        if (e.key >= Qt.Key_A && e.key <= Qt.Key_Z) return String.fromCharCode(e.key)
        if (e.key >= Qt.Key_F1 && e.key <= Qt.Key_F24) return "F" + (e.key - Qt.Key_F1 + 1)
        return keyNames[e.key] || ""
    }
    function captureKey(e) {
        const k = e.key
        if (k === Qt.Key_Escape) { endCapture(); return }
        if ([Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R, Qt.Key_Hyper_L, Qt.Key_Hyper_R].includes(k)) return
        const b = (bindsData.binds || []).find(x => x.desc === capture)
        const bare = e.modifiers === Qt.NoModifier || e.modifiers === Qt.KeypadModifier
        if (bare && k === Qt.Key_Backspace) { setBind(capture, null, b ? b.default : ""); root.s.toast = "back to the default"; endCapture(); return }
        if (bare && k === Qt.Key_Delete) { setBind(capture, "none", b ? b.default : ""); root.s.toast = "turned off"; endCapture(); return }
        const name = keyName(e)
        if (!name) { root.s.toast = "that key can't be used — try another"; return }
        const mods = [], m = e.modifiers
        let mask = 0
        if (m & Qt.MetaModifier) { mods.push("SUPER"); mask |= 64 }
        if (m & Qt.ControlModifier) { mods.push("CTRL"); mask |= 4 }
        if (m & Qt.AltModifier) { mods.push("ALT"); mask |= 8 }
        if (m & Qt.ShiftModifier) { mods.push("SHIFT"); mask |= 1 }
        // a bare letter would stop you typing it anywhere: only F-keys and Print may go without a modifier
        if (!mask && !/^(F\d+|Print)$/.test(name)) { root.s.toast = "add super, ctrl or alt"; return }
        const taken = hyprBinds.find(h => h.modmask === mask && String(h.key).toLowerCase() === name.toLowerCase() && h.description !== capture)
        if (taken) { root.s.toast = "already used by " + (taken.description || "another binding") + " — try another"; return }
        setBind(capture, mods.concat([name]).join(" + "), b ? b.default : "")
        root.s.toast = ""
        endCapture()
    }

}
