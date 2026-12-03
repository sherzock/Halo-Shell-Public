#!/usr/bin/env python3
# git-backend.py — git data for the rice (one JSON line per call).
# Commit grid on the desktop (the commits plugin, plugins/commits):
#   git-backend.py contrib                 {"days": {"YYYY-MM-DD": n}, "total", "streak", "best", "today", "repos": [...]}
#                                          (your commits of the last year in every local repo; 10 min cache)
# Repo viewer (the repo plugin, plugins/repo):
#   git-backend.py root PATH               {"root"} or {"error"}
#   git-backend.py status REPO             HEAD, upstream, state (merge/rebase/…), files, help in sentences
#   git-backend.py graph REPO [N]          last N commits of every branch with lanes to draw the graph
#   git-backend.py branches REPO           local/remote branches and tags with ahead/behind against HEAD
#   git-backend.py commit REPO SHA         message, author, files (+/-)
#   git-backend.py diff REPO KIND PATH [SHA]   KIND = work | staged | commit | untracked
#   git-backend.py files REPO              the repo's files with their status
#   git-backend.py filelog REPO PATH       a file's history (--follow)
#   git-backend.py preview REPO BRANCH     merge simulation (git merge-tree): ff, commits, conflicts, touching nothing
#   git-backend.py conflicts REPO          conflicted files + what "ours"/"theirs" mean in this operation
#   git-backend.py conflict REPO PATH      the file split in pieces: text and conflicts (ours/base/theirs)
#   git-backend.py resolve REPO PATH JSON  applies {id: ours|theirs|both|both-rev|base} and rewrites the file
#   git-backend.py do REPO ACTION [ARGS]   actions (see ACTIONS); never asking on the terminal
#   (2026-11-17) reflog REPO · newfiles REPO [DIR] · scan REPO staged|push · stashes REPO · images REPO KIND PATH [SHA]
#   compare REPO A B · rewrite REPO BASE PLANJSON · dirty REPO (bar: uncommitted changes / unpushed commits)
# (2026-12-03) the code lives in gitbackend/ next to this file: core, contrib, inspect, merge, secrets, actions
import json, os, subprocess, sys

sys.path.insert(0, os.path.dirname(os.path.realpath(__file__)))
from gitbackend.core import GitError, emit
from gitbackend.contrib import contrib
from gitbackend.inspect import blame, branches, commit, compare, diff, dirty, filelog, files, graph, images, newfiles, reflog, stashes, status
from gitbackend.merge import conflict, conflicts, preview, resolve, rewrite, rewrite_range
from gitbackend.secrets import scan
from gitbackend.actions import do, patch_lines  # noqa: E402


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
