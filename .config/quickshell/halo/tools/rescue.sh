#!/usr/bin/env bash
# rescue.sh UNIT (2026-11-24): the HALO version of rice-doctor.sh's "failed" branch. Hooked to the shell unit's
# OnFailure (cut-over: halo.service → OnFailure=halo-failed@%n.service → this). OnFailure runs after every
# crash, also the ones systemd restarts on its own: act only once it gave up (unit "failed"). The rescue
# screen (rescue/Rescue.qml) runs as its own transient unit — anything started from the OnFailure oneshot's
# cgroup dies with it — and the unit name keeps it to one at a time.
#   rescue.sh halo.service     (RESCUE_PREVIEW=1 rescue.sh … to look at it without it doing anything)
unit="${1:-halo.service}"; unit="${unit%.service}.service"
QML="$HOME/.config/quickshell/halo/rescue/shell.qml"
if [[ ${RESCUE_PREVIEW:-} != 1 && ${RESCUE_FORCE:-} != 1 ]]; then
    sleep 0.5
    systemctl --user is-failed -q "$unit" || exit 0
fi
count=$(systemctl --user show "$unit" -p NRestarts --value 2>/dev/null)
# seconds between the first and the last start of this crash loop (the last NRestarts + 1 starts)
span=$(journalctl --user -u "$unit" -b -o short-unix --no-pager 2>/dev/null | awk -v c="$(( ${count:-0} + 1 ))" '/: Start(ed|ing) / {t[n++]=$1} END {if (n>1) {f=n-c; if (f<0) f=0; printf "%d", t[n-1]-t[f]}}')
# while the old rice is installed, offer it as a way out (B on the rescue screen)
fallback=""; [[ $unit == halo.service ]] && systemctl --user cat rice.service >/dev/null 2>&1 && fallback=rice.service
systemctl --user is-active -q halo-rescue.service ||
    systemd-run --user --quiet --collect --unit=halo-rescue \
        --setenv=RESCUE_UNIT="$unit" --setenv=RESCUE_COUNT="${count:-0}" --setenv=RESCUE_SPAN="${span:-0}" \
        --setenv=RESCUE_PREVIEW="${RESCUE_PREVIEW:-}" \
        --setenv=RESCUE_FALLBACK="$fallback" \
        /usr/bin/quickshell -n -p "$QML"
