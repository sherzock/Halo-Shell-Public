// The "repo" plugin's app (2026-12-03: was halo/repo/, part of the shell tree; its key, window rule and launcher
// come from plugin.json now and go with the plugin).
// Repo (2026-11-24): the repo viewer, SUPER+K, mockup 13 / 13b (Repo.dc.html). Its own short-lived process,
// like the old one: repo.sh (next to this file) finds the repo of the focused terminal (deepest child's cwd) and runs
// `quickshell -n -p …/plugins/repo/shell.qml` with REPO_PATH. A FloatingWindow titled "Repo — NAME", so the
// existing Hyprland rule (repo-viewer: floating, large, centred) applies and repo.sh can focus it again.
// Data and every action: waybar/scripts/git-backend.py (status, graph, branches, preview, scan, do …), the
// same backend as the old viewer — no git logic here.
// Screen (mockup px; the window is the mockup's frame, 1408 × 824, so u = height / 824):
//   header: the branch huge with ↑ahead ↓behind, one plain sentence "what to do now", F fetch · P pull ·
//   ⇧P push. Left: local branches, remotes, tags, stashes. Centre: the commit graph of all branches, orb
//   nodes, the HEAD chain thick and white. Right: CHANGES (staged / changed / new, commit box with a
//   secrets scan of what is staged) or BRANCH (the merge simulation of the branch selected on the left —
//   git merge-tree, nothing is touched).
// Anything hard to undo (pull, push, merge, checkout, dropping a stash, committing past a secrets hit)
// asks first in a white bar at the bottom: ⏎ yes · esc no.
// Keys: Tab / ⇧Tab move between panes (branches · graph · changes) · ↑ ↓ pick · f fetch · p pull · ⇧P push ·
//   c the commit message (Ctrl+⏎ commits) · s stage / unstage the file · a stage all · d diff (file or
//   commit) · / search the graph · in branches: ⏎ checkout · m merge into HEAD · on a stash: ⏎ apply,
//   x drop · Esc closes whatever is open, then the window.
// Tools (2026-11-24, later the same day — what the old viewer had and this one lacked), all in the overlay
// over graph + right pane, all from the same backend:
//   diff: a line cursor; s stages (or unstages, in a staged diff) the hunk under it, or only the lines
//     picked with space; x discards (asks) · b blame of that file
//   blame (b on a file): who wrote each line; ⏎ opens that commit
//   recovery (u): the reflog, where HEAD has been; ⏎ moves the branch back there (asks, git reset --keep).
//     Ctrl+Z undoes the last thing that moved HEAD here (commit → soft, so the changes stay staged)
//   conflicts (⏎ on a conflicted file): each conflict OURS | THEIRS, o / t / b (both) or ← →, w writes
//     the file and marks it resolved when none is left; ⇧O / ⇧T take a whole side. ⇧C continue / ⇧A abort
//     the merge, rebase or cherry-pick in progress (they ask)
//   rewrite (e on an older commit in the graph): the commits since then, oldest first; ← → keep · reword ·
//     squash · drop, ⇧↑ ⇧↓ reorder, ⏎ edits a reword message, ctrl ⏎ applies (asks). Refused by the backend
//     for pushed commits, merges or a detached HEAD.
//   actions (.): what the old viewer had in menus, for the pane you are in — on a commit: revert, cherry-pick,
//     branch / tag here, check out here, move the branch back here, compare with HEAD, rewrite; on a branch:
//     checkout, merge, delete, new branch; on a stash: apply, pop, drop; on the changes: stage / unstage all,
//     stash them, amend the last commit, file history, files git doesn't show (the dotfiles hide them) to track;
//     pull --rebase / --merge when diverged, reattach a detached HEAD, push tags. A letter runs its line.
//   compare, file history and new files are lists in the same overlay; ⏎ opens the line.
// Askpass (2026-11-25, ported from the old viewer — without it a push to an SSH remote hung in silence):
//   fetch / pull / push run with git-askpass.sh as SSH_ASKPASS / GIT_ASKPASS (git-backend.py); it writes
//   $XDG_RUNTIME_DIR/repo-askpass/request.json and waits on a FIFO. While a network action runs the viewer
//   polls that file and shows a "□ passphrase?" box; the answer goes into the FIFO, never to disk.
//   ⏎ sends, Esc cancels; a new host's yes/no question gets ⏎ trust · Esc no.
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "../../common"

Scope {
    id: app
    readonly property string backend: Sys.scripts + "/git-backend.py"
    property string repo: Quickshell.env("REPO_PATH") || ""
    property var st: null              // status
    property var rows: []              // graph rows
    property var br: ({ local: [], remote: [], tags: [], stashes: [] })
    property var stashes: []
    property var nums: ({})            // path → [add, del] (staged and work, summed per list)
    property var scanRes: null
    property var sim: null             // merge preview of the selected branch
    property string toast: ""
    property bool busy: false
    property string actTag: ""          // the backend action running (askpass only listens for the network ones)

    // ---- focus / selection ----
    property string pane: "graph"      // branches | graph | changes | commit | search
    property int leftSel: 0
    property int rowSel: 0
    property int fileSel: 0
    property string query: ""
    property var confirmQ: null         // {text, run()}
    property var diff: null             // {title, lines}

    function call(args, cb) {
        const p = runner.createObject(app, { args: args, cb: cb })
        p.running = true
    }
    Component {
        id: runner
        Proc { part: "repo";
            id: pr
            property var args: []
            property var cb: null
            command: ["python3", app.backend].concat(args)
            stdout: StdioCollector {
                onStreamFinished: {
                    let d = null
                    try { d = JSON.parse(text) } catch (e) { pr.bad(e, text) }
                    if (pr.cb) pr.cb(d)
                    pr.destroy()
                }
            }
        }
    }
    function reload() {
        if (!repo) return
        call(["status", repo], (d) => { if (d && !d.error) { app.st = d; app.loadNums(); app.scan() } })
        call(["graph", repo, "300"], (d) => { if (d && d.rows) app.rows = d.rows })
        call(["branches", repo], (d) => { if (d && d.local) app.br = d })
        call(["stashes", repo], (d) => { if (d && d.stashes) app.stashes = d.stashes })
    }
    Component.onCompleted: { if (repo) reload(); else idxP.running = true }
    // no repo (the focused window isn't in one): pick from the launcher's repo index, like the old viewer
    property var known: []
    property int pickSel: 0
    Process {
        id: idxP
        command: ["sh", "-c", 'cat "$HOME/.cache/hypr-launcher/repos.idx" 2>/dev/null']
        stdout: StdioCollector { onStreamFinished: app.known = text.split("\n").filter(l => l.trim()) }
    }
    function pick(i) { const r = known[i]; if (!r) return; repo = r; win.title = "Repo — " + r.split("/").pop(); reload() }
    Timer { interval: 4000; running: !!app.repo && !app.busy; repeat: true; onTriggered: app.call(["status", app.repo], (d) => { if (d && !d.error && JSON.stringify(d) !== JSON.stringify(app.st)) app.reload() }) }

    Process {
        id: numP
        stdout: StdioCollector {
            onStreamFinished: {
                const m = {}
                for (const l of text.split("\n")) {
                    const f = l.split("\t")
                    if (f.length < 3) continue
                    const k = f[2], a = Number(f[0]) || 0, dd = Number(f[1]) || 0
                    m[k] = m[k] ? [m[k][0] + a, m[k][1] + dd] : [a, dd]
                }
                app.nums = m
            }
        }
    }
    function loadNums() {
        if (!st || !st.work) return
        numP.command = ["sh", "-c", 'git -C "$1" diff --numstat 2>/dev/null; git -C "$1" diff --cached --numstat 2>/dev/null', "sh", st.work]
        numP.running = true
    }
    function scan() {
        if (!st || !st.staged.length) { scanRes = null; return }
        call(["scan", repo, "staged"], (d) => app.scanRes = d)
    }
    // run a backend action; reload after
    function act(action, arg, label) {
        if (busy) return
        busy = true
        actTag = action
        toast = label + "…"
        call(["do", repo, action].concat(Array.isArray(arg) ? arg : arg !== undefined && arg !== "" ? [arg] : []), (d) => {
            app.busy = false
            app.actTag = ""
            if (d && d.ok && d.before) app.undo = { sha: d.before, mode: action === "commit" || action === "merge-continue" ? "soft" : "keep", label: label }
            else if (d && d.ok && action.startsWith("undo")) app.undo = null
            app.toast = d && d.ok ? label + " · done" : label + " · failed: " + (d ? String(d.out || d.error || "").split("\n").filter(s => s).slice(-1)[0] || "" : "no answer")
            toastT.restart()
            app.reload()
        })
    }
    Timer { id: toastT; interval: 6000; onTriggered: app.toast = "" }
    function ask(text, run) { confirmQ = { text: text, run: run } }

    // ---- askpass (see the header) ----
    readonly property bool netBusy: busy && ["fetch", "pull", "push", "pull-rebase", "pull-merge", "push-tags"].includes(actTag)
    property var pass: null             // { prompt, fifo, secret }
    property bool passAnswered: false
    property string passFail: ""
    onNetBusyChanged: if (!netBusy) { pass = null; passAnswered = false; passFail = "" }
    FileView {
        id: passFile
        path: Quickshell.env("XDG_RUNTIME_DIR") + "/repo-askpass/request.json"
        printErrors: false
        onLoaded: app.gotPass(text())
        onLoadFailed: app.gotPass("")
    }
    Timer { running: app.netBusy; interval: 250; repeat: true; onTriggered: passFile.reload() }
    function gotPass(t) {
        let o = null
        try { o = t ? JSON.parse(t) : null } catch (e) {}
        if (!o || !netBusy) { if (pass && !o) pass = null; return }
        if (pass && pass.fifo === o.fifo) return
        passFail = passAnswered ? "wrong — try again" : ""   // ssh asks again after a wrong passphrase
        pass = o
    }
    function answer(v) {
        if (!pass) return
        passWriter.value = v
        passWriter.command = ["sh", "-c", 'cat > "$1"', "sh", pass.fifo]
        passWriter.running = true
        passAnswered = v !== "" && v !== "no"
        pass = null
        keys.forceActiveFocus()
    }
    Process {
        id: passWriter
        property string value: ""
        stdinEnabled: true
        onRunningChanged: if (running) { write(value + "\n"); value = ""; stdinEnabled = false }
        onExited: stdinEnabled = true
    }
    // "Enter passphrase for key '/home/u/.ssh/id_ed25519': " → { k: "SSH KEY", v: "id_ed25519", hint: "passphrase" }
    function passLabel(p) {
        let m = /passphrase for key '([^']+)'/i.exec(p || "")
        if (m) return { k: "SSH KEY", v: m[1].split("/").pop(), hint: "passphrase" }
        m = /^(Username|Password) for '([^']+)'/.exec(p || "")
        if (m) return { k: m[1].toUpperCase(), v: m[2].replace(/^https?:\/\//, ""), hint: m[1].toLowerCase() }
        if (/yes\/no/.test(p || "")) return { k: "NEW HOST", v: "", hint: "" }
        return { k: "GIT", v: "", hint: "answer" }
    }

    // ---- tools ----
    property string tool: ""            // "" | diff | blame | reflog | conflict | rewrite
    property int cur: 0                 // the cursor inside the tool
    property var back: null             // {tool, cur}: Esc goes back there (blame / reflog → a commit)
    property var dsel: ({})             // diff: picked line indexes (into diff.lines)
    property var blameD: []
    property string blamePath: ""
    property var reflogD: []
    property var conf: null             // {path, segments, count}
    property var choices: ({})          // conflict id → ours | theirs | both
    property var rw: null               // rewrite-range
    property var plan: []               // [{sha, short, subject, when, op, msg}]
    property bool rwEditing: false
    property var undo: null             // {sha, mode: soft|keep, label}
    property var listD: []             // menu / compare / filelog / newfiles: [{k, main, sub, right, run}]
    property string listTitle: ""
    property var inputQ: null           // {label, value, run(text)}: a one-line prompt at the bottom of the overlay
    readonly property var ops: ["pick", "reword", "fixup", "drop"]
    readonly property var opNames: ({ pick: "keep", reword: "reword", fixup: "squash", drop: "drop" })

    function closeTool() {
        if (inputQ) { inputQ = null; keys.forceActiveFocus(); return }
        if (back) { const b = back; back = null; tool = b.tool; cur = b.cur }
        else { tool = ""; diff = null; rwEditing = false }
        keys.forceActiveFocus()
    }
    function say(t) { toast = t; toastT.restart() }
    // hunk number h and index hi inside it for every line (the backend's `lines` counts from the line after @@)
    function showDiff(lines, title, kind, path) {
        let h = -1, i = -1
        const out = lines.map(l => { if (l.hunk !== undefined) { h = l.hunk; i = -1 } else if (h >= 0) i++; return Object.assign({}, l, { h: h, hi: l.hunk !== undefined ? -1 : i }) })
        const fresh = tool !== "diff" || !diff || diff.path !== path
        diff = { title: title, lines: out, kind: kind || "", path: path || "" }
        dsel = {}
        cur = fresh ? Math.max(0, out.findIndex(l => l.t === "+" || l.t === "-")) : Math.max(0, Math.min(cur, out.length - 1))
        tool = "diff"
    }
    function reloadDiff() {
        const k = diff.kind, p = diff.path, t = diff.title
        call(["diff", repo, k, p], (d) => { if (app.tool !== "diff") return; if (d && d.lines && d.lines.length) app.showDiff(d.lines, t, k, p); else app.closeTool() })
    }
    function pickLine() {
        const l = diff && diff.lines[cur]
        if (!l || (l.t !== "+" && l.t !== "-") || l.h < 0) return
        const m = Object.assign({}, dsel)
        if (m[cur]) delete m[cur]; else m[cur] = true
        dsel = m
        cur = Math.min(diff.lines.length - 1, cur + 1)
    }
    function hunkAct(mode) {
        if (!diff || !diff.path || !diff.kind) return
        if (diff.kind === "untracked") { if (mode === "stage") { act("stage", diff.path, "stage " + short(diff.path)); closeTool() } return }
        if (mode === "stage" && diff.kind === "staged") mode = "unstage"
        if (mode === "discard" && diff.kind !== "work") return
        const l = diff.lines[cur]
        if (!l || l.h < 0) { say("put the cursor inside a change"); return }
        const picked = Object.keys(dsel).map(Number).filter(i => diff.lines[i] && diff.lines[i].h === l.h).map(i => diff.lines[i].hi).sort((a, b) => a - b)
        const sel = picked.length ? picked.join(",") : "*"
        const what = picked.length ? picked.length + (picked.length === 1 ? " line" : " lines") : "this hunk"
        const kind = diff.kind, path = diff.path
        const run = () => {
            app.busy = true
            app.call(["lines", app.repo, kind, path, String(l.h), sel, mode], (d) => {
                app.busy = false
                app.say(d && d.ok ? mode + " " + what + " · done" : mode + " · failed: " + (d ? d.error || d.out : "no answer"))
                app.reload(); if (app.tool === "diff") app.reloadDiff()
            })
        }
        if (mode === "discard") ask("Discard " + what + " of " + short(path) + "? It was never in git: it can't be got back.", run)
        else run()
    }
    function openCommit(sha) {
        call(["commit", repo, sha], (d) => {
            if (!d || d.error) { app.say("commit: " + (d ? d.error : "no answer")); return }
            const msg = String(d.message || "").split("\n")
            const lines = [{ t: "@", s: String(d.sha).slice(0, 8) + "  " + msg[0] }, { t: " ", s: (d.author || "") + " · " + (d.date || d.when || "") + ((d.branches || []).length ? " · in " + d.branches.join(", ") : "") }, { t: " ", s: "" }]
            for (const f of d.files || []) lines.push({ t: Number(f.add) > 0 && !Number(f.del) ? "+" : Number(f.del) > 0 && !Number(f.add) ? "-" : " ", s: f.path + "   +" + f.add + " -" + f.del })
            const body = msg.slice(1).join("\n").trim()
            if (body) lines.push({ t: " ", s: "" }, { t: " ", s: body })
            if (app.tool && app.tool !== "diff" && app.tool !== "menu") app.back = { tool: app.tool, cur: app.cur }
            app.showDiff(lines, String(d.sha).slice(0, 8) + " · " + msg[0], "", "")
        })
    }
    function openBlame(path) {
        if (!path || path.endsWith("/")) return
        say("blame " + short(path) + " …")
        call(["blame", repo, path], (d) => {
            if (!d || d.error) { app.say("blame: " + (d ? d.error : "no answer")); return }
            app.toast = ""; app.back = null
            app.blameD = d.lines; app.blamePath = path; app.cur = 0; app.tool = "blame"
        })
    }
    function openReflog() {
        call(["reflog", repo], (d) => { if (d && d.entries) { app.back = null; app.reflogD = d.entries; app.cur = 0; app.tool = "reflog" } })
    }
    function restore(e) {
        if (!e || e.current || !st) return
        ask("Move " + (st.detached ? "HEAD" : st.head) + " back to " + e.short + " (" + e.op + (e.detail ? ": " + e.detail : "") + ")?"
            + (st.live ? " Your live config files go back with it." : "") + " Uncommitted changes are kept (git refuses if they clash). Ctrl+Z undoes it.",
            () => { app.act("restore", e.sha, "back to " + e.short); app.closeTool() })
    }
    function doUndo() {
        const u = undo
        if (!u || !st) { say("nothing to undo here — u shows where HEAD has been"); return }
        ask("Undo the " + u.label + "? " + (st.detached ? "HEAD" : st.head) + " goes back to " + u.sha.slice(0, 8)
            + (u.mode === "soft" ? " and the commit's changes stay staged." : "; uncommitted changes are kept."),
            () => app.act(u.mode === "soft" ? "undo-soft" : "undo-keep", u.sha, "undo"))
    }
    // ---- lists: actions, compare, file history, new files ----
    function showList(tl, items, t) { back = null; listTitle = tl; listD = items; cur = 0; inputQ = null; tool = t || "list" }
    function prompt(label, value, run) { inputQ = { label: label, value: value || "", run: run } }
    function menuItems() {
        const out = [], it = (k, main, sub, run) => out.push({ k: k, main: main, sub: sub || "", right: "", run: run })
        const head = st ? (st.detached ? "HEAD" : st.head) : ""
        if (!st) return out
        if (pane === "graph" && shownRows[rowSel]) {
            const r = shownRows[rowSel], s8 = r.short
            if (!r.head) it("r", "revert " + s8, "a new commit on " + head + " that undoes it", () => app.ask("Make a new commit on " + head + " that undoes " + s8 + " (" + r.subject + ")?", () => app.act("revert", r.sha, "revert " + s8)))
            if (!r.chain) it("p", "cherry-pick " + s8 + " onto " + head, "copies that one commit here", () => app.ask("Copy " + s8 + " (" + r.subject + ") onto " + head + "?", () => app.act("cherry-pick", r.sha, "cherry-pick " + s8)))
            it("b", "new branch at " + s8, st.live ? "created, not switched to (live config)" : "and switch to it", () => app.prompt("branch name", "", (n) => app.act("branch-at", [r.sha, n], "branch " + n)))
            it("t", "tag " + s8, "a name that stays on this commit", () => app.prompt("tag name", "", (n) => app.act("tag-at", [r.sha, n], "tag " + n)))
            if (!r.head && !st.live) it("o", "check out " + s8, "HEAD detached there, to look around", () => app.ask("Check out " + s8 + "? HEAD will be detached (on no branch): fine to look around, make a branch before committing.", () => app.act("checkout-detach", r.sha, "checkout " + s8)))
            if (!r.head && r.chain && !st.detached) it("g", "move " + head + " back to " + s8, "the commits after it are undone, their changes stay in your files", () => app.ask("Move " + head + " back to " + s8 + "? The commits after it are undone but their changes stay in your files (unstaged). Ctrl+Z undoes it.", () => app.act("reset-mixed", r.sha, "back to " + s8)))
            if (!r.head) it("c", "compare " + s8 + " with HEAD", "the files that differ", () => app.openCompare(r))
            if (!r.head) it("e", "rewrite history from " + s8, "keep · reword · squash · drop the commits after it", () => app.openRewrite(r))
        } else if (pane === "branches" && leftCur) {
            const b = leftCur
            if (b.kind === "stash") {
                it("a", "apply " + b.name, "it stays in the list", () => app.leftEnter())
                it("p", "pop " + b.name, "apply and drop it", () => app.ask("Apply " + b.name + " and drop it from the list?", () => app.act("stash-pop-ref", b.name, "stash pop")))
                it("x", "drop " + b.name, "", () => app.dropStash())
            } else if (!b.current) {
                it("o", "check out " + b.name, "", () => app.leftEnter())
                it("m", "merge " + b.name + " into " + head, "", () => app.mergeSel())
                if (b.kind === "local") it("d", "delete " + b.name, "only if it's merged (git -d)", () => app.ask("Delete the branch " + b.name + "? git refuses if it has commits that are nowhere else.", () => app.act("delete-branch", b.name, "delete " + b.name)))
            }
        }
        if (pane === "changes" || pane === "commit") {
            const f = fileCur
            if (st.unstaged.length + st.untracked.length) it("a", "stage everything", "", () => app.act("stage-all", "", "stage all"))
            if (st.staged.length) it("u", "unstage everything", "", () => app.act("unstage-all", "", "unstage all"))
            if (st.staged.length + st.unstaged.length) it("s", "stash the changes", "put them aside, the tree goes clean", () => app.prompt("stash message (optional)", "", (m) => app.act("stash", m, "stash")))
            if (st.stashes) it("p", "pop the last stash", "", () => app.ask("Apply the last stash and drop it from the list?", () => app.act("stash-pop", "", "stash pop")))
            if (f && f.list !== "new") it("h", "history of " + short(f.path), "the commits that touched it", () => app.openFilelog(f.path))
            it("m", "change the last commit's message", st.subject ? "\"" + st.subject + "\"" : "", () => app.prompt("new message", st.subject || "", (m) => app.ask("Change the message of the last commit to \"" + m + "\"?" + (st.ahead === 0 && st.upstream ? " It is already pushed: that would need a force push." : " Ctrl+Z undoes it."), () => app.act("amend-msg", m, "amend message"))))
            if (st.staged.length) it("l", "add the staged files to the last commit", "amend", () => app.ask("Add the " + st.staged.length + " staged file(s) to the last commit (\"" + st.subject + "\")? Ctrl+Z undoes it.", () => app.act("amend-add", "", "amend")))
            it("n", "new files git doesn't show", "untracked, to track (the dotfiles hide them)", () => app.openNewfiles())
        }
        it("N", "new branch from " + head, "and switch to it", () => app.prompt("branch name", "", (n) => app.act("new-branch", n, "branch " + n)))
        if (st.ahead && st.behind) {
            it("R", "pull with rebase", "your " + st.ahead + " commit(s) go on top of theirs", () => app.ask("Pull with rebase? Your " + st.ahead + " commit(s) are replayed on top of " + st.upstream + ".", () => app.act("pull-rebase", "", "pull --rebase")))
            it("M", "pull with a merge", "a merge commit joins both", () => app.ask("Pull and merge " + st.upstream + " into " + head + " (a merge commit)?", () => app.act("pull-merge", "", "pull --merge")))
        }
        if (st.detached) for (const ra of st.reattach || []) it("B", "back on " + ra.branch, ra.mode === "ff" ? "moves it up to here first (" + ra.n + ")" : ra.mode === "back" ? "leaves " + ra.n + " commit(s) here behind" : "", () => app.ask("Go back on " + ra.branch + "?", () => app.act("reattach", ra.mode === "ff" ? [ra.branch, "ff"] : [ra.branch], "back on " + ra.branch)))
        if (st.state && st.state.op === "rebase") it("S", "skip this commit", "rebase --skip", () => app.ask("Skip the commit being replayed? Its changes are dropped.", () => app.act("rebase-skip", "", "rebase skip")))
        if ((br.tags || []).length && (st.remotes || []).length) it("T", "push tags", (br.tags || []).length + " tag(s)", () => app.ask("Push every tag to " + st.remotes[0] + "?", () => app.act("push-tags", "", "push tags")))
        return out
    }
    function openMenu() { showList("actions · " + ({ graph: "commit", branches: "branch", changes: "changes", commit: "changes", search: "commit" })[pane], menuItems(), "menu") }
    function runItem(i) {
        const x = listD[i]
        if (!x || !x.run) return
        if (tool === "menu") { x.run(); if (!inputQ && tool === "menu") { tool = ""; keys.forceActiveFocus() } }
        else x.run()
    }
    function openCompare(r) {
        call(["compare", repo, r.sha, "HEAD"], (d) => {
            if (!d || d.error) { app.say("compare: " + (d ? d.error : "no answer")); return }
            const range = r.sha + "..HEAD"
            app.showList("compare · " + d.a.short + " (" + d.a.when + ") → HEAD · " + d.onlyB + " commit(s) apart · " + d.files.length + " file(s)",
                d.files.map(f => ({ k: "", main: f.path, sub: "", right: "+" + f.add + " -" + f.del,
                                    run: () => app.call(["diff", app.repo, "range", f.path, range], (x) => { if (x && x.lines) { app.back = { tool: app.tool, cur: app.cur }; app.showDiff(x.lines, f.path + " · " + d.a.short + " → HEAD", "", "") } }) })), "compare")
        })
    }
    function openFilelog(path) {
        call(["filelog", repo, path], (d) => {
            if (!d || d.error) { app.say("history: " + (d ? d.error : "no answer")); return }
            app.showList("history · " + path + " · " + d.log.length + " commit(s)",
                d.log.map(c => ({ k: "", main: c.subject, sub: c.author, right: c.short + "  " + c.when, run: () => app.openCommit(c.sha) })), "filelog")
        })
    }
    function openNewfiles() {
        call(["newfiles", repo], (d) => {
            if (!d || d.error) { app.say("new files: " + (d ? d.error : "no answer")); return }
            const kb = (b) => b > 1048576 ? (b / 1048576).toFixed(1) + " MB" : Math.max(1, Math.round(b / 1024)) + " kB"
            app.showList("new files git doesn't show · " + d.files.length,
                d.files.map(f => ({ k: "", main: f.path, sub: f.dir ? (f.more ? "500+" : f.files) + " file(s)" : "", right: kb(f.size),
                                    run: () => app.ask("Track " + f.path + (f.dir ? " (" + (f.more ? "500+" : f.files) + " files, " + kb(f.size) + ")" : "") + "? It is staged for the next commit.", () => { app.act("track", f.path, "track " + app.short(f.path)); app.closeTool() }) })), "newfiles")
        })
    }

    // conflicts
    function openConflict(path) {
        call(["conflict", repo, path], (d) => {
            if (!d || d.error || d.missing) { app.say("conflict: " + (d ? d.error || "file is gone" : "no answer")); return }
            app.back = null; app.conf = d; app.choices = {}; app.cur = 0; app.tool = "conflict"
        })
    }
    readonly property var conflictIds: conf ? conf.segments.filter(g => g.kind === "conflict").map(g => g.id) : []
    function choose(c) {
        const id = conflictIds[cur]
        if (id === undefined) return
        const m = Object.assign({}, choices)
        if (c) m[id] = c; else delete m[id]
        choices = m
        if (c && cur < conflictIds.length - 1) cur++
    }
    function cycleChoice(dir) {
        const order = ["", "ours", "theirs", "both"], id = conflictIds[cur]
        if (id === undefined) return
        const i = order.indexOf(choices[id] || "")
        const m = Object.assign({}, choices); const c = order[(i + dir + 4) % 4]
        if (c) m[id] = c; else delete m[id]
        choices = m
    }
    function saveConflict() {
        if (!conf) return
        const path = conf.path, n = Object.keys(choices).length
        if (!n) { say("pick a side first: o ours · t theirs · b both"); return }
        call(["resolve", repo, path, JSON.stringify(choices)], (d) => {
            if (!d || d.error) { app.say("resolve: " + (d ? d.error : "no answer")); return }
            if (d.left === 0) { app.act("mark-resolved", path, "resolved " + app.short(path)); app.closeTool() }
            else { app.say(d.left + " conflict(s) still open in " + app.short(path)); app.openConflict(path); app.reload() }
        })
    }
    function takeSide(side) {
        if (!conf || !st) return
        const path = conf.path
        ask("Replace all of " + short(path) + " with " + side.toUpperCase() + " (" + (side === "ours" ? st.state.ours : st.state.theirs) + ") and mark it resolved?",
            () => { app.act(side === "ours" ? "take-ours" : "take-theirs", path, "took " + side); app.closeTool() })
    }
    readonly property string opName: st && st.state && ["merge", "rebase", "cherry-pick"].includes(st.state.op) ? st.state.op : ""
    function opContinue() { if (opName) ask("Continue the " + opName + "?" + ((st.conflicted || []).length ? " " + st.conflicted.length + " file(s) are still conflicted: git will refuse." : ""), () => act(opName + "-continue", "", opName + " continue")) }
    function opAbort() { if (opName) ask("Abort the " + opName + " and go back to how " + st.head + " was before it?", () => act(opName + "-abort", "", opName + " abort")) }
    // history rewrite
    function openRewrite(row) {
        if (!row || row.head) { say("pick an older commit: the rewrite starts after it"); return }
        call(["rewrite-range", repo, row.sha], (d) => {
            if (!d) return
            app.back = null; app.rw = d; app.cur = 0; app.rwEditing = false
            app.plan = (d.commits || []).map(c => ({ sha: c.sha, short: c.short, subject: c.subject, when: c.when, pushed: c.pushed, op: "pick", msg: "" }))
            app.tool = "rewrite"
        })
    }
    function setOp(dir) {
        const p = plan.slice(), c = Object.assign({}, p[cur])
        if (!c.sha) return
        c.op = ops[(ops.indexOf(c.op) + dir + ops.length) % ops.length]
        if (c.op === "reword" && !c.msg) c.msg = c.subject
        p[cur] = c; plan = p
    }
    function moveRow(dir) {
        const j = cur + dir
        if (j < 0 || j >= plan.length) return
        const p = plan.slice(); const t = p[cur]; p[cur] = p[j]; p[j] = t
        plan = p; cur = j
    }
    function applyRewrite() {
        if (!rw || rw.error || !plan.length) return
        if (rw.anyPushed) { say("some of these are pushed: rewriting them would need a force push"); return }
        const changed = plan.filter(c => c.op !== "pick").length, moved = plan.some((c, i) => c.sha !== rw.commits[i].sha)
        if (!changed && !moved) { say("nothing changed yet: ← → sets keep · reword · squash · drop"); return }
        const base = rw.base, json = JSON.stringify(plan.map(c => ({ sha: c.sha, op: c.op, msg: c.msg })))
        ask("Rewrite " + plan.length + " commit(s) (" + changed + " changed" + (moved ? ", reordered" : "") + ")? If a step conflicts the rebase stops and you resolve it here. Ctrl+Z undoes it.", () => {
            app.busy = true; app.say("rewrite …")
            app.call(["rewrite", app.repo, base, json], (d) => {
                app.busy = false
                if (d && d.ok) { app.undo = { sha: d.before, mode: "keep", label: "rewrite" }; app.closeTool() }
                app.say(d && d.ok ? d.out : "rewrite · stopped: " + (d ? String(d.out || d.error).split("\n").filter(x => x).slice(-1)[0] : "no answer"))
                app.reload()
            })
        })
    }

    // ---- derived ----
    readonly property var leftItems: {
        const out = []
        for (const b of br.local || []) out.push({ kind: "local", name: b.name, current: !!b.current, ahead: b.ahead || 0, behind: b.behind || 0 })
        for (const b of (br.remote || []).slice(0, 8)) out.push({ kind: "remote", name: b.name })
        for (const s of stashes) out.push({ kind: "stash", name: s.ref, msg: s.msg, when: s.when, files: (s.files || []).length })
        return out
    }
    readonly property var leftCur: leftItems[Math.min(leftSel, leftItems.length - 1)] || null
    readonly property bool showSim: pane === "branches" && !!leftCur && leftCur.kind !== "stash" && !leftCur.current
    onLeftCurChanged: simT.restart()
    Timer {
        id: simT; interval: 220
        onTriggered: {
            app.sim = null
            if (!app.leftCur || app.leftCur.kind === "stash" || app.leftCur.current) return
            const want = app.leftCur.name
            app.call(["preview", app.repo, want], (d) => { if (app.leftCur && app.leftCur.name === want) app.sim = d })
        }
    }
    readonly property var shownRows: {
        const q = query.toLowerCase().trim()
        return q ? rows.filter(r => (r.subject + " " + r.short + " " + r.author + " " + (r.refs || []).map(x => x.name).join(" ")).toLowerCase().includes(q)) : rows
    }
    readonly property var files: {
        if (!st) return []
        return st.staged.map(f => ({ path: f.path, code: f.code, list: "staged" }))
            .concat(st.unstaged.map(f => ({ path: f.path, code: f.code, list: "changed" })))
            .concat(st.untracked.map(f => ({ path: f.path, code: "?", list: "new" })))
            .concat((st.conflicted || []).map(f => ({ path: f.path, code: "U", list: "conflict" })))
    }
    readonly property var fileCur: files[Math.min(fileSel, files.length - 1)] || null
    readonly property string sentence: {
        if (!st) return ""
        if (st.state && st.state.op) return (st.help || []).slice(0, 2).join(" ") || st.state.label
        const parts = []
        const conf = (st.conflicted || []).length, sg = st.staged.length, ch = st.unstaged.length + st.untracked.length
        if (conf) parts.push(conf + (conf === 1 ? " file is" : " files are") + " in conflict — resolve, then commit.")
        else if (sg) parts.push(sg + (sg === 1 ? " file is" : " files are") + " staged — write a message and commit.")
        else if (ch) parts.push(ch + (ch === 1 ? " change is" : " changes are") + " not staged — stage what belongs in the next commit.")
        if (st.ahead) parts.push((parts.length ? "Then " : "") + st.ahead + (st.ahead === 1 ? " commit waits" : " commits wait") + " to be pushed.")
        if (st.behind) parts.push(st.behind + (st.behind === 1 ? " commit" : " commits") + " to pull.")
        if (!parts.length) return st.upstream ? "All clear — everything is committed and pushed." : "All clear — everything is committed. No upstream to push to."
        return parts.join(" ")
    }
    function nm(path) { const n = nums[path]; return n ? "+" + n[0] + " -" + n[1] : "" }
    function short(path) { const p = String(path); return p.length > 36 ? "…" + p.slice(-35) : p }

    // ---- actions with their confirmations ----
    function fetch() { act("fetch", "", "fetch") }
    function pull() { if (st) ask("Pull " + (st.behind || "new") + " commit(s) from " + (st.upstream || "the remote") + " into " + st.head + "? Fast-forward only.", () => act("pull", "", "pull")) }
    function push() { if (st) ask("Push " + (st.ahead || 0) + " commit(s) of " + st.head + " to " + (st.upstream || "a new upstream") + "? Others will see them.", () => act("push", "", "push")) }
    function toggleStage() {
        const f = fileCur
        if (!f) return
        if (f.list === "staged") act("unstage", f.path, "unstage " + short(f.path))
        else act("stage", f.path, "stage " + short(f.path))
    }
    function commit() {
        const msg = msgField.text.trim()
        if (!st || !st.staged.length) { toast = "nothing staged to commit"; toastT.restart(); return }
        if (!msg) { pane = "commit"; msgField.forceActiveFocus(); toast = "write a message first"; toastT.restart(); return }
        const run = () => { act("commit", msg, "commit"); msgField.text = "" }
        if (scanRes && scanRes.count) ask(scanRes.count + " possible secret(s) in what is staged. Commit anyway?", run)
        else run()
    }
    function leftEnter() {
        const it = leftCur
        if (!it) return
        if (it.kind === "stash") ask("Apply " + it.name + " (" + it.msg + ") onto the working tree? It stays in the list.", () => act("stash-apply", it.name, "stash apply"))
        else if (!it.current) ask("Check out " + it.name + "?" + (st && (st.staged.length || st.unstaged.length) ? " You have uncommitted changes: git keeps them if it can, or refuses." : ""), () => act("checkout", it.name, "checkout " + it.name))
    }
    function mergeSel() {
        const it = leftCur
        if (!it || it.kind === "stash" || it.current || !st) return
        const s = sim
        const c = s && s.conflicts ? s.conflicts.length : 0
        ask("Merge " + it.name + " into " + st.head + "?" + (c ? " " + c + (c === 1 ? " conflict is" : " conflicts are") + " likely." : ""), () => act(s && s.kind === "ff" ? "merge-ff" : "merge", it.name, "merge " + it.name))
    }
    function dropStash() {
        const it = leftCur
        if (it && it.kind === "stash") ask("Drop " + it.name + " (" + it.msg + ")? It can only be recovered from the reflog by hand.", () => act("stash-drop", it.name, "stash drop"))
    }
    function openDiff() {
        if (pane === "changes" && fileCur) {
            const kind = fileCur.list === "staged" ? "staged" : fileCur.list === "new" ? "untracked" : "work"
            const t = fileCur.path
            call(["diff", repo, kind, t], (d) => { if (d && d.lines) { app.back = null; app.showDiff(d.lines, t + " · " + kind, kind, t) } })
        } else if (pane === "graph" && shownRows[rowSel]) {
            back = null
            openCommit(shownRows[rowSel].sha)
        }
    }

    FloatingWindow {
        id: win
        title: app.repo ? "Repo — " + app.repo.split("/").pop() : "Repo"
        implicitWidth: 1760; implicitHeight: 1030
        color: Theme.ink
        onClosed: Qt.quit()
        readonly property real u: Math.min(height / 824, width / 1408)
        function px(v) { return v * u }

        Ambient { id: amb; running: win.visible; fps: 8 }
        Glow { x: win.width / 2 - width / 2; y: win.height * 0.6 - height / 2; width: win.width * 0.9; color: Theme.peri; strength: 0.1; falloff: 1 }
        Grain { anchors.fill: parent; t: amb.t; strength: 0.12 }

        // top strip
        Text { x: win.px(13); y: win.px(8); width: parent.width * 0.6; elide: Text.ElideMiddle; text: "repo — " + (app.repo || "").replace(Sys.home, "~"); font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft }
        Text { anchors.right: parent.right; anchors.rightMargin: win.px(13); y: win.px(8); text: Sys.key("Tools: Repo viewer (repo of the focused terminal)", "SUPER + K") + " · repo of the focused terminal"; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft }
        Rectangle { y: win.px(28); width: parent.width; height: 1; color: Theme.hairline }

        // ---------- header ----------
        Text { x: win.px(25); y: win.px(48); text: app.st && app.st.detached ? "[HEAD] DETACHED AT" : "[HEAD] ON BRANCH"; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.muted }
        Row {
            x: win.px(23); y: win.px(58); spacing: win.px(10)
            Text { id: headT; text: app.st ? app.st.head : "…"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(52); font.letterSpacing: -win.px(52) * 0.05; color: Theme.glow; width: Math.min(implicitWidth, win.px(260)); elide: Text.ElideRight }
            Text { anchors.baseline: headT.baseline; visible: !!app.st && !!app.st.upstream; text: app.st ? "↑" + app.st.ahead + " ↓" + app.st.behind : ""; font.family: Theme.mono; font.pixelSize: win.px(12); color: Theme.soft }
        }
        Text {
            x: win.px(25); y: win.px(122)
            text: app.st ? (app.st.upstream ? "tracking " + app.st.upstream : app.st.remotes && app.st.remotes.length ? "no upstream" : "local only") + (app.st.fetched ? " · fetched " + app.st.fetched : "") : ""
            font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.soft2
        }
        Text {
            x: win.px(352); y: win.px(96); width: win.px(790); height: win.px(42)
            verticalAlignment: Text.AlignVCenter
            text: app.sentence; elide: Text.ElideRight; wrapMode: Text.WordWrap; maximumLineCount: 2
            fontSizeMode: Text.Fit; minimumPixelSize: win.px(16)
            font.family: Theme.serif; font.pixelSize: win.px(27); color: Theme.glow
        }
        Row {
            anchors.right: parent.right; anchors.rightMargin: win.px(25); y: win.px(104)
            spacing: win.px(6)
            HBtn { visible: !app.opName; k: "F"; label: "fetch"; onClicked: app.fetch() }
            HBtn { visible: !app.opName; k: "P"; label: "pull"; onClicked: app.pull() }
            HBtn { visible: !app.opName; k: "⇧P"; label: "push" + (app.st && app.st.ahead ? " " + app.st.ahead : ""); on: !!app.st && app.st.ahead > 0; onClicked: app.push() }
            HBtn { visible: !!app.opName; k: "⇧C"; label: "continue " + app.opName; on: !!app.st && !(app.st.conflicted || []).length; onClicked: app.opContinue() }
            HBtn { visible: !!app.opName; k: "⇧A"; label: "abort"; onClicked: app.opAbort() }
        }
        Rectangle { y: win.px(150); width: parent.width; height: 1; color: Theme.hairline }

        // ---------- left: branches ----------
        Item {
            id: left
            x: win.px(25); y: win.px(165); width: win.px(230); height: win.px(600)
            clip: true
            Column {
                width: parent.width
                spacing: win.px(2)
                Repeater {
                    model: app.leftItems
                    Column {
                        id: li
                        required property var modelData
                        required property int index
                        readonly property var prev: index > 0 ? app.leftItems[index - 1] : null
                        readonly property bool chosen: app.pane === "branches" && app.leftSel === index
                        width: left.width
                        Tags { visible: li.modelData.kind === "stash" && (!li.prev || li.prev.kind !== "stash") }
                        Text {
                            visible: !li.prev || li.prev.kind !== li.modelData.kind
                            topPadding: li.index ? win.px(14) : 0; bottomPadding: win.px(6)
                            text: ({ local: "LOCAL", remote: "REMOTE", stash: "STASHES" })[li.modelData.kind]
                            font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.muted
                        }
                        Rectangle {
                            width: parent.width; height: li.modelData.kind === "stash" ? win.px(42) : win.px(28)
                            color: li.chosen ? Qt.alpha(Theme.peri, 0.22) : lma.containsMouse ? Theme.hover : "transparent"
                            MouseArea { id: lma; anchors.fill: parent; hoverEnabled: true; onClicked: { app.pane = "branches"; app.leftSel = li.index } onDoubleClicked: app.leftEnter() }
                            Rectangle {
                                visible: li.modelData.kind === "local"
                                x: win.px(8); anchors.verticalCenter: parent.verticalCenter
                                width: win.px(10); height: width; radius: width / 2
                                color: li.modelData.current ? Theme.lilac : "transparent"; border.width: 1; border.color: Theme.lilac
                            }
                            Text {
                                x: li.modelData.kind === "local" ? win.px(28) : win.px(6); anchors.verticalCenter: parent.verticalCenter
                                anchors.verticalCenterOffset: li.modelData.kind === "stash" ? -win.px(8) : 0
                                width: parent.width - x - win.px(60); elide: Text.ElideRight
                                text: li.modelData.kind === "stash" ? li.modelData.msg.replace(/^(WIP )?on [^:]+: [0-9a-f]+ /, "").replace(/^On [^:]+: /, "") : li.modelData.name
                                font.family: li.modelData.kind === "local" ? Theme.display : li.modelData.kind === "stash" ? Theme.serif : Theme.mono
                                font.weight: li.modelData.current ? Font.Bold : Font.Normal
                                font.pixelSize: win.px(li.modelData.kind === "remote" ? 11 : li.modelData.kind === "stash" ? 17 : 14)
                                color: Theme.glow
                            }
                            Text {
                                visible: li.modelData.kind === "stash"
                                x: win.px(6); anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: win.px(11)
                                text: li.modelData.when + " · " + li.modelData.files + " files · ⏎ apply / x drop"
                                font.family: Theme.mono; font.pixelSize: win.px(9.5); color: Theme.muted
                            }
                            Text {
                                anchors.right: parent.right; anchors.rightMargin: win.px(6); anchors.verticalCenter: parent.verticalCenter
                                visible: li.modelData.kind === "local"
                                text: li.modelData.current ? "HEAD" : (li.modelData.ahead || li.modelData.behind ? "+" + li.modelData.ahead + " -" + li.modelData.behind : "")
                                font.family: Theme.mono; font.pixelSize: win.px(9.5); color: Theme.muted
                            }
                        }
                    }
                }
                Tags { visible: app.stashes.length === 0 && (app.br.tags || []).length > 0 }
            }
        }
        component Tags: Column {
            width: left.width
            visible: (app.br.tags || []).length > 0
            Text { topPadding: win.px(14); bottomPadding: win.px(6); text: "TAGS"; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.muted }
            Flow {
                width: parent.width; spacing: win.px(6)
                Repeater {
                    model: (app.br.tags || []).slice(0, 6)
                    Rectangle {
                        id: tgc
                        required property var modelData
                        width: tg.width + win.px(14); height: win.px(20); color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                        Text { id: tg; anchors.centerIn: parent; text: tgc.modelData.name; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.glow }
                    }
                }
            }
        }
        Text {
            x: win.px(25); y: win.px(722)
            text: "recovery: every HEAD move\nis in the reflog · u"
            font.family: Theme.mono; font.pixelSize: win.px(9.5); lineHeight: 1.4; color: Theme.muted
        }

        // ---------- centre: graph ----------
        Item {
            id: centre
            x: win.px(279); y: win.px(168); width: win.px(680); height: win.px(596)
            Row {
                spacing: win.px(18)
                Column {
                    spacing: win.px(6)
                    Text { text: "GRAPH · ALL BRANCHES"; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: app.pane === "graph" || app.pane === "search" ? Theme.glow : Theme.muted }
                    Rectangle { width: parent.width; height: Math.max(1, win.px(1.5)); color: app.pane === "graph" || app.pane === "search" ? Theme.glow : "transparent" }
                }
                Item {
                    width: win.px(380); height: win.px(14)
                    TextInput {
                        id: searchField
                        anchors.fill: parent
                        visible: app.pane === "search" || text !== ""
                        font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.glow
                        onTextChanged: { app.query = text; app.rowSel = 0 }
                        Keys.onPressed: (e) => {
                            if (e.key === Qt.Key_Escape) { text = ""; app.pane = "graph"; keys.forceActiveFocus() }
                            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Down) { app.pane = "graph"; keys.forceActiveFocus() }
                            else return
                            e.accepted = true
                        }
                    }
                    Text {
                        visible: !searchField.visible
                        text: "/ search · ⏎ details · e rewrite from here"
                        font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted
                    }
                    Text { visible: searchField.visible && !searchField.text; text: "search subjects, shas, authors, refs"; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted }
                }
            }
            ListView {
                id: graph
                y: win.px(26); width: parent.width; height: parent.height - y
                clip: true
                model: app.shownRows
                currentIndex: app.rowSel
                highlightMoveDuration: 200
                highlightFollowsCurrentItem: true
                boundsBehavior: Flickable.StopAtBounds
                readonly property real rowH: win.px(41)
                readonly property real laneW: win.px(22)
                readonly property real lanes: { let m = 1; for (const r of app.shownRows) for (const sg of r.segs || []) m = Math.max(m, sg[0] + 1, sg[2] + 1); return Math.min(m, 6) }
                highlight: Rectangle { visible: app.pane === "graph"; color: Qt.alpha(Theme.peri, 0.16); z: 0 }
                delegate: Item {
                    id: gr
                    required property var modelData
                    required property int index
                    width: graph.width; height: graph.rowH
                    Rectangle { anchors.bottom: parent.bottom; x: win.px(80); width: parent.width - x; height: 1; color: Theme.hairline }
                    Canvas {
                        id: cv
                        width: win.px(14) + graph.lanes * graph.laneW; height: parent.height
                        renderStrategy: Canvas.Cooperative
                        readonly property var segs: gr.modelData.segs || []
                        onSegsChanged: requestPaint()
                        onWidthChanged: requestPaint()
                        onPaint: {
                            const c = getContext("2d")
                            c.reset()
                            const lx = (k) => win.px(14) + k * graph.laneW
                            for (const sg of segs) {
                                if (sg[0] >= 6 || sg[2] >= 6) continue
                                const x0 = lx(sg[0]), y0 = sg[1] * height, x1 = lx(sg[2]), y1 = sg[3] * height
                                c.beginPath()
                                c.lineWidth = sg[4] ? Math.max(2, win.px(2.4)) : Math.max(1, win.px(1.3))
                                c.strokeStyle = sg[4] ? Theme.glow : Theme.lilac
                                c.moveTo(x0, y0)
                                if (x0 === x1) c.lineTo(x1, y1)
                                else c.bezierCurveTo(x0, (y0 + y1) / 2, x1, (y0 + y1) / 2, x1, y1)
                                c.stroke()
                            }
                        }
                    }
                    // node
                    Rectangle {
                        readonly property real r: gr.modelData.head ? win.px(15) : win.px(10)
                        x: win.px(14) + Math.min(gr.modelData.col, 5) * graph.laneW - r / 2; y: parent.height / 2 - r / 2
                        width: r; height: r; radius: r / 2
                        color: gr.modelData.head || gr.modelData.chain ? Theme.glow : Theme.ink
                        border.width: gr.modelData.head || gr.modelData.chain ? 0 : Math.max(1, win.px(1.3)); border.color: Theme.lilac
                    }
                    Glow { visible: !!gr.modelData.head; x: win.px(14) + gr.modelData.col * graph.laneW - width / 2; y: parent.height / 2 - width / 2; width: win.px(48); color: Theme.peri2; strength: 0.5; falloff: 1 }
                    Text {
                        x: win.px(80); anchors.verticalCenter: parent.verticalCenter
                        width: refsRow.x - x - win.px(10); elide: Text.ElideRight
                        text: gr.modelData.subject
                        font.family: Theme.display; font.weight: gr.modelData.head ? Font.Bold : Font.Medium; font.pixelSize: win.px(13.5); font.letterSpacing: -win.px(13.5) * 0.02; color: Theme.glow
                    }
                    Row {
                        id: refsRow
                        anchors.right: shaT.left; anchors.rightMargin: win.px(10); anchors.verticalCenter: parent.verticalCenter
                        spacing: win.px(4)
                        Repeater {
                            model: {
                                const refs = gr.modelData.refs || []
                                const head = refs.find(r => r.kind === "head"), cur = refs.find(r => r.current)
                                const out = []
                                if (head) out.push({ name: cur ? "HEAD → " + cur.name : "HEAD", kind: "head" })
                                for (const r of refs) if (r.kind !== "head" && !(head && r.current)) out.push(r)
                                return out.slice(0, 2)
                            }
                            Rectangle {
                                id: chip
                                required property var modelData
                                width: Math.min(win.px(130), ct.implicitWidth + win.px(12)); height: win.px(18)
                                color: chip.modelData.kind === "head" ? Theme.glow : "transparent"
                                border.width: 1
                                border.color: chip.modelData.kind === "remote" ? Theme.lilac : chip.modelData.kind === "tag" ? Theme.muted : Theme.glow
                                Text { id: ct; anchors.centerIn: parent; width: Math.min(implicitWidth, parent.width - win.px(8)); elide: Text.ElideRight; text: chip.modelData.name; font.family: Theme.mono; font.pixelSize: win.px(9.5); color: chip.modelData.kind === "head" ? Theme.ink : chip.modelData.kind === "remote" ? Theme.lilac : chip.modelData.kind === "tag" ? Theme.muted : Theme.glow }
                            }
                        }
                    }
                    Text { id: shaT; anchors.right: whenT.left; anchors.rightMargin: win.px(16); anchors.verticalCenter: parent.verticalCenter; text: gr.modelData.short; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft2 }
                    Text { id: whenT; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: win.px(48); horizontalAlignment: Text.AlignRight; text: gr.modelData.when; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft2 }
                    MouseArea { anchors.fill: parent; onClicked: { app.pane = "graph"; app.rowSel = gr.index; keys.forceActiveFocus() } onDoubleClicked: app.openDiff() }
                }
            }
        }

        // ---------- right: changes / branch ----------
        Item {
            id: right
            x: win.px(983); y: win.px(168); width: win.px(400); height: win.px(596)
            Row {
                spacing: win.px(22)
                Repeater {
                    model: [["CHANGES", !app.showSim], ["BRANCH" + (app.leftCur && app.leftCur.kind !== "stash" && !app.leftCur.current ? " · " + app.leftCur.name : ""), app.showSim]]
                    Column {
                        id: tb
                        required property var modelData
                        spacing: win.px(6)
                        Text { text: tb.modelData[0]; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: tb.modelData[1] ? Theme.glow : Theme.muted }
                        Rectangle { width: parent.width; height: Math.max(1, win.px(1.5)); color: tb.modelData[1] ? Theme.glow : "transparent" }
                    }
                }
            }

            // CHANGES
            Item {
                visible: !app.showSim
                y: win.px(30); width: parent.width; height: parent.height - y
                Flickable {
                    id: filesF
                    width: parent.width; height: Math.min(filesCol.height, win.px(240))
                    contentHeight: filesCol.height; clip: true; boundsBehavior: Flickable.StopAtBounds
                    Column {
                        id: filesCol
                        width: parent.width
                        Text {
                            visible: app.files.length === 0
                            topPadding: win.px(10)
                            text: "nothing changed"; font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(20); color: Theme.soft
                        }
                        Repeater {
                            model: app.files
                            Column {
                                id: fr
                                required property var modelData
                                required property int index
                                readonly property var prev: index > 0 ? app.files[index - 1] : null
                                readonly property bool chosen: (app.pane === "changes") && app.fileSel === index
                                onChosenChanged: if (chosen) filesF.contentY = Math.max(0, Math.min(y, filesF.contentHeight - filesF.height))
                                width: filesCol.width
                                Text {
                                    visible: !fr.prev || fr.prev.list !== fr.modelData.list
                                    topPadding: fr.index ? win.px(12) : win.px(4); bottomPadding: win.px(4)
                                    text: fr.modelData.list.toUpperCase() + " · " + app.files.filter(f => f.list === fr.modelData.list).length
                                    font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: fr.modelData.list === "conflict" ? Theme.alarmSoft : Theme.muted
                                }
                                Rectangle {
                                    width: parent.width; height: win.px(30)
                                    color: fr.chosen ? Qt.alpha(Theme.peri, 0.2) : "transparent"
                                    MouseArea { anchors.fill: parent; onClicked: { app.pane = "changes"; app.fileSel = fr.index; keys.forceActiveFocus() } onDoubleClicked: app.openDiff() }
                                    Text { x: win.px(2); anchors.verticalCenter: parent.verticalCenter; text: fr.modelData.code; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.soft }
                                    Text { x: win.px(26); anchors.verticalCenter: parent.verticalCenter; width: parent.width - x - win.px(150); elide: Text.ElideLeft; text: fr.modelData.path; font.family: Theme.mono; font.pixelSize: win.px(11.5); color: Theme.glow }
                                    Text { anchors.right: sb.left; anchors.rightMargin: win.px(8); anchors.verticalCenter: parent.verticalCenter; text: fr.modelData.list === "new" ? "new" : app.nm(fr.modelData.path); font.family: Theme.mono; font.pixelSize: win.px(9.5); color: Theme.soft2 }
                                    Rectangle {
                                        id: sb
                                        anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                        width: win.px(70); height: win.px(24); color: sbm.containsMouse ? Theme.hover : "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                                        Text { anchors.centerIn: parent; text: fr.modelData.list === "staged" ? "unstage" : "stage"; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.glow }
                                        MouseArea { id: sbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: { app.fileSel = fr.index; app.toggleStage() } }
                                    }
                                }
                            }
                        }
                    }
                }
                Text {
                    y: filesF.height + win.px(12)
                    text: app.fileCur && app.fileCur.list === "conflict" ? "⏎ resolves the conflicts · s marks it resolved" : "s stages / unstages · a stages all · ⏎ diff (lines) · b blame"
                    font.family: Theme.mono; font.pixelSize: win.px(9.5); color: Theme.muted
                }
                // commit box
                Rectangle {
                    y: filesF.height + win.px(36); width: parent.width; height: win.px(126)
                    color: "transparent"; border.width: 1; border.color: app.pane === "commit" ? Theme.glow : Qt.alpha(Theme.glow, 0.45)
                    Text { x: win.px(13); y: win.px(18); text: "COMMIT MESSAGE"; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.muted }
                    TextInput {
                        id: msgField
                        x: win.px(13); y: win.px(38); width: parent.width - win.px(26); height: win.px(30)
                        verticalAlignment: TextInput.AlignVCenter; clip: true
                        font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(18); font.letterSpacing: -win.px(18) * 0.02
                        color: Theme.glow; selectionColor: Theme.peri
                        onActiveFocusChanged: if (activeFocus) app.pane = "commit"
                        Keys.onPressed: (e) => {
                            if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && (e.modifiers & Qt.ControlModifier)) app.commit()
                            else if (e.key === Qt.Key_Escape || e.key === Qt.Key_Tab) { app.pane = "changes"; keys.forceActiveFocus() }
                            else return
                            e.accepted = true
                        }
                    }
                    Text { x: msgField.x; anchors.verticalCenter: msgField.verticalCenter; visible: !msgField.text; text: app.st && app.st.staged.length ? "what this commit does" : "stage something first"; font: msgField.font; color: Qt.alpha(Theme.peri2, 0.55) }
                    Rectangle { x: win.px(13); y: win.px(70); width: parent.width - win.px(26); height: 1; color: Qt.alpha(Theme.glow, 0.3) }
                    Text {
                        x: win.px(13); y: win.px(92)
                        text: !app.st || !app.st.staged.length ? "nothing staged" : !app.scanRes ? "secrets scan …" : app.scanRes.count ? "secrets scan ⚠ " + app.scanRes.count + " possible hit(s)" : "secrets scan ✓ nothing sensitive leaves"
                        font.family: Theme.mono; font.pixelSize: win.px(10); color: app.scanRes && app.scanRes.count ? Theme.alarmSoft : Theme.soft2
                    }
                    Rectangle {
                        anchors.right: parent.right; anchors.rightMargin: win.px(13); y: win.px(80)
                        width: win.px(124); height: win.px(34)
                        color: cbm.containsMouse ? Theme.lilac : Theme.glow
                        opacity: app.st && app.st.staged.length ? 1 : 0.4
                        Text { anchors.centerIn: parent; text: "commit · ctrl ⏎"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(13); color: Theme.ink }
                        MouseArea { id: cbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: app.commit() }
                    }
                }
            }

            // BRANCH: merge simulation
            Column {
                visible: app.showSim
                y: win.px(36); width: parent.width
                spacing: win.px(10)
                Text { text: "MERGE SIMULATION · NOTHING IS TOUCHED"; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.muted }
                Text {
                    width: parent.width; elide: Text.ElideMiddle
                    text: (app.leftCur ? app.leftCur.name : "") + " → " + (app.st ? app.st.head : "")
                    font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(32); font.letterSpacing: -win.px(32) * 0.04; color: Theme.glow
                }
                Text { visible: !app.sim; text: "simulating…"; font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(18); color: Theme.soft }
                Row {
                    visible: !!app.sim && !!app.sim.incoming
                    spacing: win.px(8)
                    Repeater {
                        model: app.sim ? [["FAST-FORWARD", app.sim.kind === "ff" ? "yes" : "no", false],
                                          ["COMING IN", (app.sim.incomingCount || (app.sim.incoming || []).length) + " commits", false],
                                          ["CONFLICTS", (app.sim.conflicts || []).length ? app.sim.conflicts.length + " likely" : "none", (app.sim.conflicts || []).length > 0]] : []
                        Rectangle {
                            id: box
                            required property var modelData
                            width: (right.width - 2 * win.px(8)) / 3; height: win.px(64)
                            color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.45)
                            Text { x: win.px(10); y: win.px(12); text: box.modelData[0]; font.family: Theme.mono; font.pixelSize: win.px(9.5); color: Theme.muted }
                            Text { x: win.px(10); y: win.px(28); text: box.modelData[1]; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(21); font.letterSpacing: -win.px(21) * 0.04; color: box.modelData[2] ? Theme.alarmSoft : Theme.glow }
                        }
                    }
                }
                Text {
                    visible: !!app.sim
                    width: parent.width; wrapMode: Text.WordWrap
                    text: app.sim ? app.sim.summary : ""
                    font.family: Theme.serif; font.pixelSize: win.px(18); lineHeight: 1.1; color: Theme.glow
                }
                Text { visible: !!app.sim && (app.sim.incoming || []).length > 0; text: "COMMITS THAT COME IN"; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.muted }
                Repeater {
                    model: app.sim ? (app.sim.incoming || []).slice(0, 6) : []
                    Row {
                        id: ic
                        required property var modelData
                        spacing: win.px(10)
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: win.px(9); height: width; radius: width / 2; color: "transparent"; border.width: 1; border.color: Theme.lilac }
                        Text { text: ic.modelData.subject; width: right.width - win.px(30); elide: Text.ElideRight; font.family: Theme.display; font.pixelSize: win.px(13); color: Theme.glow }
                    }
                }
                Row {
                    visible: !!app.sim && app.sim.kind !== "merged" && app.sim.kind !== "unrelated"
                    spacing: win.px(6)
                    topPadding: win.px(4)
                    SBtn { label: "m merge into " + (app.st ? app.st.head : "") + "…"; onClicked: app.mergeSel() }
                    SBtn { visible: app.leftCur && app.leftCur.kind === "local"; label: "⏎ checkout"; onClicked: app.leftEnter() }
                }
            }
        }

        Rectangle { y: win.px(776); width: parent.width; height: 1; color: Theme.hairline }
        // footer
        Text {
            x: win.px(25); y: win.px(796)
            text: app.toast || (app.st ? [app.st.fetched ? "fetched " + app.st.fetched : "", (app.st.conflicted || []).length ? app.st.conflicted.length + " conflicts" : "no conflicts", "stash " + app.stashes.length].filter(s => s).join(" · ") : "")
            font.family: Theme.mono; font.pixelSize: win.px(10.5); color: app.toast ? Theme.glow : Theme.soft2
        }
        Text {
            anchors.right: parent.right; anchors.rightMargin: win.px(25); y: win.px(796)
            text: (app.undo ? "ctrl z undo " + app.undo.label + " · " : "") + ". actions · u recovery · c commit · tab panes · esc close"
            font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.soft2
        }

        // ---------- picker ----------
        Rectangle {
            visible: !app.repo
            anchors.fill: parent
            color: Theme.ink
            Text { x: win.px(25); y: win.px(48); text: "[REPO] NOT IN ONE · PICK"; font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(2); color: Theme.muted }
            Text { x: win.px(23); y: win.px(58); text: "open a repo"; font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(52); font.letterSpacing: -win.px(52) * 0.05; color: Theme.glow }
            Column {
                x: win.px(25); y: win.px(160); width: win.px(700)
                Repeater {
                    model: app.known
                    Rectangle {
                        id: kr
                        required property string modelData
                        required property int index
                        width: parent.width; height: win.px(30)
                        color: app.pickSel === index ? Qt.alpha(Theme.peri, 0.22) : "transparent"
                        Text { x: win.px(8); width: win.px(240); elide: Text.ElideRight; anchors.verticalCenter: parent.verticalCenter; text: kr.modelData.split("/").pop(); font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(14); color: Theme.glow }
                        Text { x: win.px(260); anchors.verticalCenter: parent.verticalCenter; text: kr.modelData.replace(Sys.home, "~"); font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.muted }
                        MouseArea { anchors.fill: parent; onClicked: app.pick(kr.index) }
                    }
                }
            }
            Text { x: win.px(25); y: win.px(796); text: "↑ ↓ pick · ⏎ open · esc close"; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.soft2 }
        }

        // ---------- tool overlay: diff · blame · recovery · conflicts · rewrite ----------
        Rectangle {
            id: ov
            visible: app.tool !== ""
            x: win.px(279); y: win.px(160); width: parent.width - x - win.px(25); height: win.px(606)
            color: Theme.night; border.width: 1; border.color: Theme.panelBorder
            readonly property string hint: ({
                diff: app.diff && app.diff.kind === "work" ? "↑ ↓ line · n next hunk · space pick lines · s stage · x discard · b blame · esc"
                    : app.diff && app.diff.kind === "staged" ? "↑ ↓ line · n next hunk · space pick lines · s unstage · b blame · esc"
                    : app.diff && app.diff.kind === "untracked" ? "↑ ↓ scroll · s stage the file · esc" : "↑ ↓ scroll · esc",
                blame: "↑ ↓ line · ⏎ that commit · esc",
                reflog: "↑ ↓ · ⏎ go back here · d details · esc",
                conflict: "↑ ↓ conflict · o ours · t theirs · b both · ← → · w write · ⇧o ⇧t whole file · esc",
                rewrite: app.rwEditing ? "⏎ keep the message · esc cancel" : "↑ ↓ · ← → keep / reword / squash / drop · ⇧↑ ⇧↓ move · ⏎ message · ctrl ⏎ apply · esc",
                menu: app.inputQ ? "⏎ ok · esc cancel" : "a letter or ⏎ runs it · esc",
                compare: "↑ ↓ · ⏎ the diff of that file · esc", filelog: "↑ ↓ · ⏎ that commit · esc", newfiles: "↑ ↓ · ⏎ track it · esc"
            })[app.tool] || ""
            readonly property string title: ({
                diff: app.diff ? app.diff.title : "",
                blame: "blame · " + app.blamePath,
                reflog: "recovery · where HEAD has been",
                conflict: app.conf ? "conflicts · " + app.conf.path + " · " + app.conflictIds.length : "",
                rewrite: "rewrite history · " + app.plan.length + " commit(s), oldest first"
            })[app.tool] || app.listTitle
            Text { x: win.px(16); y: win.px(14); width: parent.width - hintT.width - win.px(48); elide: Text.ElideMiddle; text: ov.title; font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(15); color: Theme.glow }
            Text { id: hintT; anchors.right: parent.right; anchors.rightMargin: win.px(16); y: win.px(16); text: ov.hint; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.muted }

            // diff (and a commit's details)
            ListView {
                id: diffList
                visible: app.tool === "diff"
                x: win.px(16); y: win.px(44); width: parent.width - win.px(32); height: parent.height - y - win.px(12)
                clip: true; boundsBehavior: Flickable.StopAtBounds
                model: app.diff ? app.diff.lines : []
                currentIndex: app.cur
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                delegate: Rectangle {
                    id: dl
                    required property var modelData
                    required property int index
                    readonly property bool here: app.cur === dl.index && !!app.diff && !!app.diff.kind
                    width: diffList.width; height: dt.height
                    color: dl.modelData.t === "+" ? Qt.alpha(Theme.peri, 0.18) : dl.modelData.t === "-" ? Qt.alpha(Theme.alarm, 0.12) : "transparent"
                    Rectangle { anchors.fill: parent; visible: dl.here; color: "transparent"; border.width: 1; border.color: Theme.glow }
                    Rectangle { visible: !!app.dsel[dl.index]; width: win.px(3); height: parent.height; color: Theme.glow }
                    Text {
                        id: dt
                        x: win.px(8); width: parent.width - x; wrapMode: Text.WrapAnywhere
                        text: (dl.modelData.t === "@" ? "" : dl.modelData.t + " ") + dl.modelData.s
                        font.family: Theme.mono; font.pixelSize: win.px(11); lineHeight: 1.25
                        color: dl.modelData.t === "@" ? Theme.lilac : dl.modelData.t === "-" ? Theme.alarmSoft : Theme.glow
                    }
                    MouseArea { anchors.fill: parent; onClicked: app.cur = dl.index }
                }
            }
            // blame
            ListView {
                id: blameList
                visible: app.tool === "blame"
                x: win.px(16); y: win.px(44); width: parent.width - win.px(32); height: parent.height - y - win.px(12)
                clip: true; boundsBehavior: Flickable.StopAtBounds
                model: app.tool === "blame" ? app.blameD : []
                currentIndex: app.cur
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                delegate: Rectangle {
                    id: bl
                    required property var modelData
                    required property int index
                    readonly property bool first: bl.index === 0 || app.blameD[bl.index - 1].full !== bl.modelData.full
                    width: blameList.width; height: win.px(17)
                    color: app.cur === bl.index ? Qt.alpha(Theme.peri, 0.22) : "transparent"
                    Text { width: win.px(64); anchors.verticalCenter: parent.verticalCenter; visible: bl.first; text: bl.modelData.sha.startsWith("0000000") ? "local" : bl.modelData.sha; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.lilac }
                    Text { x: win.px(66); width: win.px(190); anchors.verticalCenter: parent.verticalCenter; visible: bl.first; elide: Text.ElideRight; text: (bl.modelData.sha.startsWith("0000000") ? "your change" : bl.modelData.author.replace(/ <.*$/, "")) + " · " + bl.modelData.when; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft2 }
                    Text { x: win.px(262); width: win.px(36); horizontalAlignment: Text.AlignRight; anchors.verticalCenter: parent.verticalCenter; text: bl.index + 1; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.muted }
                    Text { x: win.px(310); width: parent.width - x; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; textFormat: Text.PlainText; text: bl.modelData.s; font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.glow }
                    Rectangle { visible: bl.first && bl.index > 0; width: parent.width; height: 1; color: Theme.hairline }
                    MouseArea { anchors.fill: parent; onClicked: app.cur = bl.index; onDoubleClicked: app.openCommit(bl.modelData.full) }
                }
            }
            // recovery (reflog)
            ListView {
                id: reflogList
                visible: app.tool === "reflog"
                x: win.px(16); y: win.px(44); width: parent.width - win.px(32); height: parent.height - y - win.px(12)
                clip: true; boundsBehavior: Flickable.StopAtBounds
                model: app.tool === "reflog" ? app.reflogD : []
                currentIndex: app.cur
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                delegate: Rectangle {
                    id: rl
                    required property var modelData
                    required property int index
                    width: reflogList.width; height: win.px(34)
                    color: app.cur === rl.index ? Qt.alpha(Theme.peri, 0.22) : "transparent"
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hairline }
                    Rectangle { x: win.px(8); anchors.verticalCenter: parent.verticalCenter; width: win.px(10); height: width; radius: width / 2; color: rl.modelData.current ? Theme.glow : "transparent"; border.width: 1; border.color: Theme.lilac }
                    Text { x: win.px(30); width: win.px(58); anchors.verticalCenter: parent.verticalCenter; text: rl.modelData.when; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft2 }
                    Text { x: win.px(92); width: win.px(110); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: rl.modelData.op; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.lilac }
                    Text { x: win.px(206); width: parent.width - x - win.px(90); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: rl.modelData.detail || rl.modelData.subject; font.family: Theme.display; font.pixelSize: win.px(13.5); color: Theme.glow }
                    Text { anchors.right: parent.right; anchors.rightMargin: win.px(8); anchors.verticalCenter: parent.verticalCenter; text: rl.modelData.current ? "now" : rl.modelData.short; font.family: Theme.mono; font.pixelSize: win.px(10); color: rl.modelData.current ? Theme.glow : Theme.soft2 }
                    MouseArea { anchors.fill: parent; onClicked: app.cur = rl.index; onDoubleClicked: app.restore(rl.modelData) }
                }
            }
            // conflicts
            Flickable {
                id: confF
                visible: app.tool === "conflict"
                x: win.px(16); y: win.px(44); width: parent.width - win.px(32); height: parent.height - y - win.px(12)
                clip: true; boundsBehavior: Flickable.StopAtBounds
                contentHeight: confCol.height
                Column {
                    id: confCol
                    width: confF.width
                    spacing: win.px(8)
                    Repeater {
                        model: app.tool === "conflict" && app.conf ? app.conf.segments : []
                        Item {
                            id: sg
                            required property var modelData
                            readonly property bool isC: sg.modelData.kind === "conflict"
                            readonly property int ci: isC ? app.conflictIds.indexOf(sg.modelData.id) : -1
                            readonly property bool here: isC && app.cur === ci
                            readonly property string pick: isC ? (app.choices[sg.modelData.id] || "") : ""
                            onHereChanged: if (here) confF.contentY = Math.max(0, Math.min(y - win.px(40), confF.contentHeight - confF.height))
                            width: confCol.width
                            height: isC ? cBox.height : ctx.height
                            Text {   // context: the few lines around, dim
                                id: ctx
                                visible: !sg.isC
                                width: parent.width; textFormat: Text.PlainText; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                readonly property var ls: sg.isC ? [] : sg.modelData.lines
                                text: ls.length <= 6 ? ls.join("\n") : ls.slice(0, 2).join("\n") + "\n   … " + (ls.length - 4) + " lines …\n" + ls.slice(-2).join("\n")
                                font.family: Theme.mono; font.pixelSize: win.px(10.5); lineHeight: 1.2; color: Theme.muted
                            }
                            Column {
                                id: cBox
                                visible: sg.isC
                                width: parent.width
                                spacing: win.px(4)
                                Text { text: "CONFLICT " + (sg.ci + 1) + (sg.pick ? " · " + sg.pick.toUpperCase() : " · open"); font.family: Theme.mono; font.pixelSize: win.px(10); font.letterSpacing: win.px(1.5); color: sg.here ? Theme.glow : Theme.muted }
                                Row {
                                    width: parent.width
                                    spacing: win.px(8)
                                    Repeater {
                                        model: sg.isC ? [["ours", app.st && app.st.state.ours ? app.st.state.ours : sg.modelData.oursLabel, sg.modelData.ours], ["theirs", app.st && app.st.state.theirs ? app.st.state.theirs : sg.modelData.theirsLabel, sg.modelData.theirs]] : []
                                        Rectangle {
                                            id: side
                                            required property var modelData
                                            readonly property bool taken: sg.pick === side.modelData[0] || sg.pick === "both"
                                            width: (cBox.width - win.px(8)) / 2; height: sideCol.height + win.px(16)
                                            color: side.taken ? Qt.alpha(Theme.peri, 0.2) : "transparent"
                                            border.width: 1; border.color: side.taken ? Theme.glow : sg.here ? Qt.alpha(Theme.glow, 0.55) : Qt.alpha(Theme.glow, 0.25)
                                            Column {
                                                id: sideCol
                                                x: win.px(10); y: win.px(8); width: parent.width - win.px(20)
                                                spacing: win.px(4)
                                                Text { width: parent.width; elide: Text.ElideRight; text: side.modelData[0].toUpperCase() + " · " + side.modelData[1]; font.family: Theme.mono; font.pixelSize: win.px(9.5); color: Theme.soft }
                                                Text {
                                                    width: parent.width; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere; maximumLineCount: 14; elide: Text.ElideRight
                                                    text: side.modelData[2].length ? side.modelData[2].join("\n") : "(nothing)"
                                                    font.family: Theme.mono; font.pixelSize: win.px(11); lineHeight: 1.2; color: Theme.glow
                                                }
                                            }
                                            MouseArea { anchors.fill: parent; onClicked: { app.cur = sg.ci; app.choose(side.modelData[0]) } }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
            // lists: actions, compare, file history, new files
            ListView {
                id: listV
                visible: app.tool === "menu" || app.tool === "compare" || app.tool === "filelog" || app.tool === "newfiles"
                x: win.px(16); y: win.px(44); width: parent.width - win.px(32); height: parent.height - y - win.px(12) - (app.inputQ ? win.px(60) : 0)
                clip: true; boundsBehavior: Flickable.StopAtBounds
                model: visible ? app.listD : []
                currentIndex: app.cur
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                delegate: Rectangle {
                    id: lr
                    required property var modelData
                    required property int index
                    width: listV.width; height: win.px(36)
                    color: app.cur === lr.index ? Qt.alpha(Theme.peri, 0.22) : lrm.containsMouse ? Theme.hover : "transparent"
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hairline }
                    Rectangle {
                        visible: !!lr.modelData.k
                        x: win.px(8); anchors.verticalCenter: parent.verticalCenter; width: win.px(24); height: win.px(22)
                        color: "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                        Text { anchors.centerIn: parent; text: lr.modelData.k; font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: win.px(10.5); color: Theme.glow }
                    }
                    Text {
                        id: lmain
                        x: lr.modelData.k ? win.px(44) : win.px(8); anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, parent.width - x - win.px(260)); elide: Text.ElideMiddle
                        text: lr.modelData.main
                        font.family: app.tool === "compare" || app.tool === "newfiles" ? Theme.mono : Theme.display; font.pixelSize: win.px(app.tool === "compare" || app.tool === "newfiles" ? 11.5 : 14); color: Theme.glow
                    }
                    Text { x: lmain.x + lmain.width + win.px(14); width: parent.width - x - win.px(150); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: lr.modelData.sub; font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(14); color: Theme.soft }
                    Text { anchors.right: parent.right; anchors.rightMargin: win.px(8); anchors.verticalCenter: parent.verticalCenter; text: lr.modelData.right; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft2 }
                    MouseArea { id: lrm; anchors.fill: parent; hoverEnabled: true; onClicked: app.cur = lr.index; onDoubleClicked: app.runItem(lr.index) }
                }
            }
            Text { visible: listV.visible && !app.listD.length; x: win.px(16); y: win.px(50); text: "nothing here"; font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(20); color: Theme.soft }
            Rectangle {
                visible: !!app.inputQ
                x: win.px(16); width: parent.width - win.px(32); height: win.px(48); anchors.bottom: parent.bottom; anchors.bottomMargin: win.px(12)
                color: "transparent"; border.width: 1; border.color: Theme.glow
                Text { x: win.px(12); y: win.px(6); text: app.inputQ ? app.inputQ.label.toUpperCase() : ""; font.family: Theme.mono; font.pixelSize: win.px(9.5); font.letterSpacing: win.px(1.5); color: Theme.muted }
                TextInput {
                    id: promptField
                    x: win.px(12); y: win.px(20); width: parent.width - win.px(24); height: win.px(22)
                    clip: true; font.family: Theme.display; font.weight: Font.Bold; font.pixelSize: win.px(15); color: Theme.glow; selectionColor: Theme.peri
                    Connections { target: app; function onInputQChanged() { if (app.inputQ) { promptField.text = app.inputQ.value; promptField.selectAll(); promptField.forceActiveFocus() } } }
                    Keys.onPressed: (e) => {
                        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                            const q = app.inputQ, v = text.trim()
                            if (!q || (!v && !q.label.includes("optional"))) { e.accepted = true; return }
                            app.inputQ = null; app.tool = ""; keys.forceActiveFocus(); q.run(v)
                        } else if (e.key === Qt.Key_Escape) { app.inputQ = null; app.tool = ""; keys.forceActiveFocus() }
                        else return
                        e.accepted = true
                    }
                }
            }
            // rewrite
            Item {
                visible: app.tool === "rewrite"
                x: win.px(16); y: win.px(44); width: parent.width - win.px(32); height: parent.height - y - win.px(12)
                Text {
                    visible: !!app.rw && !!app.rw.error
                    width: parent.width; wrapMode: Text.WordWrap
                    text: app.rw && app.rw.error ? app.rw.error : ""
                    font.family: Theme.serif; font.italic: true; font.pixelSize: win.px(20); color: Theme.soft
                }
                Text {
                    visible: !!app.rw && !!app.rw.anyPushed
                    width: parent.width; wrapMode: Text.WordWrap
                    text: "Some of these commits are already pushed: rewriting them would need a force push, so it is refused here."
                    font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.alarmSoft
                }
                ListView {
                    id: rwList
                    y: app.rw && app.rw.anyPushed ? win.px(24) : 0; width: parent.width; height: parent.height - y - win.px(30)
                    clip: true; boundsBehavior: Flickable.StopAtBounds
                    model: app.tool === "rewrite" ? app.plan : []
                    currentIndex: app.cur
                    onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                    delegate: Rectangle {
                        id: rr
                        required property var modelData
                        required property int index
                        readonly property bool here: app.cur === rr.index
                        width: rwList.width; height: win.px(38)
                        color: rr.here ? Qt.alpha(Theme.peri, 0.22) : "transparent"
                        opacity: rr.modelData.op === "drop" ? 0.45 : 1
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: Theme.hairline }
                        Rectangle {
                            x: win.px(8); anchors.verticalCenter: parent.verticalCenter
                            width: win.px(74); height: win.px(22)
                            color: rr.modelData.op === "pick" ? "transparent" : Theme.glow; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
                            Text { anchors.centerIn: parent; text: app.opNames[rr.modelData.op]; font.family: Theme.mono; font.pixelSize: win.px(10); color: rr.modelData.op === "pick" ? Theme.glow : Theme.ink }
                        }
                        Text { x: win.px(94); width: win.px(70); anchors.verticalCenter: parent.verticalCenter; text: rr.modelData.short; font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft2 }
                        Text {
                            visible: !(rr.here && app.rwEditing)
                            x: win.px(166); width: parent.width - x - win.px(70); anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight
                            text: rr.modelData.op === "reword" && rr.modelData.msg ? rr.modelData.msg : rr.modelData.subject
                            font.family: Theme.display; font.pixelSize: win.px(13.5); font.strikeout: rr.modelData.op === "drop"; color: Theme.glow
                        }
                        TextInput {
                            id: rwMsg
                            visible: rr.here && app.rwEditing
                            x: win.px(166); width: parent.width - x - win.px(70); anchors.verticalCenter: parent.verticalCenter
                            clip: true; font.family: Theme.display; font.pixelSize: win.px(13.5); color: Theme.glow; selectionColor: Theme.peri
                            onVisibleChanged: if (visible) { text = rr.modelData.msg || rr.modelData.subject; selectAll(); forceActiveFocus() }
                            Keys.onPressed: (e) => {
                                if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                                    const p = app.plan.slice(), c = Object.assign({}, p[rr.index]); c.msg = text.trim(); c.op = c.msg && c.msg !== c.subject ? "reword" : c.op
                                    p[rr.index] = c; app.plan = p; app.rwEditing = false; keys.forceActiveFocus()
                                } else if (e.key === Qt.Key_Escape) { app.rwEditing = false; keys.forceActiveFocus() }
                                else return
                                e.accepted = true
                            }
                        }
                        Text { anchors.right: parent.right; anchors.rightMargin: win.px(8); anchors.verticalCenter: parent.verticalCenter; text: rr.modelData.pushed ? "pushed" : rr.modelData.when; font.family: Theme.mono; font.pixelSize: win.px(10); color: rr.modelData.pushed ? Theme.alarmSoft : Theme.soft2 }
                        MouseArea { anchors.fill: parent; onClicked: { app.cur = rr.index; keys.forceActiveFocus() } }
                    }
                }
                Text {
                    anchors.bottom: parent.bottom
                    width: parent.width; wrapMode: Text.WordWrap
                    text: "keep leaves a commit · reword changes its message · squash melts it into the one above (keeps that message) · drop removes it. Nothing changes until ctrl ⏎."
                    font.family: Theme.mono; font.pixelSize: win.px(9.5); color: Theme.muted
                }
            }
        }

        // ---------- confirmation bar ----------
        Rectangle {
            visible: !!app.confirmQ
            x: 0; y: win.px(776); width: parent.width; height: parent.height - y
            color: Theme.glow
            Text {
                x: win.px(25); anchors.verticalCenter: parent.verticalCenter; width: parent.width - win.px(220); elide: Text.ElideRight
                text: app.confirmQ ? app.confirmQ.text : ""
                font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(15); font.letterSpacing: -win.px(15) * 0.03; color: Theme.ink
            }
            Row {
                anchors.right: parent.right; anchors.rightMargin: win.px(25); anchors.verticalCenter: parent.verticalCenter
                spacing: win.px(6)
                Rectangle {
                    width: win.px(60); height: win.px(30); color: Theme.ink
                    Text { anchors.centerIn: parent; text: "⏎ yes"; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.glow }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { const q = app.confirmQ; app.confirmQ = null; q.run() } }
                }
                Rectangle {
                    width: win.px(66); height: win.px(30); color: "transparent"; border.width: 1; border.color: Theme.ink
                    Text { anchors.centerIn: parent; text: "esc no"; font.family: Theme.mono; font.pixelSize: win.px(10.5); color: Theme.ink }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: app.confirmQ = null }
                }
            }
        }

        // ---------- askpass: "□ passphrase?" over the dimmed viewer ----------
        Rectangle {
            id: passLayer
            anchors.fill: parent
            z: 50
            visible: opacity > 0
            opacity: app.pass ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: 180 } }
            color: Qt.alpha(Theme.ink, 0.94)
            readonly property var lab: app.passLabel(app.pass ? app.pass.prompt : "")
            readonly property bool host: lab.k === "NEW HOST"
            MouseArea { anchors.fill: parent; hoverEnabled: true }   // blocks the viewer behind
            onVisibleChanged: if (visible && app.pass) { passIn.text = ""; passIn.forceActiveFocus() }
            Connections { target: app; function onPassChanged() { if (app.pass) { passIn.text = ""; passIn.forceActiveFocus() } } }
            Column {
                anchors.centerIn: parent
                spacing: win.px(14)
                Text {
                    text: passLayer.lab.k + (passLayer.lab.v ? " · " + passLayer.lab.v : "") + " · " + (app.actTag || "git")
                    font.family: Theme.mono; font.pixelSize: win.px(10.5); font.letterSpacing: win.px(1.5); color: Theme.muted
                }
                Text {
                    visible: passLayer.host
                    width: win.px(520); wrapMode: Text.WordWrap
                    text: app.pass ? app.pass.prompt.trim() : ""
                    font.family: Theme.mono; font.pixelSize: win.px(11); color: Theme.soft
                }
                Rectangle {
                    width: win.px(420); height: win.px(54)
                    color: "transparent"; border.width: 1
                    border.color: app.passFail ? Theme.alarmSoft : passIn.activeFocus ? Theme.glow : Qt.alpha(Theme.glow, 0.4)
                    Text {
                        x: win.px(16); anchors.verticalCenter: parent.verticalCenter
                        visible: passIn.text === ""
                        text: passLayer.host ? "□ trust this host?" : "□ " + (app.passFail || passLayer.lab.hint + "?")
                        font.family: Theme.display; font.weight: Font.ExtraBold; font.pixelSize: win.px(20); font.letterSpacing: -win.px(20) * 0.03
                        color: app.passFail ? Theme.alarmSoft : Qt.alpha(Theme.glow, 0.45)
                    }
                    TextInput {
                        id: passIn
                        x: win.px(16); width: parent.width - win.px(32); anchors.verticalCenter: parent.verticalCenter
                        opacity: passLayer.host ? 0 : 1   // not visible:false — it still takes ⏎ / Esc for a host question
                        clip: true
                        echoMode: app.pass && app.pass.secret ? TextInput.Password : TextInput.Normal
                        passwordCharacter: "•"
                        font.family: Theme.mono; font.pixelSize: win.px(18); color: Theme.glow; selectionColor: Theme.peri
                        Keys.onPressed: (e) => {
                            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                                if (passLayer.host) app.answer("yes")
                                else if (text !== "") { const v = text; text = ""; app.answer(v) }
                            } else if (e.key === Qt.Key_Escape) { text = ""; app.answer(passLayer.host ? "no" : "") }
                            else return
                            e.accepted = true
                        }
                    }
                }
                Text {
                    text: passLayer.host ? "⏎ trust and continue · esc cancel" : "⏎ " + (app.actTag || "continue") + " · esc cancel · never stored"
                    font.family: Theme.mono; font.pixelSize: win.px(10); color: Theme.soft2
                }
            }
        }

        // ---------- keys ----------
        FocusScope {
            id: keys
            anchors.fill: parent
            focus: true
            z: -1
            Keys.onPressed: (e) => {
                const k = e.key, shift = e.modifiers & Qt.ShiftModifier
                if (!app.repo) {
                    if (k === Qt.Key_Down) app.pickSel = Math.min(app.known.length - 1, app.pickSel + 1)
                    else if (k === Qt.Key_Up) app.pickSel = Math.max(0, app.pickSel - 1)
                    else if (k === Qt.Key_Return || k === Qt.Key_Enter) app.pick(app.pickSel)
                    else if (k === Qt.Key_Escape) Qt.quit()
                    e.accepted = true; return
                }
                if (app.confirmQ) {
                    if (k === Qt.Key_Return || k === Qt.Key_Enter || k === Qt.Key_Y) { const q = app.confirmQ; app.confirmQ = null; q.run() }
                    else if (k === Qt.Key_Escape || k === Qt.Key_N) app.confirmQ = null
                    e.accepted = true; return
                }
                const ctrl = e.modifiers & Qt.ControlModifier
                if (k === Qt.Key_Z && ctrl) { app.doUndo(); e.accepted = true; return }
                if (app.tool) {
                    const t = app.tool
                    const n = t === "diff" ? (app.diff ? app.diff.lines.length : 0) : t === "blame" ? app.blameD.length : t === "reflog" ? app.reflogD.length
                            : t === "conflict" ? app.conflictIds.length : t === "rewrite" ? app.plan.length : app.listD.length
                    const page = Math.max(1, Math.floor(ov.height / win.px(t === "blame" ? 17 : t === "diff" ? 15 : 38)) - 2)
                    const go = (d) => { app.cur = Math.max(0, Math.min(n - 1, app.cur + d)) }
                    if (t === "menu" && e.text && /^[a-zA-Z]$/.test(e.text) && !ctrl) {
                        const i = app.listD.findIndex(x => x.k === e.text)
                        if (i >= 0) app.runItem(i)
                        e.accepted = true; return
                    }
                    if (k === Qt.Key_Escape || k === Qt.Key_Q) app.closeTool()
                    else if (t === "rewrite" && shift && (k === Qt.Key_Up || k === Qt.Key_K)) app.moveRow(-1)
                    else if (t === "rewrite" && shift && (k === Qt.Key_Down || k === Qt.Key_J)) app.moveRow(1)
                    else if (k === Qt.Key_Down || k === Qt.Key_J) go(1)
                    else if (k === Qt.Key_Up || k === Qt.Key_K) go(-1)
                    else if (k === Qt.Key_PageDown) go(page)
                    else if (k === Qt.Key_PageUp) go(-page)
                    else if (k === Qt.Key_Home) app.cur = 0
                    else if (k === Qt.Key_End) go(n)
                    else if (t === "diff") {
                        const L = app.diff ? app.diff.lines : []
                        if (k === Qt.Key_N && !shift) { const i = L.findIndex((l, j) => j > app.cur && l.hunk !== undefined); if (i >= 0) app.cur = Math.min(L.length - 1, i + 1) }
                        else if (k === Qt.Key_N) { let i = -1; for (let j = app.cur - 2; j >= 0; j--) if (L[j].hunk !== undefined) { i = j; break } if (i >= 0) app.cur = i + 1 }
                        else if (k === Qt.Key_Space) { if (app.diff.kind === "work" || app.diff.kind === "staged") app.pickLine(); else go(page) }
                        else if (k === Qt.Key_S) app.hunkAct("stage")
                        else if (k === Qt.Key_X) app.hunkAct("discard")
                        else if (k === Qt.Key_B && app.diff.path && app.diff.kind !== "untracked") app.openBlame(app.diff.path)
                        else if (k === Qt.Key_D) app.closeTool()
                    }
                    else if ((t === "menu" || t === "compare" || t === "filelog" || t === "newfiles") && (k === Qt.Key_Return || k === Qt.Key_Enter)) app.runItem(app.cur)
                    else if (t === "blame" && (k === Qt.Key_Return || k === Qt.Key_Enter)) { const b = app.blameD[app.cur]; if (b && !b.full.startsWith("0000000")) app.openCommit(b.full) }
                    else if (t === "reflog" && (k === Qt.Key_Return || k === Qt.Key_Enter)) app.restore(app.reflogD[app.cur])
                    else if (t === "reflog" && k === Qt.Key_D) { const r = app.reflogD[app.cur]; if (r) app.openCommit(r.sha) }
                    else if (t === "conflict") {
                        if (k === Qt.Key_O && shift) app.takeSide("ours")
                        else if (k === Qt.Key_T && shift) app.takeSide("theirs")
                        else if (k === Qt.Key_O) app.choose("ours")
                        else if (k === Qt.Key_T) app.choose("theirs")
                        else if (k === Qt.Key_B) app.choose("both")
                        else if (k === Qt.Key_Backspace || k === Qt.Key_Delete) app.choose("")
                        else if (k === Qt.Key_Right) app.cycleChoice(1)
                        else if (k === Qt.Key_Left) app.cycleChoice(-1)
                        else if (k === Qt.Key_W || k === Qt.Key_Return || k === Qt.Key_Enter) app.saveConflict()
                    }
                    else if (t === "rewrite") {
                        if ((k === Qt.Key_Return || k === Qt.Key_Enter) && ctrl) app.applyRewrite()
                        else if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (app.plan[app.cur]) app.rwEditing = true }
                        else if (k === Qt.Key_Right || k === Qt.Key_L) app.setOp(1)
                        else if (k === Qt.Key_Left || k === Qt.Key_H) app.setOp(-1)
                    }
                    e.accepted = true; return
                }
                const panes = ["branches", "graph", "changes"]
                const pi = Math.max(0, panes.indexOf(app.pane))
                if (k === Qt.Key_Escape) { if (app.query) { searchField.text = "" } else Qt.quit() }
                else if (k === Qt.Key_Tab) app.pane = panes[(pi + 1) % 3]
                else if (k === Qt.Key_Backtab) app.pane = panes[(pi + 2) % 3]
                else if (k === Qt.Key_C && shift) app.opContinue()
                else if (k === Qt.Key_A && shift) app.opAbort()
                else if (k === Qt.Key_U) app.openReflog()
                else if (k === Qt.Key_Period) app.openMenu()
                else if (app.pane === "changes" && k === Qt.Key_H && app.fileCur && app.fileCur.list !== "new") app.openFilelog(app.fileCur.path)
                else if (k === Qt.Key_F) app.fetch()
                else if (k === Qt.Key_P && shift) app.push()
                else if (k === Qt.Key_P) app.pull()
                else if (k === Qt.Key_C) { app.pane = "commit"; msgField.forceActiveFocus() }
                else if (k === Qt.Key_Slash) { app.pane = "search"; searchField.forceActiveFocus() }
                else if (k === Qt.Key_D) app.openDiff()
                else if (k === Qt.Key_A && app.files.length) app.act("stage-all", "", "stage all")
                else if (k === Qt.Key_R && !shift) app.reload()
                else if (k === Qt.Key_Down || k === Qt.Key_J || k === Qt.Key_Up || k === Qt.Key_K) {
                    const d = (k === Qt.Key_Down || k === Qt.Key_J) ? 1 : -1
                    if (app.pane === "branches") app.leftSel = Math.max(0, Math.min(app.leftItems.length - 1, app.leftSel + d))
                    else if (app.pane === "changes") app.fileSel = Math.max(0, Math.min(app.files.length - 1, app.fileSel + d))
                    else { app.pane = "graph"; app.rowSel = Math.max(0, Math.min(app.shownRows.length - 1, app.rowSel + d)) }
                }
                else if (app.pane === "branches" && (k === Qt.Key_Return || k === Qt.Key_Enter)) app.leftEnter()
                else if (app.pane === "branches" && k === Qt.Key_M) app.mergeSel()
                else if (app.pane === "branches" && k === Qt.Key_X) app.dropStash()
                else if (app.pane === "changes" && k === Qt.Key_S) app.toggleStage()
                else if (app.pane === "changes" && (k === Qt.Key_Return || k === Qt.Key_Enter)) { if (app.fileCur && app.fileCur.list === "conflict") app.openConflict(app.fileCur.path); else app.openDiff() }
                else if (app.pane === "changes" && k === Qt.Key_B && app.fileCur && app.fileCur.list !== "new") app.openBlame(app.fileCur.path)
                else if (app.pane === "graph" && k === Qt.Key_E) app.openRewrite(app.shownRows[app.rowSel])
                else if (app.pane === "graph" && (k === Qt.Key_Return || k === Qt.Key_Enter)) app.openDiff()
                else return
                e.accepted = true
            }
        }
        Connections { target: app; function onPaneChanged() { if (app.pane !== "commit" && app.pane !== "search") keys.forceActiveFocus() } }
    }

    component HBtn: Rectangle {
        id: hb
        property string k
        property string label
        property bool on: false
        signal clicked()
        readonly property real u: win.u
        width: hbr.width + 22 * u; height: 30 * u
        color: on ? Theme.glow : hbm.containsMouse ? Theme.hover : "transparent"
        border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
        Row {
            id: hbr; anchors.centerIn: parent; spacing: 6 * hb.u
            Text { text: hb.k; font.family: Theme.mono; font.weight: Font.Bold; font.pixelSize: 10.5 * hb.u; color: hb.on ? Theme.ink : Theme.glow }
            Text { text: hb.label; font.family: Theme.mono; font.pixelSize: 10.5 * hb.u; color: hb.on ? Theme.ink : Theme.glow }
        }
        MouseArea { id: hbm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: hb.clicked() }
    }
    component SBtn: Rectangle {
        id: sbx
        property string label
        signal clicked()
        readonly property real u: win.u
        width: sbt.width + 20 * u; height: 30 * u
        color: sbxm.containsMouse ? Theme.hover : "transparent"; border.width: 1; border.color: Qt.alpha(Theme.glow, 0.5)
        Text { id: sbt; anchors.centerIn: parent; text: sbx.label; font.family: Theme.mono; font.pixelSize: 10.5 * sbx.u; color: Theme.glow }
        MouseArea { id: sbxm; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: sbx.clicked() }
    }
}
