#!/usr/bin/env bash
# startup.sh [clip] — what depends on Settings at login (hyprland.lua autostart, 2026-11-14):
#   clipboard:  wl-paste --watch cliphist with the clipboard.max limit (startup.sh clip = only that, to
#                 apply it live from the panel)
#   time zone:  region.tz_auto → region.py check (warns if the location's is different; changing it asks for a password)
#   session:    startup.restore = always → restores the previous one without asking
#   welcome:    startup.welcome (on by default); the first start (onboard) on a fresh install
#   settings:   settings-migrate.py, an older settings.json to the current format
S="$HOME/.config/hypr/settings.json"
get() { jq -r "$1" "$S" 2>/dev/null; }

max="$(get '.clipboard.max // 750')"
pkill -f '^wl-paste --watch cliphist'
setsid -f wl-paste --watch cliphist -max-items "$max" store >/dev/null 2>&1
[[ "${1:-}" == clip ]] && exit 0
# an older settings.json (a manual pull, a restored copy) moves to the current format first (2026-11-30)
python3 "$HOME/.config/hypr/scripts/settings-migrate.py" >/dev/null 2>&1
# plugins (2026-12-03): once per user, the pieces that became plugins are installed as they were set; every start,
# plugins.lua (their keys, rules, panels) is written again from what is installed
python3 "$HOME/.config/quickshell/halo/tools/plugins.py" migrate >/dev/null 2>&1
python3 "$HOME/.config/quickshell/halo/tools/plugins.py" sync >/dev/null 2>&1

[[ "$(get '.region.tz_auto // false')" == true ]] && setsid -f "$HOME/.config/hypr/scripts/region.py" check >/dev/null 2>&1

# halo doctor a minute in (2026-12-03): if something HALO leans on is broken, a notice in the island
setsid -f sh -c 'sleep 60; ~/.config/quickshell/halo/tools/doctor.sh --notify' >/dev/null 2>&1
sleep 2   # the bar is up and session.py rotate has already moved the session to "previous"
[[ "$(get '.startup.restore // "ask"')" == always ]] && setsid -f sh -c 'sleep 2; ~/.config/hypr/scripts/session.py restore' >/dev/null 2>&1
# first start (2026-11-30): a fresh install (no marker, settings.json still empty) gets the guided setup
# (onboard/Onboard.qml) instead; it opens the welcome itself when it ends
if [[ ! -e $HOME/.local/state/halo/onboarded && "$(jq -c 'del(.version)' "$S" 2>/dev/null || echo '{}')" == "{}" ]]; then
  for _ in $(seq 1 20); do
    quickshell ipc -c halo call onboard start >/dev/null 2>&1 && exit 0
    sleep 1
  done
fi
[[ "$(get '.startup.welcome // true')" != false ]] && exec "$HOME/.config/quickshell/halo/backends/qs-menu.sh" welcome-menu center
exit 0
