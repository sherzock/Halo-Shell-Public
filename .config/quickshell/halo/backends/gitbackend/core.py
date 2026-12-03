"""gitbackend.core — the plumbing: git for a repo (the bare ones in $HOME too), its environment (no prompts, the ssh agent), output.

Split out of git-backend.py on 2026-12-03 (it was 1009 lines); the code moved as it was."""
import json, os, subprocess, time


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


# ======================= repo viewer =======================
def gitdir(repo):
    return git(repo, "rev-parse", "--absolute-git-dir").strip()


def read(p):
    try:
        return open(p, errors="replace").read().strip()
    except OSError:
        return ""
