#!/usr/bin/env bash
# doctor.sh — `halo doctor` (2026-12-02): is everything HALO leans on still in place? One pass over the things
# that broke it before, each with what to do about it. Born from the day uwsm was uninstalled while the login
# still went through it (2026-12-01): halo, hypridle and the polkit agent stopped and nothing said why.
#   halo doctor            the report; exit 1 when something is broken (✗), 0 when only warnings (!)
#   halo doctor --quiet    only the problems
#   halo doctor --notify   (2026-12-03, startup.sh a minute after login) silent; when something is broken (✗), a
#                          short notice in the bar's island — not a notification, nothing goes to the history.
#                          Warnings (!) stay quiet: they are for when you run it yourself.
# Checks: packages (check-deps.sh) · login entries whose program is gone · the session target · the shell
# (unit, IPC, failed parts, safe mode, Quickshell built for another Qt) · the services hyprland.lua starts · failed user units · shell / Hyprland
# crashes in the last day · Hyprland config errors · settings.json (valid, values the schema allows) ·
# broken links in HALO's folders · GTK / icon / cursor theme and HALO's fonts · free disk space.
# It only reads and says; nothing is installed, restarted or changed from here.
set -uo pipefail
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
if [[ ${1:-} == --notify ]]; then
  out="$("$0" --quiet 2>&1)"
  n=$(grep -c '✗' <<<"$out")
  if ((n)); then
    first="$(grep -m1 '✗' <<<"$out" | sed 's/^ *✗ *//' | cut -c1-60)"
    quickshell ipc -c halo call island notice "HALO DOCTOR" "run halo doctor · $n problem$( ((n > 1)) && echo s): $first" true >/dev/null 2>&1
  fi
  exit 0
fi
QUIET=0; [[ ${1:-} == --quiet || ${1:-} == -q ]] && QUIET=1
bad=0 warn=0
B=$'\e[1m' R=$'\e[31m' Y=$'\e[33m' G=$'\e[32m' D=$'\e[2m' N=$'\e[0m'
[[ -t 1 ]] || { B=''; R=''; Y=''; G=''; D=''; N=''; }
head_() { ((QUIET)) || printf '\n%s%s%s\n' "$B" "$*" "$N"; }
ok()    { ((QUIET)) || printf '  %s✓%s %s\n' "$G" "$N" "$*"; }
no()    { printf '  %s✗%s %s\n' "$R" "$N" "$1"; [[ -n ${2:-} ]] && printf '    %s→ %s%s\n' "$D" "$2" "$N"; bad=1; }
meh()   { printf '  %s!%s %s\n' "$Y" "$N" "$1"; [[ -n ${2:-} ]] && printf '    %s→ %s%s\n' "$D" "$2" "$N"; warn=1; }
has()   { command -v "$1" >/dev/null 2>&1; }
SETTINGS="$HOME/.config/hypr/settings.json"
SCHEMA="$HOME/.config/hypr/settings.schema.json"
HYPR_LUA="$HOME/.config/hypr/hyprland.lua"

# ---------- packages ----------
head_ "Packages"
deps="$("$HERE/check-deps.sh" --cmd 2>&1)"; drc=$?
fix="$(grep -E '^(sudo|doas) |^Install with' <<<"$deps" | head -1)"   # this distro's line (tools/distro.sh)
while IFS= read -r l; do no "${l#*✗ }"; done < <(grep '✗' <<<"$deps")
((drc == 0)) && ok "everything HALO needs is installed"
while IFS= read -r l; do ((QUIET)) || printf '  %s·%s optional, not installed: %s\n' "$D" "$N" "${l#*· }"; done < <(grep '^  · ' <<<"$deps")
((drc)) && [[ -n $fix ]] && printf '    %s→ %s%s\n' "$D" "$fix" "$N"
# what the installed plugins need (their plugin.json "needs", 2026-12-03)
plist=$(find "${XDG_CONFIG_HOME:-$HOME/.config}/halo/plugins" -mindepth 1 -maxdepth 1 \( -type d -o -type l \) -printf '%f,' 2>/dev/null)
if [[ -n $plist ]]; then
  pdeps="$("$HERE/check-deps.sh" --plugins="$plist" --cmd 2>&1)"
  while IFS= read -r l; do no "plugin: ${l#*✗ }"; done < <(grep '✗' <<<"$pdeps")
  while IFS= read -r l; do no "plugin: ${l#*! }"; done < <(grep '^  ! ' <<<"$pdeps")
  pfix="$(grep -E '^(sudo|doas) |^Install with' <<<"$pdeps" | head -1)"
  [[ -n $pfix ]] && printf '    %s→ %s%s\n' "$D" "$pfix" "$N"
fi

# ---------- login ----------
head_ "Login"
for f in /usr/share/wayland-sessions/*.desktop; do
  [[ -e $f ]] || continue
  name="$(sed -n 's/^Name=//p' "$f" | head -1)"; ex="$(sed -n 's/^Exec=//p' "$f" | head -1)"; prog="${ex%% *}"
  if has "$prog" || [[ -x $prog ]]; then ok "login entry '$name' → $prog"
  else no "login entry '$name' runs $prog, which is not installed: picking it at the login screen fails" \
          "install what provides it (pacman -F / dnf provides / apt-file search $(basename "$prog")) or pick another entry at the login screen"; fi
done
if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]]; then
  if systemctl --user is-active -q graphical-session.target; then ok "graphical-session.target is active (services follow the session)"
  else meh "graphical-session.target is not active: services tied to the session (PartOf=) won't stop or restart with it" \
           "log in through the 'Hyprland (uwsm-managed)' entry"; fi
fi

# ---------- the shell ----------
head_ "Shell"
if systemctl --user is-active -q halo.service; then
  ok "halo.service is running"
  st="$(quickshell ipc -c halo call halo status 2>/dev/null)"
  if [[ $st == \{* ]]; then
    failed="$(jq -r 'to_entries[] | select(.value == "failed") | .key' <<<"$st" | paste -sd' ')"
    n="$(jq '[.[] | select(. == "ok")] | length' <<<"$st")"
    if [[ -n $failed ]]; then no "parts failed: $failed" "halo logs · then halo restart PART"; else ok "it answers: $n parts up, none failed"; fi
  else no "halo.service runs but the shell doesn't answer over IPC" "halo restart (or halo rescue)"; fi
else
  no "halo.service is $(systemctl --user is-active halo.service 2>/dev/null)" "halo rescue (SUPER+CTRL+ALT+R)"
fi
[[ -e $HOME/.local/state/halo/safe-mode ]] && meh "safe mode is on: only the essential parts run" "halo safe off"
# Qt moved under Quickshell (2026-12-16): an AUR / self-built quickshell keeps the Qt it was built with; after a
# Qt update it starts with a COMPATIBILITY WARNING and may crash until it is rebuilt. Quickshell says so in the
# running shell's log (by-id/ID/log.log), which is the one sure source — it only knows once the shell started.
qsid="$(quickshell list -c halo -j 2>/dev/null | jq -r '.[0].id // empty' 2>/dev/null)"
qslog="${XDG_RUNTIME_DIR:-/run/user/$UID}/quickshell/by-id/$qsid/log.log"
if [[ -n $qsid && -r $qslog ]]; then
  qtw="$(grep -m1 -o 'built against Qt [0-9.]* but the system has updated to Qt [0-9.]*' "$qslog" 2>/dev/null)"
  if [[ -n $qtw ]]; then
    qspkg="$(pacman -Qqo "$(command -v quickshell)" 2>/dev/null)"
    no "Quickshell was $qtw: it may crash until it is rebuilt" \
       "rebuild ${qspkg:-quickshell}$([[ -n $qspkg ]] && pacman -Qqm "$qspkg" >/dev/null 2>&1 && echo " from the AUR (yay -S --rebuild $qspkg / paru -S --rebuild $qspkg)"), then halo restart"
  else ok "Quickshell and Qt match"; fi
fi
if [[ -L $HOME/.local/bin/halo && -e $HOME/.local/bin/halo ]] || [[ -x $HOME/.local/bin/halo ]]; then ok "the halo command is in ~/.local/bin"
else meh "the halo command at ~/.local/bin/halo is missing or broken" "ln -sf ~/.config/quickshell/halo/tools/halo.sh ~/.local/bin/halo"; fi

# ---------- services ----------
head_ "Services"
if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} && -r $HYPR_LUA ]]; then
  # the ones hyprland.lua starts at login: stay in step with it instead of keeping a list here
  mapfile -t units < <(grep -oE 'systemctl --user start [^"'"'"';)]+' "$HYPR_LUA" | sed 's/systemctl --user start //' | tr ' ' '\n' | grep -v '^$' | sort -u)
  down=()
  for u in "${units[@]}"; do
    [[ $u == *.* ]] || u="$u.service"
    systemctl --user cat "$u" >/dev/null 2>&1 || continue   # optional ones not installed: check-deps says so
    systemctl --user is-active -q "$u" || down+=("$u")
  done
  if ((${#down[@]})); then no "started at login but not running: ${down[*]}" "systemctl --user start ${down[*]}"
  else ok "all ${#units[@]} services started at login are running"; fi
fi
failedu="$(systemctl --user --failed --no-legend --plain 2>/dev/null | awk '{print $1}' | paste -sd' ')"
if [[ -n $failedu ]]; then no "failed: $failedu" "journalctl --user -u UNIT -b · systemctl --user reset-failed once it's fixed"
else ok "no failed user services"; fi

# ---------- crashes ----------
head_ "Crashes (last 24 h)"
if has coredumpctl; then
  for p in quickshell Hyprland; do
    c=$(coredumpctl list "$p" --since=-24h --no-legend --no-pager 2>/dev/null | grep -c . || true)
    if ((c)); then meh "$p crashed $c time(s)" "coredumpctl info $p · halo problems"; else ok "$p: none"; fi
  done
else ok "coredumpctl not here: skipped"; fi

# ---------- configs ----------
head_ "Configs"
if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && has hyprctl; then
  ce="$(hyprctl configerrors -j 2>/dev/null | jq -r '.[] | select(. != "")' 2>/dev/null)"
  if [[ -n $ce ]]; then no "Hyprland config errors:" "fix them in ~/.config/hypr (the first one: ${ce%%$'\n'*})"
  else ok "Hyprland config: no errors"; fi
fi
if [[ ! -e $SETTINGS ]]; then meh "no settings.json: every setting is at its default" "open Settings (SUPER+I) once"
elif ! jq -e . "$SETTINGS" >/dev/null 2>&1; then no "settings.json is not valid JSON: HALO ignores all of it" "jq . ~/.config/hypr/settings.json shows where"
elif [[ -r $SCHEMA ]]; then
  # a value outside its enum (a renamed option, a hand edit): the part that reads it falls back silently
  odd="$(jq -r --slurpfile s "$SCHEMA" '
      . as $c | $s[0].keys | to_entries[]
      | select(.value.enum != null and .value.type != "map" and .value.type != "list")
      | .key as $k | ($c | getpath($k | split("."))) as $v
      | select($v != null and (.value.enum | map(tostring) | index($v | tostring)) == null)
      | "\($k) = \($v | tostring)  (allowed: \(.value.enum | map(tostring) | join(", ")))"' "$SETTINGS" 2>/dev/null)"
  if [[ -n $odd ]]; then while IFS= read -r l; do meh "setting $l" "change it in Settings (SUPER+I)"; done <<<"$odd"
  else ok "settings.json: valid, every value allowed"; fi
fi

# ---------- links ----------
head_ "Links"
broken="$(find "$HOME/.config/hypr" "$HOME/.config/quickshell" "$HOME/.config/kitty" "$HOME/.config/gtk-3.0" "$HOME/.config/gtk-4.0" \
               "$HOME/.themes" "$HOME/.local/bin" "$HOME/.config/systemd/user" -maxdepth 3 -xtype l 2>/dev/null | sed "s|^$HOME|~|")"
if [[ -n $broken ]]; then while IFS= read -r l; do meh "broken link: $l → $(readlink "${l/#\~/$HOME}")" "point it somewhere real or remove it"; done <<<"$broken"
else ok "no broken links in HALO's folders"; fi

# ---------- look ----------
head_ "Look"
ini="$HOME/.config/gtk-3.0/settings.ini"
gv() { sed -n "s/^$1=//p" "$ini" 2>/dev/null | head -1; }
themed() { local d; for d in "$HOME/.themes" "$HOME/.local/share/$2" "/usr/share/$2"; do [[ -d $d/$1 ]] && return 0; done; return 1; }
t="$(gv gtk-theme-name)"; [[ -n $t ]] && { themed "$t" themes && ok "GTK theme $t" || no "GTK theme '$t' is not installed: apps fall back to Adwaita" "halo's theme centre (SUPER+SHIFT+T) → apply, or apply-theme.sh dark"; }
i="$(gv gtk-icon-theme-name)"; [[ -n $i ]] && { themed "$i" icons && ok "icon theme $i" || meh "icon theme '$i' is not installed" "install it or pick another in gtk-3.0/settings.ini"; }
c="$(gv gtk-cursor-theme-name)"; [[ -n $c && $c != default ]] && { themed "$c" icons && ok "cursor theme $c" || meh "cursor theme '$c' is not installed" "install it or pick another"; }
# wallpaper (2026-12-25): what is on top of each monitor's Background layer is what you see; Hyprland draws
# the newest surface there last, so a restarted awww could hide the horizon while every service looked fine
if [[ -n ${HYPRLAND_INSTANCE_SIGNATURE:-} ]] && has hyprctl && has jq; then
  wmode="$(cat "${XDG_STATE_HOME:-$HOME/.local/state}/halo/wallpaper" 2>/dev/null)"
  [[ -z $wmode || $wmode == horizon ]] && want=halo-wallpaper || want=awww-daemon
  tops="$(hyprctl layers -j 2>/dev/null | jq -r --arg w "$want" 'to_entries[] | .key as $m
    | ([.value.levels["0"][]?.namespace | select(. == "halo-wallpaper" or . == "awww-daemon")] | last // "nothing") as $t
    | select($t != $w) | "\($m): \($t)"' | paste -sd' ')"
  if [[ -n $tops ]]; then
    if [[ $want == halo-wallpaper ]]; then no "the horizon wallpaper is hidden — on top: $tops" "halo restart wallpaper"
    else no "the wallpaper image is not showing — on top: $tops" "systemctl --user restart awww.service"; fi
  else ok "wallpaper: ${wmode:-horizon} is showing"; fi
fi
if has fc-list; then
  fams="$(sed -nE 's/.*readonly property string (display|mono|serif): *"([^"]+)".*/\2/p' "$HERE/../common/Theme.qml")"
  miss=()
  while IFS= read -r f; do [[ -n $f ]] && ! fc-list -q "$f" && miss+=("$f"); done <<<"$fams"
  if ((${#miss[@]})); then no "fonts HALO draws with are missing: ${miss[*]}" "install.sh puts them in ~/.local/share/fonts; or install the matching font packages"
  else ok "HALO's fonts: $(paste -sd, <<<"$fams" | sed 's/,/, /g')"; fi
fi

# ---------- disk ----------
head_ "Disk"
seen=""
for m in / "$HOME"; do
  read -r pct avail tgt < <(LC_ALL=C df --output=pcent,avail,target "$m" 2>/dev/null | tail -1 | tr -d '%')
  [[ -z ${pct:-} || " $seen " == *" $tgt "* ]] && continue   # home on / : once is enough
  seen+=" $tgt"; g=$(( avail / 1048576 ))
  if (( pct >= 95 )); then no "$tgt is $pct% full (${g} GB left): saving settings and the history can fail" "free some space (paccache -r, ~/.cache)"
  elif (( pct >= 90 )); then meh "$tgt is $pct% full (${g} GB left)"
  else ok "$tgt: ${g} GB free ($pct% used)"; fi
done

echo
if ((bad)); then printf '%s✗ something is broken%s — the → lines say what to do\n' "$R" "$N"; exit 1
elif ((warn)); then printf '%s! working, with warnings%s\n' "$Y" "$N"
else printf '%s✓ all good%s\n' "$G" "$N"; fi
exit 0
