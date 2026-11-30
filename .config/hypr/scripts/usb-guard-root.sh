#!/usr/bin/env bash
# USB guard (root; root's copy in /usr/local/bin/hypr-usb-guard, installed by usb-guard-root-setup.sh).
# With the screen locked, an unknown device plugged into an EXTERNAL USB port (connect_type hotplug)
# is deauthorised at once (no driver: a "USB stick" posing as a keyboard can't
# type). Internal ones (laptop keyboard, camera, bluetooth: connect_type "not used") are never touched:
# if something fails, USB works as always (it never leaves you without a keyboard to unlock).
#   lock | unlock        called by hypr/scripts/lock.sh around hyprlock; unlock prints what was blocked (JSON)
#   allow BUSID          authorise a blocked device (e.g. 3-4.2) and remember it as known
#   udev BUSID           udev rule /etc/udev/rules.d/90-hypr-usb-guard.rules (on plug)
#   remember-current     marks the external devices plugged in now as known
#   status               JSON {locked, blocked: [...]}
set -uo pipefail
export PATH=/usr/bin
RUN=/run/hypr-usb-guard
KNOWN=/etc/hypr-usb-guard/known
SYS=/sys/bus/usb/devices
mkdir -p "$RUN" /etc/hypr-usb-guard
touch "$KNOWN"

valid_id() { [[ "$1" =~ ^[0-9]+-[0-9]+(\.[0-9]+)*$ && -f "$SYS/$1/authorized" ]]; }
attr()     { cat "$SYS/$1/$2" 2>/dev/null | tr -d '\n\t"\\' ; }
ident()    { printf '%s:%s:%s' "$(attr "$1" idVendor)" "$(attr "$1" idProduct)" "$(attr "$1" serial)"; }
external() { [[ "$(attr "$1" port/connect_type)" == hotplug || ( ! -e "$SYS/$1/port/connect_type" && "$(attr "$1" removable)" == removable ) ]]; }
classes()  { cat "$SYS/$1"/*:*/bInterfaceClass 2>/dev/null | sort -u | tr '\n' ' '; }

case "${1:-}" in
  lock)   touch "$RUN/locked"; : > "$RUN/blocked" ;;
  unlock)
    rm -f "$RUN/locked"
    if [[ -s "$RUN/blocked" ]]; then sed 's/$/,/' "$RUN/blocked" | sed '$ s/,$//' | { echo '['; cat; echo ']'; }; else echo '[]'; fi ;;
  allow)
    valid_id "${2:-}" || { echo "invalid device" >&2; exit 2; }
    echo 1 > "$SYS/$2/authorized"
    id=$(ident "$2"); grep -qxF "$id" "$KNOWN" || echo "$id" >> "$KNOWN"
    [[ -f "$RUN/blocked" ]] && grep -v "\"id\":\"$2\"" "$RUN/blocked" > "$RUN/blocked.tmp"; mv -f "$RUN/blocked.tmp" "$RUN/blocked" 2>/dev/null
    echo ok ;;
  udev)
    [[ -f "$RUN/locked" ]] || exit 0
    valid_id "${2:-}" || exit 0
    external "$2" || exit 0
    grep -qxF "$(ident "$2")" "$KNOWN" && exit 0
    echo 0 > "$SYS/$2/authorized"
    printf '{"id":"%s","vendor":"%s","product":"%s","usb":"%s:%s","classes":"%s","t":%s}\n' \
        "$2" "$(attr "$2" manufacturer)" "$(attr "$2" product)" "$(attr "$2" idVendor)" "$(attr "$2" idProduct)" \
        "$(classes "$2")" "$(date +%s)" >> "$RUN/blocked"
    logger -t hypr-usb-guard "blocked $2 $(ident "$2") while locked" ;;
  remember-current)
    for d in "$SYS"/*; do
        b=$(basename "$d"); valid_id "$b" || continue; external "$b" || continue
        id=$(ident "$b"); grep -qxF "$id" "$KNOWN" || echo "$id" >> "$KNOWN"
    done
    wc -l < "$KNOWN" ;;
  status)
    printf '{"locked":%s,"blocked":%s}\n' "$([[ -f $RUN/locked ]] && echo true || echo false)" \
        "$( [[ -s $RUN/blocked ]] && { echo '['; sed 's/$/,/' "$RUN/blocked" | sed '$ s/,$//'; echo ']'; } || echo '[]')" ;;
  *) echo "uso: $0 lock|unlock|allow BUSID|udev BUSID|remember-current|status" >&2; exit 1 ;;
esac
