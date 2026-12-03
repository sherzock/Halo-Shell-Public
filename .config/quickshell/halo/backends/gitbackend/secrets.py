"""gitbackend.secrets — the secrets scan of what is staged / about to be pushed.

Split out of git-backend.py on 2026-12-03 (it was 1009 lines); the code moved as it was."""
import os, re
from .core import git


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
