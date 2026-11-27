#!/bin/sh
# ac.sh (2026-11-27): exit 0 on mains power, 1 on battery. The charger's name differs between machines
# (AC, ACAD, ADP1, AC0…), so it is the power_supply whose type is "Mains". No charger at all (a desktop) = 0.
#   ac.sh            exit status only
#   ac.sh path       prints the charger's "online" file (empty on a desktop)
for s in /sys/class/power_supply/*; do
    [ "$(cat "$s/type" 2>/dev/null)" = Mains ] || continue
    [ "${1:-}" = path ] && { echo "$s/online"; exit 0; }
    [ "$(cat "$s/online" 2>/dev/null)" = 0 ] && exit 1
    exit 0
done
exit 0
