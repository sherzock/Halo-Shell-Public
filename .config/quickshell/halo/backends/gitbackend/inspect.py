"""gitbackend.inspect — what the viewer shows, read only: status, graph, branches, a commit, diffs, files, history, reflog, stashes, images, blame.

Split out of git-backend.py on 2026-12-03 (it was 1009 lines); the code moved as it was."""
import datetime as dt, os, re, subprocess, time
from .core import ENV, HOME, ago, git, gitcmd, gitdir, read, untracked_mode, worktree


def op_state(repo, gd, head_name):
    """The operation in progress and what ours/theirs mean in it."""
    if os.path.isdir(os.path.join(gd, "rebase-merge")) or os.path.isdir(os.path.join(gd, "rebase-apply")):
        d = os.path.join(gd, "rebase-merge") if os.path.isdir(os.path.join(gd, "rebase-merge")) else os.path.join(gd, "rebase-apply")
        name = read(os.path.join(d, "head-name")).replace("refs/heads/", "") or "detached"
        onto = read(os.path.join(d, "onto"))
        onto_name = git(repo, "name-rev", "--name-only", "--no-undefined", onto, ok=(0, 128)).strip() if onto else ""
        onto_name = re.sub(r"^remotes/", "", onto_name) or onto[:8]
        step = read(os.path.join(d, "msgnum")) or read(os.path.join(d, "next"))
        end = read(os.path.join(d, "end")) or read(os.path.join(d, "last"))
        return {"op": "rebase", "label": f"REBASING {name} onto {onto_name}" + (f"  {step}/{end}" if step else ""),
                "ours": onto_name + " (the base you're rebasing onto)", "theirs": name + " (your commit being replayed)",
                "swap": True, "branch": name, "onto": onto_name}
    if os.path.exists(os.path.join(gd, "MERGE_HEAD")):
        mh = read(os.path.join(gd, "MERGE_HEAD")).split()[0]
        msg = read(os.path.join(gd, "MERGE_MSG")).splitlines()
        m = re.match(r"Merge (?:remote-tracking )?branch '([^']+)'", msg[0] if msg else "")
        other = m.group(1) if m else git(repo, "name-rev", "--name-only", mh, ok=(0, 128)).strip() or mh[:8]
        return {"op": "merge", "label": f"MERGING {other} into {head_name}", "ours": head_name + " (HEAD, where you are)",
                "theirs": other + " (the branch coming in)", "swap": False, "other": other}
    if os.path.exists(os.path.join(gd, "CHERRY_PICK_HEAD")):
        s = read(os.path.join(gd, "CHERRY_PICK_HEAD"))[:8]
        return {"op": "cherry-pick", "label": f"CHERRY-PICKING {s}", "ours": head_name + " (HEAD)",
                "theirs": s + " (the picked commit)", "swap": False}
    if os.path.exists(os.path.join(gd, "REVERT_HEAD")):
        s = read(os.path.join(gd, "REVERT_HEAD"))[:8]
        return {"op": "revert", "label": f"REVERTING {s}", "ours": head_name + " (HEAD)",
                "theirs": "the revert of " + s, "swap": False}
    if os.path.exists(os.path.join(gd, "BISECT_LOG")):
        return {"op": "bisect", "label": "BISECTING", "ours": "", "theirs": "", "swap": False}
    return {"op": "", "label": "", "ours": "", "theirs": "", "swap": False}


XY = {"M": "modified", "A": "added", "D": "deleted", "R": "renamed", "C": "copied", "T": "type changed", ".": ""}


UNMERGED = {"UU": "both modified", "AA": "both added", "DD": "both deleted", "AU": "added by us",
            "UA": "added by them", "DU": "deleted by us", "UD": "deleted by them"}


def status(repo):
    gd = gitdir(repo)
    raw = git(repo, "status", "--porcelain=v2", "-z", "--branch", "--untracked-files=" + untracked_mode(repo))   # new folders = 1 line
    br = {"head": "", "oid": "", "upstream": "", "ahead": 0, "behind": 0}
    staged, unstaged, untracked, conflicted = [], [], [], []
    parts = raw.split("\0")
    i = 0
    while i < len(parts):
        e = parts[i]; i += 1
        if not e: continue
        if e.startswith("# branch.oid "): br["oid"] = e.split()[2]
        elif e.startswith("# branch.head "): br["head"] = e.split(" ", 2)[2]
        elif e.startswith("# branch.upstream "): br["upstream"] = e.split(" ", 2)[2]
        elif e.startswith("# branch.ab "):
            a, b = e.split()[2:4]; br["ahead"], br["behind"] = int(a), -int(b)
        elif e[0] in "12":
            f = e.split(" ", 8 if e[0] == "1" else 9)
            xy, path = f[1], f[-1]
            orig = ""
            if e[0] == "2":
                orig = parts[i]; i += 1
            if xy[0] != ".": staged.append({"path": path, "code": xy[0], "what": XY.get(xy[0], xy[0]), "from": orig})
            if xy[1] != ".": unstaged.append({"path": path, "code": xy[1], "what": XY.get(xy[1], xy[1])})
        elif e[0] == "u":
            f = e.split(" ", 10)
            conflicted.append({"path": f[-1], "code": f[1], "what": UNMERGED.get(f[1], f[1])})
        elif e[0] == "?":
            untracked.append({"path": e[2:], "code": "?", "what": "untracked"})
    detached = br["head"] == "(detached)"
    head_name = br["head"] if not detached else br["oid"][:8]
    near = ""
    if detached and br["oid"] and br["oid"] != "(initial)":
        near = git(repo, "name-rev", "--name-only", "--exclude=refs/tags/*", "HEAD", ok=(0, 128)).strip()
        near = re.sub(r"^remotes/", "", near)
        if near == "undefined": near = ""
    reattach = reattach_options(repo) if detached and br["oid"] != "(initial)" else []
    st = op_state(repo, gd, head_name)
    stashes = len([l for l in git(repo, "stash", "list", ok=(0, 1)).splitlines() if l])
    fetch_t = os.path.getmtime(os.path.join(gd, "FETCH_HEAD")) if os.path.exists(os.path.join(gd, "FETCH_HEAD")) else 0
    head_subject = git(repo, "log", "-1", "--format=%s", ok=(0, 128)).strip()
    remotes = [r for r in git(repo, "remote").split() if r]
    # ---- help: where you are and what comes next ----
    help_ = []
    if st["op"] == "merge":
        help_.append(f"You're in the middle of merging {st['other']} into {head_name}.")
        help_.append(f"{len(conflicted)} file(s) still conflicted: resolve them, then Continue." if conflicted
                     else "All conflicts are resolved: Continue creates the merge commit (or Abort to go back).")
    elif st["op"] == "rebase":
        help_.append(f"Rebasing {st['branch']} onto {st['onto']}: your commits are being replayed one by one.")
        help_.append("During a rebase OURS is the base and THEIRS is your commit — the opposite of a merge.")
        help_.append(f"Resolve {len(conflicted)} conflicted file(s), then Continue." if conflicted else "Continue to replay the next commit.")
    elif st["op"]:
        help_.append(st["label"].capitalize() + ".")
    if detached:
        help_.append(f"HEAD is DETACHED at {br['oid'][:8]}" + (f" (= {near})" if near else "") +
                     ": you're not on a branch. " +
                     ("Reattach (top) takes you back to " + reattach[0]["branch"] + " without losing anything." if reattach
                      else "Commits here are on no branch — keep them as a branch before leaving."))
    elif br["oid"] == "(initial)":
        help_.append(f"New repository: {head_name} has no commits yet.")
    else:
        if br["upstream"]:
            a, b = br["ahead"], br["behind"]
            if a and b: help_.append(f"{head_name} and {br['upstream']} have diverged ({a} yours, {b} theirs): pull to merge/rebase, then push.")
            elif a: help_.append(f"{head_name} is {a} commit(s) ahead of {br['upstream']}: push to share them.")
            elif b: help_.append(f"{head_name} is {b} commit(s) behind {br['upstream']}: pull to catch up (fast-forward).")
            else: help_.append(f"{head_name} is up to date with {br['upstream']}" + (f" (last fetch {ago(fetch_t)} ago)." if fetch_t else "."))
        elif remotes:
            # never pushed (2026-11-25): "ahead" = the commits no remote has yet, so the viewer offers the
            # push (it runs push -u REMOTE HEAD) instead of saying there is nothing to push
            br["ahead"] = int(git(repo, "rev-list", "--count", "HEAD", "--not", "--remotes", ok=(0, 128)).strip() or 0)
            help_.append(f"{head_name} has no upstream yet: the first push sends its {br['ahead']} commit(s) to {remotes[0]} and sets it up.")
        else:
            help_.append(f"{head_name} is local only (no remotes).")
    if staged: help_.append(f"{len(staged)} change(s) staged — ready to commit.")
    if unstaged or untracked: help_.append(f"{len(unstaged)} modified and {len(untracked)} new file(s) not staged.")
    if stashes: help_.append(f"{stashes} stash(es) saved.")
    return {"root": repo, "work": worktree(repo), "name": os.path.basename(repo), "head": head_name, "detached": detached, "near": near, "reattach": reattach, "live": worktree(repo) == HOME,
            "oid": br["oid"][:10], "subject": head_subject, "upstream": br["upstream"], "ahead": br["ahead"],
            "behind": br["behind"], "state": st, "staged": staged, "unstaged": unstaged, "untracked": untracked[:400],
            "conflicted": conflicted, "stashes": stashes, "fetched": ago(fetch_t) if fetch_t else "",
            "remotes": remotes, "help": help_}


def parse_refs(d):
    out = []
    for r in [x.strip() for x in d.split(",") if x.strip()]:
        if r.startswith("HEAD -> "):
            out.append({"name": "HEAD", "kind": "head"}); out.append({"name": r[8:], "kind": "local", "current": True})
        elif r == "HEAD":
            out.append({"name": "HEAD", "kind": "head"})
        elif r.startswith("tag: "):
            out.append({"name": r[5:], "kind": "tag"})
        elif r.endswith("/HEAD"):
            continue
        elif "/" in r and r.split("/")[0] in REMOTES:
            out.append({"name": r, "kind": "remote"})
        else:
            out.append({"name": r, "kind": "local"})
    return out


REMOTES = set()


def graph(repo, n=400):
    REMOTES.update(git(repo, "remote").split())
    raw = git(repo, "log", "--exclude=refs/stash", "--all", "--date-order", f"-n{n}", "--format=%H%x00%P%x00%an%x00%at%x00%s%x00%D%x1e", ok=(0, 128))
    commits = []
    for rec in raw.split("\x1e"):
        rec = rec.strip("\n")
        if not rec: continue
        p = rec.split("\0")
        if len(p) < 6: continue
        commits.append({"sha": p[0], "parents": p[1].split(), "author": p[2], "t": int(p[3] or 0), "subject": p[4], "refs": p[5]})
    head = git(repo, "rev-parse", "-q", "--verify", "HEAD", ok=(0, 1)).strip()
    chain = set(git(repo, "rev-list", "--first-parent", f"-n{n * 2}", "HEAD", ok=(0, 128)).split()) if head else set()
    # expected sha in each lane (None = free) and whether it's HEAD's chain; lane 0 is kept for HEAD,
    # so its history runs straight down the left even if other branches have newer tips
    lanes, strong_l = ([head], [True]) if head and any(c["sha"] == head for c in commits) else ([], [])
    rows, maxc = [], 0

    def slot():
        if None in lanes: return lanes.index(None)
        lanes.append(None); strong_l.append(False); return len(lanes) - 1

    for c in commits:
        sha, ps = c["sha"], c["parents"]
        strong = sha in chain
        before = list(lanes)
        col = before.index(sha) if sha in before else slot()
        segs = []
        for j, s in enumerate(before):          # top half: what arrives and what only passes through
            if s is None: continue
            if s == sha: segs.append([j, 0, col, 0.5, strong_l[j] and strong])
            else: segs.append([j, 0, j, 1, strong_l[j]])
        for j, s in enumerate(before):
            if s == sha: lanes[j] = None; strong_l[j] = False
        for n, p in enumerate(ps):              # bottom half: towards the parents
            st = n == 0 and strong and p in chain
            if p in lanes and st and lanes.index(p) != col and lanes[col] is None:
                # HEAD's chain doesn't change lanes: the other lane that was waiting for this parent converges here
                k = lanes.index(p)
                for sg in segs:
                    if sg[0] == k and sg[1] == 0 and sg[2] == k and sg[3] == 1: sg[2] = col
                lanes[k] = None; strong_l[k] = False
                lanes[col] = p; strong_l[col] = True; k = col
            elif p in lanes:
                k = lanes.index(p)
                if st: strong_l[k] = True
            else:
                k = col if n == 0 and lanes[col] is None else slot()
                lanes[k] = p; strong_l[k] = st
            segs.append([col, 0.5, k, 1, st])
        while lanes and lanes[-1] is None:
            lanes.pop(); strong_l.pop()
        maxc = max(maxc, col + 1, len(lanes))
        rows.append({"sha": sha, "short": sha[:7], "col": col, "segs": segs, "merge": len(ps) > 1,
                     "head": sha == head, "chain": strong, "refs": parse_refs(c["refs"]), "subject": c["subject"],
                     "author": c["author"], "when": ago(c["t"])})
    return {"rows": rows, "cols": maxc, "head": head[:7]}


def branches(repo):
    REMOTES.update(git(repo, "remote").split())
    head = git(repo, "symbolic-ref", "-q", "--short", "HEAD", ok=(0, 1)).strip()
    fmt = "%(refname)%00%(refname:short)%00%(objectname:short)%00%(committerdate:unix)%00%(upstream:short)%00%(upstream:track,nobracket)%00%(subject)"
    merged = set(l.strip("* ").strip() for l in git(repo, "branch", "--merged", "HEAD", ok=(0, 129)).splitlines())
    out = {"local": [], "remote": [], "tags": [], "stashes": []}
    has_head = git(repo, "rev-parse", "-q", "--verify", "HEAD", ok=(0, 1)).strip() != ""
    for line in git(repo, "for-each-ref", "--sort=-committerdate", f"--format={fmt}", "refs/heads", "refs/remotes", "refs/tags").splitlines():
        p = line.split("\0")
        if len(p) < 7 or p[0].endswith("/HEAD"): continue
        full, name, sha, t, up, track, subj = p
        item = {"name": name, "sha": sha, "when": ago(int(t or 0)), "subject": subj, "upstream": up, "track": track}
        if full.startswith("refs/heads/"):
            item["current"] = name == head
            item["merged"] = name in merged and name != head
            if has_head and name != head:
                lr = git(repo, "rev-list", "--left-right", "--count", f"HEAD...{name}", ok=(0, 128)).split()
                if len(lr) == 2: item["behind"], item["ahead"] = int(lr[0]), int(lr[1])   # ahead = commits it brings
            out["local"].append(item)
        elif full.startswith("refs/remotes/"):
            out["remote"].append(item)
        else:
            out["tags"].append(item)
    for line in git(repo, "stash", "list", "--format=%gd%x00%ct%x00%gs", ok=(0, 1)).splitlines():
        p = line.split("\0")
        if len(p) == 3: out["stashes"].append({"name": p[0], "when": ago(int(p[1] or 0)), "subject": p[2]})
    out["remote"] = out["remote"][:60]; out["tags"] = out["tags"][:60]
    return out


def commit(repo, sha):
    meta = git(repo, "show", "-s", "--format=%H%x00%P%x00%an <%ae>%x00%at%x00%cn%x00%B", sha).split("\0")
    files = []
    for line in git(repo, "show", "--format=", "--numstat", "-M", "--first-parent" if len(meta[1].split()) > 1 else "--no-color", sha).splitlines():
        p = line.split("\t")
        if len(p) == 3:
            files.append({"path": p[2], "add": p[0], "del": p[1]})
    contained = git(repo, "branch", "-a", "--contains", sha, "--format=%(refname:short)", ok=(0, 129)).split()
    return {"sha": meta[0], "parents": meta[1].split(), "author": meta[2], "when": ago(int(meta[3] or 0)),
            "date": dt.datetime.fromtimestamp(int(meta[3] or 0)).strftime("%Y-%m-%d %H:%M"), "message": meta[5].strip(),
            "files": files[:500], "branches": [b for b in contained if not b.endswith("/HEAD")][:12]}


def diff(repo, kind, path, sha=""):
    if kind == "untracked" and path.endswith("/"):
        fs = []
        for r, ds, f in os.walk(os.path.join(worktree(repo), path)):
            fs += [os.path.relpath(os.path.join(r, x), worktree(repo)) for x in f]
            if len(fs) > 2000: break
        return {"lines": [{"t": "@", "s": f"new folder · {len(fs)}{'+' if len(fs) > 2000 else ''} file(s)"}] + [{"t": "+", "s": x} for x in sorted(fs)[:2000]]}
    if kind == "untracked":
        try:
            txt = open(os.path.join(worktree(repo), path), errors="replace").read(400000)
        except OSError as e:
            return {"lines": [{"t": "@", "s": str(e)}]}
        if "\0" in txt[:4000]: return {"lines": [{"t": "@", "s": "Binary file"}]}
        return {"lines": [{"t": "@", "s": "new file"}] + [{"t": "+", "s": l} for l in txt.splitlines()[:3000]]}
    args = {"work": ["diff"], "staged": ["diff", "--cached"],
            "commit": ["show", "--format=", "--first-parent", sha],
            "stash": ["diff", f"{sha}^1", sha],
            "range": ["diff"] + sha.split("..")}[kind]
    raw = git(repo, *args, "-M", "--no-color", "--", path, ok=(0, 1, 128))
    if kind == "stash" and not raw.strip():      # a new file saved by stash -u lives in the 3rd parent
        raw = git(repo, "diff", "4b825dc642cb6eb9a060e54bf8d69288fbee4904", f"{sha}^3", "--no-color", "--", path, ok=(0, 1, 128))
    lines, h, o, n = [], -1, 0, 0
    for l in raw.splitlines():
        if l.startswith(("diff --git", "index ", "--- ", "+++ ", "similarity", "rename ", "new file", "deleted file", "old mode", "new mode")):
            continue
        t = l[:1] if l[:1] in "+- @\\" else " "
        e = {"t": t if t != "\\" else "@", "s": l[1:] if t in "+- " else l}
        if t == "@":
            m = re.match(r"@@ -(\d+)(?:,\d+)? \+(\d+)", l)
            if m:
                h += 1; o, n = int(m.group(1)), int(m.group(2)); e["hunk"] = h
        elif t in "+- " and h >= 0:
            e["h"] = h
            if t != "+": e["o"] = o; o += 1
            if t != "-": e["n"] = n; n += 1
        lines.append(e)
        if len(lines) > 4000:
            lines.append({"t": "@", "s": "… diff truncated"}); break
    return {"lines": lines}


def files(repo):
    st = status(repo)
    mark = {}
    for k, lst in (("untracked", st["untracked"]), ("unstaged", st["unstaged"]), ("staged", st["staged"]), ("conflicted", st["conflicted"])):
        for f in lst: mark[f["path"]] = k
    tracked = git(repo, "ls-files", "-z").split("\0")
    allf = sorted(set([f for f in tracked if f]) | set(f["path"] for f in st["untracked"]))
    return {"files": [{"path": f, "st": mark.get(f, "")} for f in allf[:8000]], "count": len(allf)}


def filelog(repo, path):
    raw = git(repo, "log", "--follow", "-n60", "--format=%H%x00%an%x00%at%x00%s", "--", path, ok=(0, 128))
    out = []
    for l in raw.splitlines():
        p = l.split("\0")
        if len(p) == 4: out.append({"sha": p[0], "short": p[0][:7], "author": p[1], "when": ago(int(p[2] or 0)), "subject": p[3]})
    return {"path": path, "log": out}


# actions: name → (git args, needs an argument)
# ---------- 2026-11-17: recovery, new files, secrets, stashes, images, compare, rewrite, bar ----------
def reflog(repo):
    """Where HEAD has been: every commit / checkout / reset / rebase step, newest first."""
    raw = git(repo, "reflog", "-n", "80", "--date=unix", "--format=%H%x1f%gd%x1f%gs%x1f%s", ok=(0, 128))
    out = []
    for l in raw.splitlines():
        p = l.split("\x1f")
        if len(p) != 4: continue
        m = re.search(r"\{(\d+)\}", p[1])
        what = p[2].split(":", 1)
        out.append({"sha": p[0], "short": p[0][:8], "when": ago(int(m.group(1))) if m else "",
                    "op": what[0].split(" (")[0], "detail": what[1].strip() if len(what) > 1 else "", "subject": p[3]})
    head = out[0]["sha"] if out else ""
    for i, o in enumerate(out): o["current"] = i == 0; o["same"] = o["sha"] == head
    return {"entries": out}


def newfiles(repo, sub=""):
    """Untracked files. The dotfiles hide them (else all of ~ shows up): list ~/.config, ~/.local/bin … only,
    folders collapsed, so a new config can be tracked from the viewer."""
    roots = [sub] if sub else ([".config", ".local/bin", ".local/share/applications"] if worktree(repo) == HOME else ["."])
    out = []
    for r in roots:
        if not os.path.exists(os.path.join(worktree(repo), r)): continue
        raw = git(repo, "ls-files", "--others", "--exclude-standard", "--directory", "--no-empty-directory", "--", r, ok=(0, 128))
        for f in raw.splitlines():
            full = os.path.join(worktree(repo), f)
            if f.endswith("/"):
                # app data folders can be GBs: stop counting early (the viewer says "500+ files")
                n, size = 0, 0
                for d, ds, fs in os.walk(full):
                    n += len(fs)
                    size += sum(os.path.getsize(os.path.join(d, x)) for x in fs if os.path.isfile(os.path.join(d, x)))
                    if n > 500 or size > 50_000_000: break
                out.append({"path": f, "dir": True, "files": n, "size": size, "more": n > 500 or size > 50_000_000})
            else:
                out.append({"path": f, "dir": False, "files": 1, "size": os.path.getsize(full) if os.path.isfile(full) else 0})
    out.sort(key=lambda o: o["path"])
    return {"files": out[:600], "count": len(out)}


def stashes(repo):
    raw = git(repo, "stash", "list", "--format=%gd%x1f%gs%x1f%H%x1f%ct", ok=(0, 1, 128))   # no --date: it renames %gd
    out = []
    for l in raw.splitlines():
        p = l.split("\x1f")
        if len(p) != 4: continue
        m = re.match(r"stash@\{(\d+)\}", p[0])
        files = [f for f in git(repo, "stash", "show", "--name-only", "--include-untracked", p[0], ok=(0, 1, 128)).splitlines() if f]
        ts = p[3]
        out.append({"ref": p[0], "n": int(m.group(1)) if m else 0, "msg": re.sub(r"^On [^:]+: ", "", p[1]),
                    "when": ago(int(ts or 0)), "files": files[:200]})
    return {"stashes": out}


IMG = (".png", ".jpg", ".jpeg", ".webp", ".gif", ".bmp", ".svg", ".ico")


def images(repo, kind, path, sha=""):
    """Before / after of an image as files in the runtime dir (for Image {} in the viewer)."""
    if not path.lower().endswith(IMG): return {"error": "not an image"}
    out = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "repo-img")
    os.makedirs(out, mode=0o700, exist_ok=True)
    for f in os.listdir(out):
        try:
            if time.time() - os.path.getmtime(os.path.join(out, f)) > 600: os.remove(os.path.join(out, f))
        except OSError: pass
    ext = os.path.splitext(path)[1].lower()

    def blob(spec, tag):
        r = subprocess.run(gitcmd(repo) + ["show", spec], capture_output=True, env=ENV)
        if r.returncode != 0 or not r.stdout: return ""
        f = os.path.join(out, f"{tag}-{abs(hash((repo, spec))) % 10**10}{ext}")
        with open(f, "wb") as fh: fh.write(r.stdout)
        return f
    disk = os.path.abspath(os.path.join(worktree(repo), path))
    if kind == "work":     old, new = blob(":" + path, "old") or blob("HEAD:" + path, "old"), disk if os.path.exists(disk) else ""
    elif kind == "staged": old, new = blob("HEAD:" + path, "old"), blob(":" + path, "new")
    elif kind == "untracked": old, new = "", disk
    elif kind == "range":
        a, b = (sha.split("..") + [""])[:2]; old, new = blob(f"{a}:{path}", "old"), blob(f"{b}:{path}", "new")
    else:                  old, new = blob(f"{sha}^:{path}", "old"), blob(f"{sha}:{path}", "new")
    size = lambda f: os.path.getsize(f) if f and os.path.exists(f) else 0
    return {"old": old, "new": new, "oldSize": size(old), "newSize": size(new)}


def compare(repo, a, b):
    """Files that differ between two commits (a older or not: git diff a b)."""
    out = []
    for l in git(repo, "diff", "--numstat", "-M", a, b).splitlines():
        p = l.split("\t")
        if len(p) == 3: out.append({"path": p[2].split(" => ")[-1].rstrip("}"), "add": p[0], "del": p[1]})
    n = git(repo, "rev-list", "--left-right", "--count", f"{a}...{b}").split()
    meta = lambda r: git(repo, "show", "-s", "--format=%h%x1f%s%x1f%at", r).strip().split("\x1f")
    ma, mb = meta(a), meta(b)
    return {"a": {"short": ma[0], "subject": ma[1], "when": ago(int(ma[2] or 0))},
            "b": {"short": mb[0], "subject": mb[1], "when": ago(int(mb[2] or 0))},
            "files": out[:800], "onlyA": int(n[0]) if n else 0, "onlyB": int(n[1]) if len(n) > 1 else 0}


def dirty(repo):
    """For the bar: uncommitted tracked changes and commits not on any remote (no network, cheap)."""
    ch = len([l for l in git(repo, "status", "--porcelain", "--untracked-files=no", ok=(0, 128)).splitlines() if l])
    up = len(git(repo, "rev-list", "HEAD", "--not", "--remotes", ok=(0, 128)).split())
    return {"changes": ch, "unpushed": up}


def reattach_options(repo):
    """Detached HEAD → branches it can go back to without losing anything (2026-11-17):
    same  = the branch tip is HEAD;  ff = HEAD is ahead (commits made while detached: the branch moves up to HEAD);
    back  = HEAD is behind (just looking at an old commit: switching back loses nothing). Diverged ones are left out.
    The branch HEAD was detached from (reflog) goes first."""
    head = git(repo, "rev-parse", "HEAD", ok=(0, 128)).strip()
    came = ""
    for l in git(repo, "reflog", "-n", "50", "--format=%gs", ok=(0, 128)).splitlines():
        m = re.match(r"checkout: moving from (\S+) to ", l)
        if m and not re.fullmatch(r"[0-9a-f]{7,40}", m.group(1)):
            came = m.group(1); break
    out = []
    for l in git(repo, "for-each-ref", "--format=%(refname:short) %(objectname)", "refs/heads", ok=(0, 128)).splitlines():
        b, tip = l.rsplit(" ", 1)
        if tip == head:
            out.append({"branch": b, "mode": "same", "n": 0})
            continue
        n = git(repo, "rev-list", "--left-right", "--count", f"{tip}...{head}", ok=(0, 128)).split()
        if len(n) != 2: continue
        behind, ahead = int(n[0]), int(n[1])     # behind = commits only on the branch, ahead = only on HEAD
        if behind == 0: out.append({"branch": b, "mode": "ff", "n": ahead})
        elif ahead == 0: out.append({"branch": b, "mode": "back", "n": behind})
    rank = {"same": 0, "ff": 1, "back": 2}
    out.sort(key=lambda o: (o["branch"] != came, rank[o["mode"]], o["n"]))
    return out[:4]


def blame(repo, path):
    raw = git(repo, "blame", "--porcelain", "-w", "--", path)
    meta, out, sha = {}, [], None
    for l in raw.splitlines():
        if l.startswith("\t"):
            m = meta.get(sha, {})
            out.append({"sha": sha[:7], "full": sha, "author": m.get("author", ""), "when": ago(int(m.get("author-time", "0"))),
                        "summary": m.get("summary", ""), "s": l[1:]})
            if len(out) >= 6000: break
            continue
        p = l.split(" ", 1)
        if len(p[0]) == 40 and all(c in "0123456789abcdef" for c in p[0]):
            sha = p[0]; meta.setdefault(sha, {})
        elif sha and len(p) == 2:
            meta[sha][p[0]] = p[1]
    return {"path": path, "lines": out}
