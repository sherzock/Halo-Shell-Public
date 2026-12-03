"""gitbackend.merge — merges and history: the merge preview (git merge-tree), conflicts and resolving them, rewriting commits.

Split out of git-backend.py on 2026-12-03 (it was 1009 lines); the code moved as it was."""
import os, re, subprocess
from .core import ENV, ago, git, gitcmd, worktree
from .inspect import dirty, status


def preview(repo, branch):
    head = git(repo, "symbolic-ref", "-q", "--short", "HEAD", ok=(0, 1)).strip() or git(repo, "rev-parse", "--short", "HEAD").strip()
    base = git(repo, "merge-base", "HEAD", branch, ok=(0, 1)).strip()
    if not base:
        return {"branch": branch, "head": head, "kind": "unrelated",
                "summary": f"{branch} and {head} share no history (unrelated histories): git refuses to merge them by default."}
    incoming = git(repo, "log", "--format=%h%x00%s%x00%an%x00%at", f"HEAD..{branch}").splitlines()
    outgoing = int(git(repo, "rev-list", "--count", f"{branch}..HEAD").strip() or 0)
    inc = [dict(zip(("short", "subject", "author", "when"), l.split("\0"))) for l in incoming[:60]]
    for c in inc: c["when"] = ago(int(c["when"] or 0))
    if not incoming:
        return {"branch": branch, "head": head, "kind": "merged", "incoming": [], "outgoing": outgoing,
                "summary": f"Nothing to do: everything in {branch} is already in {head}."}
    theirs = set(git(repo, "diff", "--name-only", base, branch).split("\n")) - {""}
    ours = set(git(repo, "diff", "--name-only", base, "HEAD").split("\n")) - {""}
    both = sorted(theirs & ours)
    ff = outgoing == 0
    r = subprocess.run(gitcmd(repo) + ["merge-tree", "--write-tree", "--name-only", "--messages", "HEAD", branch],
                       capture_output=True, text=True, env=ENV, errors="replace")
    conflicts, msgs = [], []
    if r.returncode == 1:
        blocks = r.stdout.split("\n\n", 1)
        conflicts = [l for l in blocks[0].splitlines()[1:] if l]
        msgs = [l for l in (blocks[1] if len(blocks) > 1 else "").splitlines() if l.startswith("CONFLICT")]
    elif r.returncode not in (0, 1):
        msgs = [r.stderr.strip()]
    dirty = bool(git(repo, "status", "--porcelain", "--untracked-files=no").strip())
    if ff:
        summary = f"Fast-forward: {head} just moves forward to {branch} ({len(incoming)} commit(s)). No merge commit, no conflicts possible."
    elif conflicts:
        summary = f"{len(conflicts)} file(s) will CONFLICT: both {head} and {branch} changed the same lines. You'll resolve them here after merging."
    else:
        summary = f"Clean merge: {len(incoming)} commit(s) come in, {outgoing} of yours stay; a merge commit joins them. No conflicts."
    if dirty:
        summary += " You have uncommitted changes: commit or stash them first, git may refuse to merge."
    return {"branch": branch, "head": head, "kind": "ff" if ff else "conflict" if conflicts else "clean", "base": base[:7],
            "incoming": inc, "incomingCount": len(incoming), "outgoing": outgoing, "theirsFiles": len(theirs),
            "oursFiles": len(ours), "both": both[:100], "conflicts": conflicts, "messages": msgs[:30],
            "summary": summary, "dirty": dirty}


def conflicts(repo):
    st = status(repo)
    return {"state": st["state"], "files": st["conflicted"], "head": st["head"]}


MARK = re.compile(r"^(<{7}|\|{7}|={7}|>{7})(?: (.*))?$")


def parse_conflict(text):
    segs, cur, cid = [], [], 0
    state, c = None, None
    for line in text.split("\n"):
        m = MARK.match(line)
        if m and m.group(1) == "<<<<<<<" and state is None:
            if cur: segs.append({"kind": "text", "lines": cur}); cur = []
            c = {"kind": "conflict", "id": cid, "ours": [], "base": [], "theirs": [], "oursLabel": m.group(2) or "",
                 "theirsLabel": "", "hasBase": False}
            cid += 1; state = "ours"; continue
        if m and state and m.group(1) == "|||||||" and state == "ours":
            state = "base"; c["hasBase"] = True; continue
        if m and state and m.group(1) == "=======" and state in ("ours", "base"):
            state = "theirs"; continue
        if m and state == "theirs" and m.group(1) == ">>>>>>>":
            c["theirsLabel"] = m.group(2) or ""; segs.append(c); c = None; state = None; continue
        if state: c[state].append(line)
        else: cur.append(line)
    if c: segs.append({"kind": "text", "lines": ["<<<<<<< " + c["oursLabel"]] + c["ours"] + ["======="] + c["theirs"]})
    if cur: segs.append({"kind": "text", "lines": cur})
    return segs


def conflict(repo, path):
    p = os.path.join(worktree(repo), path)
    try:
        text = open(p, errors="replace").read()
    except OSError:
        return {"path": path, "segments": [], "missing": True, "count": 0}
    segs = parse_conflict(text)
    return {"path": path, "segments": segs, "count": sum(1 for s in segs if s["kind"] == "conflict")}


def resolve(repo, path, choices):
    p = os.path.join(worktree(repo), path)
    text = open(p, errors="replace").read()
    out, left = [], 0
    for s in parse_conflict(text):
        if s["kind"] == "text":
            out += s["lines"]; continue
        ch = choices.get(str(s["id"]))
        if ch == "ours": out += s["ours"]
        elif ch == "theirs": out += s["theirs"]
        elif ch == "both": out += s["ours"] + s["theirs"]
        elif ch == "both-rev": out += s["theirs"] + s["ours"]
        elif ch == "base": out += s["base"]
        else:
            left += 1
            out += ["<<<<<<< " + s["oursLabel"]] + s["ours"] + (["||||||| base"] + s["base"] if s["hasBase"] else []) + \
                   ["======="] + s["theirs"] + [">>>>>>> " + s["theirsLabel"]]
    with open(p + ".rice-tmp", "w") as f:
        f.write("\n".join(out))
    os.replace(p + ".rice-tmp", p)
    return {"path": path, "left": left}


def rewrite_range(repo, base):
    """Commits base..HEAD for the history editor, oldest first, and whether they may be rewritten."""
    if git(repo, "symbolic-ref", "-q", "HEAD", ok=(0, 1)).strip() == "":
        return {"error": "HEAD is detached: reattach to a branch first"}
    revs = git(repo, "rev-list", "--reverse", "--parents", f"{base}..HEAD").splitlines()
    if not revs: return {"error": "pick a commit below HEAD (older) as the starting point"}
    if any(len(r.split()) > 2 for r in revs): return {"error": "there's a merge in that range: rewriting it is not supported here"}
    if len(revs) > 60: return {"error": f"{len(revs)} commits: too many, pick a newer starting point"}
    unpushed = set(git(repo, "rev-list", "HEAD", "--not", "--remotes", ok=(0, 128)).split())
    out = []
    for r in revs:
        sha = r.split()[0]
        m = git(repo, "show", "-s", "--format=%s%x1f%at", sha).strip().split("\x1f")
        out.append({"sha": sha, "short": sha[:8], "subject": m[0], "when": ago(int(m[1] or 0)), "pushed": sha not in unpushed})
    return {"base": git(repo, "rev-parse", base).strip(), "commits": out, "anyPushed": any(c["pushed"] for c in out)}


def rewrite(repo, base, plan):
    """plan = [{sha, op: pick|reword|fixup|drop, msg?}] in the new order → a non-interactive git rebase -i."""
    info = rewrite_range(repo, base)
    if "error" in info: return {"ok": False, "out": info["error"]}
    if info["anyPushed"]: return {"ok": False, "out": "some of these commits are already pushed: rewriting them would need a force push"}
    if sorted(p["sha"] for p in plan) != sorted(c["sha"] for c in info["commits"]):
        return {"ok": False, "out": "the plan doesn't match the commits (refresh and try again)"}
    keep = [p for p in plan if p["op"] != "drop"]
    if keep and keep[0]["op"] == "fixup": return {"ok": False, "out": "the first commit can't be squashed into the one above it"}
    d = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "repo-rewrite")
    os.makedirs(d, mode=0o700, exist_ok=True)
    todo = []
    for i, p in enumerate(plan):
        op = p["op"] if p["op"] in ("pick", "fixup", "drop") else "pick"
        todo.append(f"{op} {p['sha']}")
        if p["op"] == "reword" and p.get("msg", "").strip():
            mf = os.path.join(d, f"msg{i}")
            open(mf, "w").write(p["msg"].strip() + "\n")
            todo.append(f"exec git commit --amend --only --quiet -F {mf}")
    tf = os.path.join(d, "todo")
    open(tf, "w").write("\n".join(todo) + "\n")
    before = git(repo, "rev-parse", "HEAD").strip()
    env = dict(ENV, GIT_SEQUENCE_EDITOR=f"cp {tf}", GIT_EDITOR="true")
    r = subprocess.run(gitcmd(repo) + ["rebase", "-i", "--no-autosquash", base], capture_output=True, text=True,
                       env=env, errors="replace", stdin=subprocess.DEVNULL)
    msg = (r.stdout + r.stderr).strip()
    if r.returncode != 0:
        return {"ok": False, "out": msg[-1500:] or "rebase stopped", "before": before}
    return {"ok": True, "out": "history rewritten (" + str(len(plan)) + " commits)", "before": before}
