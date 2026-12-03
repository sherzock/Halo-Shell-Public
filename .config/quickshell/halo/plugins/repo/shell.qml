// The repo viewer's own short-lived process (the repo plugin's app): repo.sh runs `quickshell -n -p …/plugins/repo/shell.qml` with
// REPO_PATH. By URL: see wallpaper/shell.qml
import Quickshell
ShellRoot {
    LazyLoader { active: true; source: "file://" + Quickshell.shellDir + "/Repo.qml" }
}
