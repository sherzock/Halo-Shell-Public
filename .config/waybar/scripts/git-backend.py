#!/usr/bin/env python3
# git-backend.py — datos de git para el rice (una línea JSON por llamada).
# Rejilla de commits del escritorio (desktop/Commits.qml):
#   git-backend.py contrib                 {"days": {"YYYY-MM-DD": n}, "total", "streak", "best", "today", "repos": [...]}
#                                          (tus commits del último año en todos los repos locales; caché 10 min)
# Visor de repos (quickshell/repo, repo.sh):
#   git-backend.py root PATH               {"root"} o {"error"}
#   git-backend.py status REPO             HEAD, upstream, estado (merge/rebase/…), archivos, ayuda en frases
#   git-backend.py graph REPO [N]          últimos N commits de todas las ramas con carriles para dibujar el grafo
#   git-backend.py branches REPO           ramas locales/remotas/tags con adelante/atrás respecto a HEAD
#   git-backend.py commit REPO SHA         mensaje, autor, archivos (+/-)
#   git-backend.py diff REPO KIND PATH [SHA]   KIND = work | staged | commit | untracked
#   git-backend.py files REPO              archivos del repo con su estado
#   git-backend.py filelog REPO PATH       historial de un archivo (--follow)
#   git-backend.py preview REPO BRANCH     simulación de merge (git merge-tree): ff, commits, conflictos, sin tocar nada
#   git-backend.py conflicts REPO          archivos en conflicto + qué es "ours"/"theirs" en esta operación
#   git-backend.py conflict REPO PATH      el archivo partido en trozos: texto y conflictos (ours/base/theirs)
#   git-backend.py resolve REPO PATH JSON  aplica {id: ours|theirs|both|both-rev|base} y reescribe el archivo
#   git-backend.py do REPO ACTION [ARGS]   acciones (ver ACTIONS); siempre sin preguntar al terminal
#   (2026-11-17) reflog REPO · newfiles REPO [DIR] · scan REPO staged|push · stashes REPO · images REPO KIND PATH [SHA]
#   compare REPO A B · rewrite REPO BASE PLANJSON · dirty REPO (barra: cambios sin commit / commits sin subir)
import datetime as dt, json, os, re, subprocess, sys, time

HOME = os.path.expanduser("~")
CACHE = os.path.join(HOME, ".cache/hypr-launcher")
REPOS_IDX = os.path.join(CACHE, "repos.idx")
CONTRIB = os.path.join(CACHE, "contrib.json")
ENV = dict(os.environ, GIT_TERMINAL_PROMPT="0", GIT_EDITOR="true", GIT_PAGER="cat", LC_ALL="C",
           GIT_OPTIONAL_LOCKS="0")
# ssh-agent.socket (systemd user): the passphrase typed once stays for the session (AddKeysToAgent in ~/.ssh/config)
_agent = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "ssh-agent.socket")
if not ENV.get("SSH_AUTH_SOCK") and os.path.exists(_agent):
    ENV["SSH_AUTH_SOCK"] = _agent


DOTFILES = os.path.join(HOME, "dotfiles")


def home_bare(repo):
    """A bare repo directly in $HOME whose work tree is $HOME: ~/dotfiles (alias `config`) and, since the
    cut-over, ~/halo (2026-11-25: the viewer only knew the dotfiles one)."""
    rp = os.path.realpath(repo)
    return (os.path.dirname(rp) == os.path.realpath(HOME) and os.path.isfile(os.path.join(rp, "HEAD"))
            and os.path.isdir(os.path.join(rp, "objects")) and not os.path.isdir(os.path.join(rp, ".git")))


def gitcmd(repo):
    """git prefix for REPO. The bare repos in $HOME have no work tree of their own: it is $HOME
    (2026-11-17: the viewer failed with "this operation must be run in a work tree")."""
    if home_bare(repo):
        return ["git", "-C", HOME, "--git-dir", os.path.realpath(repo), "--work-tree", HOME]
    return ["git", "-C", repo]


def worktree(repo):
    """Directory the repo's paths are relative to ($HOME for the dotfiles)."""
    return HOME if gitcmd(repo)[2] == HOME else repo


def untracked_mode(repo):
    """--untracked-files value: the repo's status.showUntrackedFiles=no wins (dotfiles: else it scans all of ~)."""
    r = subprocess.run(gitcmd(repo) + ["config", "--get", "status.showUntrackedFiles"], capture_output=True, text=True)
    return "no" if r.stdout.strip() == "no" else "normal"


def git(repo, *args, ok=(0,), inp=None):
    r = subprocess.run(gitcmd(repo) + list(args), capture_output=True, text=True, env=ENV,
                       input=inp, errors="replace")
    if r.returncode not in ok:
        raise GitError((r.stderr or r.stdout).strip() or f"git {args[0]} failed")
    return r.stdout


class GitError(Exception):
    pass


def emit(obj):
    print(json.dumps(obj, ensure_ascii=False))


def ago(ts):
    d = time.time() - ts
    if d < 60: return "now"
    if d < 3600: return f"{int(d // 60)} min"
    if d < 86400: return f"{int(d // 3600)} h"
    if d < 86400 * 30: return f"{int(d // 86400)} d"
    if d < 86400 * 365: return f"{int(d // (86400 * 30))} mo"
    return f"{int(d // (86400 * 365))} y"


# ======================= rejilla de commits =======================
def contrib(force=False):
    try:
        if not force and time.time() - os.path.getmtime(CONTRIB) < 600:
            return json.load(open(CONTRIB))
    except (OSError, ValueError):
        pass
    repos = []
    try:
        repos = [l.strip() for l in open(REPOS_IDX) if l.strip()]
    except OSError:
        pass
    for extra in (os.path.join(HOME, ".config/nvim"),):
        if os.path.isdir(os.path.join(extra, ".git")) and extra not in repos:
            repos.append(extra)
    gdirs = [(r, None) for r in repos]
    for d in sorted(os.listdir(HOME)):                          # repos bare en ~ (dotfiles, halo)
        if home_bare(os.path.join(HOME, d)):
            gdirs.append((HOME, os.path.join(HOME, d)))
    me = set()
    for k in ("user.email", "user.name"):
        v = subprocess.run(["git", "config", "--global", k], capture_output=True, text=True).stdout.strip()
        if v: me.add(v.lower())
    since = (dt.date.today() - dt.timedelta(days=371)).isoformat()
    days, per = {}, []
    for repo, gdir in gdirs:
        base = ["git", "--git-dir", gdir, "--work-tree", repo] if gdir else ["git", "-C", repo]
        for k in ("user.email", "user.name"):       # identidad local del repo, si tiene
            v = subprocess.run(base + ["config", k], capture_output=True, text=True).stdout.strip()
            if v: me.add(v.lower())
        r = subprocess.run(base + ["log", "--all", "--no-merges", f"--since={since}", "--format=%ae%x00%an%x00%ad",
                                   "--date=short"], capture_output=True, text=True, env=ENV, errors="replace")
        n = 0
        for line in r.stdout.splitlines():
            p = line.split("\0")
            if len(p) == 3 and (p[0].lower() in me or p[1].lower() in me):
                days[p[2]] = days.get(p[2], 0) + 1
                n += 1
        if n:
            per.append({"name": "dotfiles" if gdir else os.path.basename(repo), "n": n})
    today = dt.date.today()
    streak, d = 0, today
    if not days.get(d.isoformat()):
        d -= dt.timedelta(days=1)           # la racha no se rompe hasta que acaba el día de hoy
    while days.get(d.isoformat()):
        streak += 1; d -= dt.timedelta(days=1)
    best = run = 0
    for i in range(371, -1, -1):
        if days.get((today - dt.timedelta(days=i)).isoformat()):
            run += 1; best = max(best, run)
        else:
            run = 0
    res = {"days": days, "total": sum(days.values()), "streak": streak, "best": best,
           "today": days.get(today.isoformat(), 0), "repos": sorted(per, key=lambda x: -x["n"])[:5],
           "updated": int(time.time())}
    os.makedirs(CACHE, exist_ok=True)
    with open(CONTRIB + ".tmp", "w") as f:
        json.dump(res, f)
    os.replace(CONTRIB + ".tmp", CONTRIB)
    return res


# ======================= visor de repos =======================
def gitdir(repo):
    return git(repo, "rev-parse", "--absolute-git-dir").strip()


def read(p):
    try:
        return open(p, errors="replace").read().strip()
    except OSError:
        return ""


def op_state(repo, gd, head_name):
    """Operación en curso y qué significan ours/theirs en ella."""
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
    raw = git(repo, "status", "--porcelain=v2", "-z", "--branch", "--untracked-files=" + untracked_mode(repo))   # carpetas nuevas = 1 línea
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
    # ---- ayuda: dónde estás y qué toca ----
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
    # sha esperado en cada carril (None = libre) y si es la cadena de HEAD; el carril 0 se reserva para HEAD,
    # así su historia baja recta por la izquierda aunque haya puntas de otras ramas más nuevas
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
        for j, s in enumerate(before):          # mitad de arriba: lo que llega y lo que solo pasa
            if s is None: continue
            if s == sha: segs.append([j, 0, col, 0.5, strong_l[j] and strong])
            else: segs.append([j, 0, j, 1, strong_l[j]])
        for j, s in enumerate(before):
            if s == sha: lanes[j] = None; strong_l[j] = False
        for n, p in enumerate(ps):              # mitad de abajo: hacia los padres
            st = n == 0 and strong and p in chain
            if p in lanes and st and lanes.index(p) != col and lanes[col] is None:
                # la cadena de HEAD no cambia de carril: el otro carril que esperaba a este padre converge aquí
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
                if len(lr) == 2: item["behind"], item["ahead"] = int(lr[0]), int(lr[1])   # ahead = commits que trae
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


# acciones: nombre → (args de git, necesita argumento)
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


SECRETS = [
    ("private key", re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----")),
    ("GitHub token", re.compile(r"\b(gh[pousr]_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{40,})")),
    ("API key", re.compile(r"\b(sk-[A-Za-z0-9_-]{20,}|sk-ant-[A-Za-z0-9_-]{20,}|AIza[0-9A-Za-z_-]{35}|xox[abpr]-[A-Za-z0-9-]{10,})")),
    ("AWS key", re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("password / token", re.compile(r"(?i)\b(pass(word|wd)?|secret|token|api[_-]?key|auth)\b\s*[:=]\s*['\"]?[^\s'\"#]{6,}")),
    ("URL with credentials", re.compile(r"\b[a-z]+://[^/\s:@]+:[^/\s@]{3,}@")),
]
SECRET_FILES = re.compile(r"(^|/)(id_(rsa|ed25519|ecdsa)|\.env|.*\.pem|.*\.key|credentials(\.json)?|\.netrc|.*\.kdbx)$")
PLACEHOLDER = re.compile(r"(?i)(xxx|example|changeme|your[_-]|<[^>]+>|\$\{?\w+\}?|\*{3,}|placeholder|dummy)")


def scan(repo, scope):
    """Look for secrets in what is about to leave: staged = the next commit; push = the commits not on any remote."""
    if scope == "staged":
        raw = git(repo, "diff", "--cached", "-U0", "--no-color", "--no-ext-diff", ok=(0, 1))
    else:
        revs = git(repo, "rev-list", "HEAD", "--not", "--remotes", ok=(0, 128)).split()
        raw = "".join(git(repo, "show", "-U0", "--no-color", "--format=", r, ok=(0, 128)) for r in revs[:200])
    hits, path, ln = [], "", 0
    for l in raw.splitlines():
        if l.startswith("+++ "):
            path = l[6:] if l.startswith("+++ b/") else ""
            if path and SECRET_FILES.search(path):
                hits.append({"path": path, "line": 0, "kind": "secret-looking file", "text": os.path.basename(path)})
            continue
        if l.startswith("@@"):
            m = re.search(r"\+(\d+)", l); ln = int(m.group(1)) if m else 0; continue
        if l.startswith("+") and path:
            for kind, rx in SECRETS:
                m = rx.search(l)
                if m and not PLACEHOLDER.search(m.group(0)):
                    t = m.group(0)
                    hits.append({"path": path, "line": ln, "kind": kind, "text": t[:6] + "…" + ("" if len(t) < 14 else t[-2:])})
                    break
            ln += 1
    seen, out = set(), []
    for h in hits:
        k = (h["path"], h["line"], h["kind"])
        if k not in seen: seen.add(k); out.append(h)
    return {"hits": out[:40], "count": len(out)}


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


def do(repo, action, args):
    a = args[0] if args else ""
    cmds = {
        "checkout": [["switch", a]] if not a.startswith(("origin/",) + tuple(r + "/" for r in git(repo, "remote").split()))
                    else [["switch", "--track", a]],
        "checkout-detach": [["switch", "--detach", a]],
        "new-branch": [["switch", "-c", a]],
        # detached HEAD → back on a branch; ff moves the branch up to HEAD first (only offered when it's a fast-forward)
        "reattach": [["switch", a]] if (args[1:2] or [""])[0] != "ff"
                    else [["merge-base", "--is-ancestor", a, "HEAD"], ["branch", "-f", a, "HEAD"], ["switch", a]],
        "merge": [["merge", "--no-edit", a]],
        "merge-ff": [["merge", "--ff-only", a]],
        "merge-abort": [["merge", "--abort"]],
        "merge-continue": [["commit", "--no-edit"]],
        "rebase-continue": [["rebase", "--continue"]],
        "rebase-abort": [["rebase", "--abort"]],
        "rebase-skip": [["rebase", "--skip"]],
        "cherry-pick-continue": [["cherry-pick", "--continue"]],
        "cherry-pick-abort": [["cherry-pick", "--abort"]],
        "stage": [["add", "--", a]],
        "stage-all": [["add", "-A"]] if untracked_mode(repo) != "no" else [["add", "-u"]],
        "unstage": [["restore", "--staged", "--", a]],
        "unstage-all": [["restore", "--staged", "."]],
        "commit": [["commit", "-m", a]],
        "fetch": [["fetch", "--all", "--prune"]],
        "pull": [["pull", "--ff-only"]],
        "push": [["push"]] if git(repo, "rev-parse", "--abbrev-ref", "@{u}", ok=(0, 128)).strip()
                else [["push", "-u", (git(repo, "remote").split() or ["origin"])[0], "HEAD"]],
        "stash": [["stash", "push"] + (["-u"] if untracked_mode(repo) != "no" else []) + ["-m", a or "stash from rice repo viewer"]],
        "stash-pop": [["stash", "pop"]],
        "delete-branch": [["branch", "-d", a]],
        "take-ours": [["checkout", "--ours", "--", a], ["add", "--", a]],
        "take-theirs": [["checkout", "--theirs", "--", a], ["add", "--", a]],
        "mark-resolved": [["add", "--", a]],
        "remove-file": [["rm", "--", a]],
        # on a commit of the graph (2026-11-17)
        "revert": [["revert", "--no-edit", a]],
        "cherry-pick": [["cherry-pick", a]],
        "reset-soft": [["reset", "--soft", a]],
        "reset-mixed": [["reset", "--mixed", a]],
        "branch-at": [["switch", "-c", args[1] if len(args) > 1 else "", a]],
        "tag-at": [["tag", args[1] if len(args) > 1 else "", a]],
        # undo = back to where HEAD was before (soft after a commit: the changes stay staged)
        "undo-soft": [["reset", "--soft", a]],
        "undo-keep": [["reset", "--keep", a]],
        "fetch-quiet": [["fetch", "--all", "--prune", "--quiet"]],
        # 2026-11-17
        "restore": [["reset", "--keep", a]],                      # recovery: the branch goes back to a reflog entry
        "amend-msg": [["commit", "--amend", "--only", "-m", a]],  # only the message (staged changes stay staged)
        "amend-add": [["commit", "--amend", "-m", a]] if a.strip() else [["commit", "--amend", "--no-edit"]],   # + what's staged
        "pull-rebase": [["pull", "--rebase"]],
        "pull-merge": [["pull", "--no-rebase", "--no-edit"]],
        "push-tags": [["push", "--tags"]],
        "stash-apply": [["stash", "apply", a]],
        "stash-pop-ref": [["stash", "pop", a]],
        "stash-drop": [["stash", "drop", a]],
        "track": [["add", "--", a]],
    }
    if action not in cmds:
        return {"ok": False, "out": "unknown action " + action}
    # the dotfiles' work tree is the LIVE config (all of ~): moving HEAD to another commit rewrites every file,
    # and the running desktop reloads it (2026-11-17: an old checkout deleted this very viewer). A branch "here"
    # is only created, not switched to.
    if worktree(repo) == HOME:
        # 2026-11-25: switching branches rewrites the live config just the same; "remove" only untracks (a
        # plain git rm deleted the real file from disk). Same rules as tools/git-guard.sh for the terminal.
        if action in ("checkout", "reattach") and a != git(repo, "rev-parse", "--abbrev-ref", "HEAD").strip():
            return {"ok": False, "out": "not in a config repo: switching branches would turn your whole live config "
                                        "into that branch. Browse its files, or merge it into this one."}
        if action == "remove-file":
            cmds[action] = [["rm", "--cached", "--", a]]
        if action == "checkout-detach":
            return {"ok": False, "out": "not in a config repo: checking out an old commit would turn your whole live config "
                                        "back to it. Browse its files or make a branch there instead."}
        if action == "branch-at":
            cmds[action] = [["branch", args[1] if len(args) > 1 else "", a]]
    log = []
    env, timeout = ENV, 120
    if action == "fetch-quiet":
        env = dict(ENV, GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=8", GIT_ASKPASS="/bin/false")
        timeout = 60
    before = git(repo, "rev-parse", "-q", "--verify", "HEAD", ok=(0, 1, 128)).strip()
    head_ref = git(repo, "symbolic-ref", "-q", "HEAD", ok=(0, 1, 128)).strip()
    if action in ("fetch", "pull", "push", "pull-rebase", "pull-merge", "push-tags"):
        # network: passphrase / password asked in the viewer (git-askpass.sh), never on a missing terminal
        ask = os.path.join(os.environ.get("XDG_RUNTIME_DIR", "/tmp"), "repo-askpass")
        os.makedirs(ask, mode=0o700, exist_ok=True)
        helper = os.path.join(os.path.dirname(os.path.abspath(__file__)), "git-askpass.sh")
        env = dict(ENV, SSH_ASKPASS=helper, SSH_ASKPASS_REQUIRE="force", GIT_ASKPASS=helper,
                   REPO_ASKPASS_DIR=ask, DISPLAY=os.environ.get("DISPLAY", ":0"))
        timeout = 600
    for c in cmds[action]:
        try:
            r = subprocess.run(gitcmd(repo) + list(c), capture_output=True, text=True, env=env, errors="replace",
                               timeout=timeout, stdin=subprocess.DEVNULL, start_new_session=True)
        except subprocess.TimeoutExpired:
            return {"ok": False, "out": f"git {c[0]} timed out"}
        log.append((r.stdout + r.stderr).strip())
        if r.returncode != 0:
            return {"ok": False, "out": "\n".join(x for x in log if x)[-1500:] or f"git {c[0]} failed"}
    after = git(repo, "rev-parse", "-q", "--verify", "HEAD", ok=(0, 1, 128)).strip()
    same_ref = git(repo, "symbolic-ref", "-q", "HEAD", ok=(0, 1, 128)).strip() == head_ref
    # undo is offered when HEAD moved on the same branch (commit, merge, pull, revert, reset…)
    undo = before if before and after != before and same_ref and not action.startswith("undo") else ""
    return {"ok": True, "out": "\n".join(x for x in log if x)[-1500:], "before": undo}


# ---------- stage / unstage / discard part of a file (hunk or lines), 2026-11-17 ----------
def patch_lines(repo, kind, path, hunk, sel, mode):
    """kind work|staged; sel = "*" or comma list of line indexes inside the hunk (0 = first line after @@);
    mode stage (work → index) | unstage (index → work) | discard (drop from the working copy)."""
    raw = git(repo, *(["diff", "--cached"] if kind == "staged" else ["diff"]), "--no-color", "--no-ext-diff",
              "-U3", "--", path, ok=(0, 1))
    head, hunks, cur = [], [], None
    for l in raw.splitlines():
        if l.startswith("@@"):
            cur = [l]; hunks.append(cur)
        elif cur is None:
            head.append(l)
        else:
            cur.append(l)
    hunk = int(hunk)
    if not (0 <= hunk < len(hunks)):
        raise GitError("that part of the diff changed, reopen it")
    pick = None if sel == "*" else {int(x) for x in sel.split(",") if x != ""}
    reverse = mode in ("unstage", "discard")
    body = []
    for i, l in enumerate(hunks[hunk][1:]):
        t = l[:1]
        if t not in "+-" or pick is None or i in pick:
            body.append(l); continue
        # not selected: as if that change did not exist in the patch
        if (t == "+") != reverse:
            continue                       # an addition not taken: leave it out
        body.append(" " + l[1:])           # a removal not taken: it stays → context
    if not any(l[:1] in "+-" for l in body):
        raise GitError("nothing selected")
    patch = "\n".join(head + [hunks[hunk][0]] + body) + "\n"
    args = ["apply", "--recount", "--whitespace=nowarn"] + (["--cached"] if mode != "discard" else []) + (["-R"] if reverse else [])
    git(repo, *args, "-", inp=patch)
    return {"ok": True, "out": ""}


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


def main():
    a = sys.argv[1:]
    if not a:
        print(open(__file__).read().split("\nimport")[0]); return 2
    cmd = a[0]
    try:
        if cmd == "contrib":
            emit(contrib(force="--force" in a)); return 0
        if cmd == "root":
            p = a[1] if len(a) > 1 else os.getcwd()
            r = subprocess.run(["git", "-C", p, "rev-parse", "--show-toplevel"], capture_output=True, text=True)
            emit({"root": r.stdout.strip()} if r.returncode == 0 else {"error": f"{p} is not inside a git repository"})
            return 0
        repo = a[1]
        if cmd == "status": emit(status(repo))
        elif cmd == "graph": emit(graph(repo, int(a[2]) if len(a) > 2 else 400))
        elif cmd == "branches": emit(branches(repo))
        elif cmd == "commit": emit(commit(repo, a[2]))
        elif cmd == "diff": emit(diff(repo, a[2], a[3], a[4] if len(a) > 4 else ""))
        elif cmd == "files": emit(files(repo))
        elif cmd == "filelog": emit(filelog(repo, a[2]))
        elif cmd == "preview": emit(preview(repo, a[2]))
        elif cmd == "conflicts": emit(conflicts(repo))
        elif cmd == "conflict": emit(conflict(repo, a[2]))
        elif cmd == "resolve": emit(resolve(repo, a[2], json.loads(a[3])))
        elif cmd == "do": emit(do(repo, a[2], a[3:]))
        elif cmd == "lines": emit(patch_lines(repo, a[2], a[3], a[4], a[5], a[6]))
        elif cmd == "blame": emit(blame(repo, a[2]))
        elif cmd == "reflog": emit(reflog(repo))
        elif cmd == "newfiles": emit(newfiles(repo, a[2] if len(a) > 2 else ""))
        elif cmd == "scan": emit(scan(repo, a[2]))
        elif cmd == "stashes": emit(stashes(repo))
        elif cmd == "images": emit(images(repo, a[2], a[3], a[4] if len(a) > 4 else ""))
        elif cmd == "compare": emit(compare(repo, a[2], a[3]))
        elif cmd == "rewrite-range": emit(rewrite_range(repo, a[2]))
        elif cmd == "rewrite": emit(rewrite(repo, a[2], json.loads(a[3])))
        elif cmd == "dirty": emit(dirty(repo))
        else:
            emit({"error": "unknown command " + cmd}); return 2
    except GitError as e:
        emit({"error": str(e)})
    except Exception as e:
        emit({"error": f"{type(e).__name__}: {e}"})
    return 0


if __name__ == "__main__":
    sys.exit(main())
