"""gitbackend.contrib — the commit grid on the desktop (the commits plugin): your commits of the last year in every local repo.

Split out of git-backend.py on 2026-12-03 (it was 1009 lines); the code moved as it was."""
import datetime as dt, json, os, subprocess, time
from .core import CACHE, CONTRIB, ENV, HOME, REPOS_IDX, home_bare


# ======================= commit grid =======================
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
    for d in sorted(os.listdir(HOME)):                          # bare repos in ~ (dotfiles, halo)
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
        for k in ("user.email", "user.name"):       # the repo's local identity, if it has one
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
        d -= dt.timedelta(days=1)           # the streak doesn't break until today ends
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
