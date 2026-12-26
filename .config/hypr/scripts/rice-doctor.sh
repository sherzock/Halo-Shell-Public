#!/usr/bin/env bash
# rice-doctor.sh — desktop health (2026-11-14).
#   rice-doctor.sh            → readable report: services, Hyprland config errors, kitty, deps
#   rice-doctor.sh json       → the same as JSON (Settings → System shows it)
#   rice-doctor.sh failed UNIT → called by rice-failed@.service when a service gives up after its retries:
#                               a critical notice with a button to retry it
#   rice-doctor.sh fix        → restarts the rice's failed services (by exact name, never the session)
#   rice-doctor.sh qml        → only the QML syntax check (useful before restarting a panel)
set -uo pipefail
# halo = the HALO shell, every always-on part in one process (quickshell/halo; was rice until 2026-11-25)
UNITS=(halo hypr-eq battery-alert power-mode clip-guard privacy-watch screensaver-filter usb-watch)
DEPS=(quickshell hyprctl kitty jq nmcli bluetoothctl wpctl pactl playerctl cliphist wl-copy grim hyprsunset
      hypridle hyprlock fastfetch magick powerprofilesctl)

failed_units() {
  for u in "${UNITS[@]}"; do
    [[ -f "$HOME/.config/systemd/user/$u.service" || -f "$HOME/.config/systemd/user/${u%@*}@.service" ]] || continue
    st=$(systemctl --user is-active "$u.service" 2>/dev/null)
    [[ $st == active || $st == activating ]] || echo "$u"
  done
}

# Syntax errors in Quickshell's .qml files (the qmllint in /usr/bin is another tool and says nothing)
qml_errors() {
  local q=/usr/lib/qt6/bin/qmllint
  [[ -x $q ]] || return 0
  find "$HOME/.config/quickshell" -name '*.qml' -print0 \
    | xargs -0 -P8 -n4 "$q" 2>&1 | grep -F '[syntax]' | sed "s|^Warning: $HOME/.config/quickshell/||; s| \[syntax\]||" | head -5
}
# Services that restarted by themselves since they started (failures that "heal" silently)
restarted_units() {
  for u in "${UNITS[@]}"; do
    n=$(systemctl --user show -p NRestarts --value "$u.service" 2>/dev/null)
    [[ ${n:-0} -gt 0 ]] && echo "$u×$n"
  done
}
# Errors of the rice's services in the last 24 h
recent_errors() {
  local args=(); for u in "${UNITS[@]}"; do args+=(-u "$u.service"); done
  journalctl --user "${args[@]}" -p err --since -24h --no-pager -o cat 2>/dev/null | grep -vc '^\s*$'
}

# State of the rice shell's parts (JSON), or empty if it doesn't answer (2 tries: it may be starting)
rice_parts() {
  local r
  for _ in 1 2; do
    r=$(timeout 2 quickshell ipc -c halo call halo status 2>/dev/null)
    [[ $r == \{* ]] && { echo "$r"; return; }
    sleep 1.5
  done
}

case "${1:-report}" in
  qml)
    e=$(qml_errors); [[ -z $e ]] && echo "qml        syntax OK" || { echo "$e"; exit 1; } ;;
  failed)
    u="${2%.service}"
    log=$(journalctl --user -u "$u.service" -n 3 --no-pager -o cat 2>/dev/null | tail -1 | cut -c1-140)
    # rice holds the notification daemon: with it down a notify-send has nobody to show it. The rescue
    # banner is its own self-contained Quickshell process (quickshell/rescue), one at a time.
    # OnFailure runs after every crash, also the ones systemd restarts on its own: only act once it gave
    # up (unit "failed"; while it retries it is "activating"). Own transient unit: anything started from
    # this oneshot's cgroup is killed when it ends. The unit name keeps it to one banner.
    # also in `halo problems` (2026-11-28)
    # 2026-12-25: that "once it gave up" was never checked, so every restarted crash told "stopped… not
    # restarted". Wait out the restart (RestartSec is 1–5 s in HALO's units): back up or retrying → quiet.
    for _ in {1..15}; do
      st=$(systemctl --user show "$u.service" -p ActiveState --value 2>/dev/null)
      [[ $st == active ]] && exit 0
      [[ $st == failed || $st == inactive ]] && (( _ > 8 )) && break
      sleep 1
    done
    [[ $(systemctl --user show "$u.service" -p ActiveState --value 2>/dev/null) == active ]] && exit 0
    printf '%s\t%s\t%s\t%s\n' "$(date +%T)" "service" "$u stopped (crashed, not restarted)" "$log" >> "${XDG_RUNTIME_DIR:-/tmp}/halo-problems.log"
    act=$(timeout 120 notify-send -u critical -a "System" -A retry=Retry -A log=Log \
          "${u} stopped" "It crashed several times and was not restarted.${log:+\n$log}" 2>/dev/null)
    case "$act" in
      retry) systemctl --user reset-failed "$u.service"; systemctl --user start "$u.service" ;;
      log)   "$HOME/.config/hypr/scripts/app.sh" run --hold journalctl --user -u "$u.service" -n 80 --no-pager & disown ;;
    esac ;;
  fix)
    # alive but not answering over IPC (menus, OSD and launcher depend on it): restarted by exact name
    if systemctl --user is-active -q halo.service && [[ -z $(rice_parts) ]]; then
      systemctl --user restart halo.service && echo "restarted halo (IPC was not answering)"
    fi
    for u in $(failed_units); do
      systemctl --user reset-failed "$u.service" 2>/dev/null
      systemctl --user start "$u.service" && echo "restarted $u"
    done ;;
  json|report)
    mapfile -t bad < <(failed_units)
    cfgerr=$(hyprctl configerrors 2>/dev/null | grep -v '^\s*$' | head -5)
    kit=$(kitty +runpy 'from kitty.config import load_config; load_config()' 2>&1 | grep -iE 'error|invalid' | head -3)
    miss=(); for d in "${DEPS[@]}"; do command -v "$d" >/dev/null || miss+=("$d"); done
    qml=$(qml_errors)
    parts=$(rice_parts)
    partbad=$(jq -r 'to_entries | map(select(.value == "failed") | .key) | join(" ")' <<<"${parts:-{\}}" 2>/dev/null)
    partn=$(jq -r 'to_entries | map(select(.value == "ok")) | length' <<<"${parts:-{\}}" 2>/dev/null)
    partall=$(jq -r 'length' <<<"${parts:-{\}}" 2>/dev/null)
    mapfile -t rst < <(restarted_units)
    errs=$(recent_errors)
    # settings.json against settings.schema.json (2026-11-16): only the errors (unknown key, wrong type…)
    sset=$(python3 "$HOME/.config/hypr/scripts/settings-schema.py" validate 2>&1 | grep '^error' | sed 's/^error  //' | head -5)
    if [[ ${1:-report} == json ]]; then
      jq -cn --argjson n "${#UNITS[@]}" \
        --arg bad "${bad[*]:-}" --arg cfg "$cfgerr" --arg kit "$kit" --arg miss "${miss[*]:-}" \
        --arg qml "$qml" --arg rst "${rst[*]:-}" --argjson errs "${errs:-0}" --arg partbad "$partbad" --arg sset "$sset" \
        '{services: $n, failed: ($bad | split(" ") | map(select(. != ""))), hypr_errors: ($cfg | split("\n") | map(select(. != ""))),
          kitty_errors: ($kit | split("\n") | map(select(. != ""))), missing: ($miss | split(" ") | map(select(. != ""))),
          qml_errors: ($qml | split("\n") | map(select(. != ""))), restarted: ($rst | split(" ") | map(select(. != ""))),
          errors_24h: $errs, parts_failed: ($partbad | split(" ") | map(select(. != ""))),
          settings_errors: ($sset | split("\n") | map(select(. != "")))}'
    else
      echo "services   $(( ${#UNITS[@]} - ${#bad[@]} ))/${#UNITS[@]} running${bad:+  · down: ${bad[*]}}"
      echo "shell      ${partn:-0}/${partall:-0} parts loaded${partbad:+  · failed: $partbad}$([[ -z $parts ]] && echo '  (rice shell not answering)')$([[ -e $HOME/.local/state/rice/safe-mode ]] && echo '  · SAFE MODE (rice safe off)')"
      echo "hyprland   ${cfgerr:-config OK}"
      echo "kitty      ${kit:-config OK}"
      echo "deps       ${miss[*]:-all present}"
      echo "qml        ${qml:-syntax OK}"
      echo "settings   ${sset:-settings.json OK}"
      echo "restarts   ${rst[*]:-none}"
      echo "errors     ${errs:-0} in the last 24 h$([[ ${errs:-0} -gt 0 ]] && echo '  (journalctl --user -p err --since -24h)')"
      [[ ${#bad[@]} -eq 0 && -z $cfgerr && -z $kit && ${#miss[@]} -eq 0 && -z $qml && -z $partbad && -n $parts && -z $sset ]]
    fi ;;
  *) sed -n 2,9p "$0"; exit 2 ;;
esac
