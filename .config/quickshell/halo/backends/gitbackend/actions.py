"""gitbackend.actions — every action that changes the repo (do ACTION) and staging / discarding single lines.

Split out of git-backend.py on 2026-12-03 (it was 1009 lines); the code moved as it was."""
import os, subprocess
from .core import ENV, GitError, HOME, git, gitcmd, untracked_mode, worktree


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
        "pull-rebase": [["pull", "--rebase", "--autostash"]],   # 2026-12-23: uncommitted changes don't block it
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
        helper = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "git-askpass.sh")   # backends/, next to git-backend.py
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
