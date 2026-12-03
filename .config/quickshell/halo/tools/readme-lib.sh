#!/usr/bin/env bash
# readme-lib.sh (2026-11-25): shared by tools/readme-shots.sh and tools/readme-video.sh — the README's
# captures, like the old rice's rice-shots.sh / rice-video.sh. Sourced, not run.
#   - demo mode while it runs: $XDG_RUNTIME_DIR/halo-demo (agenda-backend.py and startpage.py show sample
#     events / sites, weather-backend.py no city) + `notif demo true` (sample notifications, never written
#     to the history) — nobody's messages or browsing history end up in public screenshots
#   - a sample identity: user "halo" (Sys.demo via `demo set true` / HALO_DEMO=1 — welcome, lock, SDDM, the
#     start page, fastfetch and the zsh prompt), no VPN server, btop without its process list (preset 2),
#     Zen in a throwaway profile with only HALO's theme (no tabs, no history). The hub's Wi-Fi tab isn't
#     captured: the neighbours' networks say where you live.
#   - ALL windows (every workspace and the scratchpad, the terminal running this included) are moved to a
#     hidden special workspace, special:readme, for the run and put back after: the scratchpad showed up
#     behind the first captures, and the overview / Alt+Tab showed real windows. The list is kept in
#     $XDG_RUNTIME_DIR/halo-readme-stash, so a run that died is undone by the next one. The demo windows
#     (kitty, Zen) open on workspace 1; before every capture `guard` hides any special workspace and puts
#     the focus back there.
#   - everything is put back on exit (EXIT trap): windows, theme (mode, colours, wallpaper, palette),
#     workspace, pointer, demo mode, the start page
# Never presses a key: every scene is opened through IPC or by launching its process (preview modes).
# Can't hang the desktop (2026-11-25, after a video run hung and the PC had to be rebooted):
#   - close_all waited with a bare `wait`, which also waits for gpu-screen-recorder → forever. It waits for
#     its own jobs only now, and every IPC call has a 4 s timeout.
#   - the pointer is never hidden (grim doesn't capture it, gpu-screen-recorder runs with -cursor no)
#   - a watchdog: after READ_ME_MAX seconds (set by each script) the run is ended and everything put back;
#     INT / TERM / HUP end it the same way — from a terminal (Super+Q): pkill -f tools/readme-
set -uo pipefail
HALO="$HOME/.config/quickshell/halo"
T="$HALO/tools"
HS="$HOME/.config/hypr/scripts"
ST="$HOME/.local/state/halo"
RUN="${XDG_RUNTIME_DIR:-/tmp}"
export HALO_DEMO=1    # the lock preview, SDDM's preview, kitty (fastfetch, the prompt) inherit it
FF_DEMO="$HOME/.cache/halo/fastfetch/demo.jsonc"
ZEN_DEMO="$RUN/halo-zen-demo"
STASH_WS='"special:readme"'
STASH_LIST="$RUN/halo-readme-stash"   # "address workspace" per line
ws=""

ipc() { timeout 4 quickshell ipc -c halo call "$@" >/dev/null 2>&1; }
disp() { hyprctl dispatch "$1" >/dev/null 2>&1; }
show_cursor() { hyprctl eval 'hl.config({cursor={invisible=false}})' >/dev/null 2>&1; }

hide_special() {
    local sp
    sp=$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .specialWorkspace.name')
    [[ -n $sp ]] && disp "hl.dsp.workspace.toggle_special(\"${sp#special:}\")" && sleep 0.6
}
guard() {   # before every capture: no special workspace on screen, the focus on the demo workspace
    hide_special
    [[ $(hyprctl activeworkspace -j | jq .id) == "$ws" ]] || { disp "hl.dsp.focus({workspace=$ws})"; sleep 0.5; }
}
close_all() {
    local p pids=()
    ipc plugin close visualizer &
    for p in hub keys settings themes privacy power welcome overview switcher launcher; do ipc "$p" close & pids+=($!); done
    ipc notif closeCenter & pids+=($!)
    wait "${pids[@]}"   # only these: a bare `wait` also waits for the screen recorder
    sleep "${1:-0.7}"
    [[ -n $ws ]] && guard
}

# ---------- windows out of the way ----------
stash_windows() {   # every mapped window → special:readme, least recently used first
    local a w
    : >"$STASH_LIST"
    while read -r a w; do
        [[ -n $a ]] || continue
        echo "$a $w" >>"$STASH_LIST"
        disp "hl.dsp.window.move({workspace=$STASH_WS, follow=false, window=\"address:$a\"})"
    done < <(hyprctl clients -j | jq -r 'sort_by(.focusHistoryID) | reverse | .[] | select(.mapped)
        | select(.workspace.name != "special:readme") | "\(.address) \(.workspace.name)"')
    sleep 0.5
}
unstash_windows() {   # back where they were, in the same order (so tiled layouts come back alike)
    local a w t
    [[ -r $STASH_LIST ]] || return 0
    while read -r a w; do
        [[ -n $a ]] || continue
        if [[ $w =~ ^[0-9]+$ ]]; then t=$w; else t="\"$w\""; fi
        disp "hl.dsp.window.move({workspace=$t, follow=false, window=\"address:$a\"})"
    done <"$STASH_LIST"
    rm -f "$STASH_LIST"
}

# ---------- the original state, read once ----------
orig_mode=$(cat "$ST/theme" 2>/dev/null || echo dark)
orig_colours=$(cat "$ST/colours" 2>/dev/null || echo halo)
orig_wall=$(cat "$ST/wallpaper" 2>/dev/null || echo horizon)
orig_pal=$(cat "$ST/palette.json" 2>/dev/null || echo '{}')
orig_ws=$(hyprctl activeworkspace -j | jq .id)
mode_now="$orig_mode"

set_mode() {   # set_mode dark|light — through the theme centre's own apply, then wait for everything to follow
    [[ $1 == "$mode_now" ]] && return
    echo "  theme → $1"
    bash "$T/theme-apply.sh" "$1" "$orig_colours" "$orig_wall" "$orig_pal" >/dev/null 2>&1
    mode_now="$1"
    sleep 5
}

demo_wins=()
spawn() { setsid -f "$@" >/dev/null 2>&1; }

setup() {
    if [[ -s $STASH_LIST ]]; then echo "  a previous run left windows stashed: putting them back first"; unstash_windows; sleep 0.5; fi
    stash_windows
    ws=1
    touch "$RUN/halo-demo"
    ipc demo set true
    ipc notif demo true
    mkdir -p "${FF_DEMO%/*}"; sed 's/{user-name}/halo/' "$HOME/.config/fastfetch/config.jsonc" >"$FF_DEMO"
    HALO_MODE="$mode_now" "$HS/startpage.py" >/dev/null 2>&1   # sample sites, user
    hide_special
    disp "hl.dsp.focus({workspace=$ws})"
    close_all 1
    trap restore EXIT
    trap 'exit 130' INT; trap 'exit 143' TERM HUP     # → the EXIT trap puts everything back
    ( sleep "${READ_ME_MAX:-600}"; echo "watchdog: ${READ_ME_MAX:-600} s — ending the run" >&2; kill -TERM $$ ) &
    watchdog=$!; disown "$watchdog"
    if ! playerctl -a status 2>/dev/null | grep -q Playing; then
        echo "  note: nothing is playing — the lyrics, island and cava scenes will be empty (play a song with synced lyrics)"
    fi
}

close_demo_windows() {
    pkill -f "^kitty --class halo-demo" 2>/dev/null
    sleep 0.6
}

restored=""
restore() {
    [[ -n $restored ]] && return; restored=1
    [[ -n ${watchdog:-} ]] && kill "$watchdog" 2>/dev/null
    echo "restoring…"
    close_all 0.3
    close_demo_windows
    zen_close
    pkill -f "^quickshell -n -p $HALO/(lock|screensaver|capture|repo)/shell.qml" 2>/dev/null
    pkill -f "^sddm-greeter-qt6" 2>/dev/null
    "$T/screensaver.sh" stop >/dev/null 2>&1
    ipc island demo off
    ipc notif demo false
    ipc demo set false
    rm -rf "$RUN/halo-demo" "$RUN"/halo-lock-snap-*.jpg "$FF_DEMO" "$ZEN_DEMO" "$RUN/halo-sddm-demo"
    unstash_windows
    [[ $mode_now == "$orig_mode" ]] || bash "$T/theme-apply.sh" "$orig_mode" "$orig_colours" "$orig_wall" "$orig_pal" >/dev/null 2>&1
    HALO_MODE="$orig_mode" "$HS/startpage.py" >/dev/null 2>&1   # the real sites again
    show_cursor
    disp "hl.dsp.focus({workspace=$orig_ws})"
}

# ---------- scenes that need a process of their own ----------
terminals() {   # fastfetch (zshrc shows it in kitty), neovim's dashboard, btop — tiled on the demo workspace
    spawn kitty --class halo-demo --directory "$HOME"
    sleep 0.8
    spawn kitty --class halo-demo -e nvim
    sleep 0.8
    spawn kitty --class halo-demo -e btop -p 2   # preset 2: cpu, mem, net — no process list (user names)
    sleep 2.5
}
zen_profile() {   # a throwaway Zen profile with HALO's look only: chrome/ + user.js of the real one
    local real
    real=$(python3 -c '
import os, re
ini = open(os.path.expanduser("~/.zen/profiles.ini")).read()
m = re.search(r"^\[Install[^\]]*\][^\[]*?^Default=(.+)$", ini, re.M)
print(os.path.expanduser("~/.zen/") + m[1].strip() if m else "")' 2>/dev/null)
    rm -rf "$ZEN_DEMO"; mkdir -p "$ZEN_DEMO"
    [[ -n $real && -d $real/chrome ]] && cp -r "$real/chrome" "$ZEN_DEMO/"
    [[ -n $real && -f $real/user.js ]] && cp "$real/user.js" "$ZEN_DEMO/"
    cat >>"$ZEN_DEMO/user.js" <<'JS'
user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);
user_pref("zen.welcome-screen.seen", true);
user_pref("zen.updates.show-update-notification", false);
user_pref("browser.shell.checkDefaultBrowser", false);
user_pref("browser.aboutwelcome.enabled", false);
user_pref("datareporting.policy.dataSubmissionPolicyBypassNotification", true);
user_pref("browser.startup.homepage_override.mstone", "ignore");
JS
}
zen_startpage() {   # a real Zen window on the start page (its tab icon, its chrome in the theme) — demo profile
    local before after a
    zen_profile
    before=$(hyprctl clients -j | jq -r '.[] | select(.class == "zen") | .address')
    spawn zen-browser --no-remote --profile "$ZEN_DEMO" --new-window "file://$HOME/.cache/startpage/index.html"
    for _ in {1..40}; do
        sleep 0.3
        after=$(hyprctl clients -j | jq -r '.[] | select(.class == "zen") | .address')
        for a in $after; do grep -qx "$a" <<<"$before" || { demo_wins+=("$a"); return 0; }; done
    done
    echo "  (Zen window didn't appear)"
}
zen_close() {
    demo_wins=()
    pkill -f "^[^ ]*zen[^ ]* .*--profile $ZEN_DEMO" 2>/dev/null && sleep 0.8
    return 0
}
lock_preview() {   # lock_preview SECONDS [UNLOCK_AFTER] — the lock screen in preview (no session lock, no PAM)
    local o
    for o in $(hyprctl monitors -j | jq -r '.[].name'); do grim -o "$o" -t jpeg -q 85 "$RUN/halo-lock-snap-$o.jpg"; done
    HALO_DEMO=1 LOCK_PREVIEW="$1" LOCK_PREVIEW_UNLOCK="${2:-0}" setsid -f quickshell -n -p "$HALO/lock/shell.qml" >/dev/null 2>&1
}
saver_preview() { "$T/screensaver.sh" start >/dev/null 2>&1; }   # start, not preview: a pointer move doesn't end it
saver_stop() { "$T/screensaver.sh" stop >/dev/null 2>&1; }
repo_viewer() { REPO_PATH="$HOME/halo" setsid -f quickshell -n -p "$HALO/plugins/repo/shell.qml" >/dev/null 2>&1; }
repo_close() { pkill -f "^quickshell -n -p $HALO/plugins/repo/shell.qml"; sleep 0.5; }
capture_frame() { SHOT_UI=frame SHOT_ACTION=copy SHOT_MODE=window setsid -f quickshell -n -p "$HALO/capture/shell.qml" >/dev/null 2>&1; }
capture_close() { pkill -f "^quickshell -n -p $HALO/capture/shell.qml"; sleep 0.4; }
type_query() {   # type_query TEXT — "types" into the launcher through IPC, a letter at a time
    local q="" i
    for (( i = 0; i < ${#1}; i++ )); do q+="${1:i:1}"; ipc launcher search "$q"; sleep 0.11; done
}
