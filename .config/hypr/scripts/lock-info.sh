#!/usr/bin/env bash
# hyprlock's info lines (hyprlock.conf, label with cmd[]), in waybar's style:
#   lock-info.sh battery → BATTERY 52%   (+52% charging)      — dimmed labels (58%), full value,
#                                                                  like the bar (since 2026-11-12)
#   lock-info.sh music   → PLAYING: Artist - Title            (nothing if nothing plays)
#   lock-info.sh weather → WEATHER: 12° OVERCAST · LISBON   (the clock menu's cache)
#   lock-info.sh next    → NEXT: FRI 06 11:00 Title            (next agenda event, 7 days)
# Output with Pango markup: hyprlock sets the colours ($fg).

case "$1" in
clock)
    # Like the bar: 24 h or 12 h per settings.json → bar.clock24
    if [[ $(jq -r '.bar.clock24 // false' ~/.config/hypr/settings.json 2>/dev/null) == true ]]; then
        date +%H:%M
    else
        date +%-I:%M   # no AM/PM: exactly centred (with AM/PM hyprlock didn't centre it well)
    fi
    ;;
status)
    # A single centred line (no side-by-side items to align): time · battery
    w="$("$0" weather)"; b="$("$0" battery)"
    [[ -n "$w" && -n "$b" ]] && echo "$w        $b" || echo "$w$b"
    ;;
battery)
    bat=$(ls -d /sys/class/power_supply/BAT* 2>/dev/null | head -1)   # BAT0, BAT1… (2026-11-27)
    [[ -r $bat/capacity ]] || exit 0
    cap=$(<"$bat/capacity")
    status=$(<"$bat/status")
    sign=""; [[ $status == Charging || $status == Full ]] && sign="+"
    echo "<span alpha=\"58%\">BATTERY</span> ${sign}${cap}%"   # like the bar's module (dimmed label, full value)
    ;;
music)
    # The player that's playing; if none, the first paused one (a stopped browser doesn't count)
    player=""; label=""
    for want in Playing Paused; do
        for p in $(playerctl -l 2>/dev/null); do
            [[ $(playerctl -p "$p" status 2>/dev/null) == "$want" ]] && { player=$p; break 2; }
        done
    done
    [[ -n $player ]] || exit 0
    label=PLAYING; [[ $want == Paused ]] && label=PAUSED
    artist=$(playerctl -p "$player" metadata artist 2>/dev/null)
    song=$(playerctl -p "$player" metadata title 2>/dev/null)
    [[ -n $artist && -n $song ]] && song="$artist - $song"
    [[ -n $song ]] || exit 0
    (( ${#song} > 60 )) && song="${song:0:59}…"
    song=${song//&/&amp;}; song=${song//</&lt;}; song=${song//>/&gt;}
    echo "<span alpha=\"58%\">${label}</span> ${song}"
    ;;
weather|next)
    # Same backends as the clock menu (calendar-menu), with its cache; they never block for more than 6 s
    b=~/.config/quickshell/halo/backends
    if [[ $1 == weather ]]; then json=$(timeout 6 python3 $b/weather-backend.py 2>/dev/null)
    else json=$(timeout 6 python3 $b/agenda-backend.py month 2>/dev/null); fi
    [[ -n $json ]] || exit 0
    python3 -c '
import datetime as dt, html, json, sys
mode, d = sys.argv[1], json.loads(sys.argv[2])
if mode == "weather":
    n = d.get("now")
    if n:
        loc = d.get("loc", "").upper()
        print("<span alpha=\"58%\">WEATHER</span> " + html.escape("%s° %s" % (n["temp"], n["desc"].upper()) + (" · " + loc if loc else "")))
else:
    now = dt.datetime.now()
    for e in d.get("upcoming", []):
        day = dt.date.fromisoformat(e["date"])
        if e["time"] and dt.datetime.combine(day, dt.time.fromisoformat(e["time"])) < now: continue
        if day < now.date(): continue
        when = "TODAY" if day == now.date() else "TOMORROW" if day == now.date() + dt.timedelta(1) else day.strftime("%a %d").upper()
        t = e["title"] if len(e["title"]) <= 50 else e["title"][:49] + "…"
        print("<span alpha=\"58%\">NEXT</span> " + html.escape(" ".join(x for x in (when, e["time"], t) if x))); break
' "$1" "$json"
    ;;
esac
