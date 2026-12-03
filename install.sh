#!/usr/bin/env bash
# install.sh — puts HALO in your home. Read it before you run it. It uses sudo only to install packages, and only
# when you say so (--deps, or a yes when it asks).
#
#   ./install.sh                  asks what it needs to (missing packages, which plugins), then installs
#   ./install.sh --dry-run        only say what it would do
#   ./install.sh --yes            no questions: the default plugins, packages only with --deps
#   ./install.sh --deps[=all]     install the missing packages HALO needs with your package manager (sudo);
#                                 =all: the optional ones too. Asks first, unless --yes.
#   ./install.sh --plugins=LIST   which of HALO's plugins: ids with commas (clock,repo), default, all or none.
#                                 On an update HALO's plugins become exactly that list.
#   ./install.sh --force          go on even if something HALO needs is missing
#
# What it does, in order:
#   0. Looks at this machine: the distro and its package manager (tools/distro.sh), the GPUs and NVIDIA's driver
#      setup, laptop or desktop, systemd, a Hyprland entry at the login screen, other bars or notification
#      daemons that would start beside HALO. It only warns; it changes nothing there.
#   1. tools/check-deps.sh: missing packages, with the install line for your distro; runs it if you say so.
#   2. Every file of this repo goes to the same path under ~. A file that is already there and differs is
#      moved first to ~/halo-backup-DATE/ (same path), so nothing of yours is lost. An old
#      ~/.config/hypr/hyprland.conf goes there too: Hyprland would read it instead of HALO's hyprland.lua.
#   3. An empty ~/.config/hypr/settings.json (every setting at its default; Settings, Super+I, edits it); an
#      existing one from an older HALO is moved to the current format (hypr/scripts/settings-migrate.py).
#      HALO's plugins: a first install asks which (all optional), an update keeps your choice and offers new ones;
#      what the chosen ones need (cava, git…) is checked and offered right there, not in step 1.
#   4. `halo` and `rice` in ~/.local/bin, HALO's fonts in ~/.local/share/fonts/halo.
#   5. ~/.local/state/halo/manifest (every file it installed, with its checksum) and install (version,
#      where this copy lives), plus uninstall.sh in ~/.local/share/halo/.
# Running it again over an older HALO is an update (`halo update` does that): files you never touched are
# replaced quietly, files you changed are backed up first, files HALO no longer ships are taken away
# (backed up if you had changed them). Everything it prints also goes to ~/.local/state/halo/install.log.
# Nothing starts until you log in to Hyprland: hyprland.lua starts the shell (halo.service) and the helpers.
# 2026-11-30; 2026-12-03: other distros, NVIDIA / no NVIDIA, the plugin chooser, --deps, --yes, the log.
set -euo pipefail

REPO="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
HALO_SRC="$REPO/.config/quickshell/halo"
DRY=0 FORCE=0 YES=0 DEPS="" PLUGINS=""
for a in "$@"; do
  case "$a" in
    --dry-run) DRY=1 ;;
    --force) FORCE=1 ;;
    --yes|-y) YES=1 ;;
    --deps) DEPS=req ;;
    --deps=all) DEPS=all ;;
    --plugins=*) PLUGINS=${a#--plugins=} ;;
    -h|--help) sed -n '2,35p' "$0"; exit 0 ;;
    *) echo "unknown option: $a (see --help)" >&2; exit 2 ;;
  esac
done
# questions only on a terminal, never in a dry run or with --yes
ASK=0; [[ -t 0 && -t 1 ]] && ((!YES && !DRY)) && ASK=1
ask() { local a; read -r -p "  $1 [y/N] " a </dev/tty || return 1; [[ $a == [yY]* ]]; }
STATE="$HOME/.local/state/halo"
if ((!DRY)); then
  mkdir -p "$STATE"
  { echo; echo "=== $(date -Iseconds) install.sh $*"; } >> "$STATE/install.log"
  exec > >(tee -a "$STATE/install.log") 2>&1; TEE=$!
  trap 'exec 1>&- 2>&-; wait "$TEE" 2>/dev/null || true' EXIT
fi
run() { if ((DRY)); then printf '  would: %s\n' "$*"; else "$@"; fi }

echo "== 0. this machine"
# shellcheck source=/dev/null
. "$HALO_SRC/tools/distro.sh"; halo_distro
warn() { echo "  ! $*"; }
form=desktop; compgen -G "/sys/class/power_supply/BAT*" >/dev/null && form=laptop
echo "  $DISTRO_NAME · ${PM:-no package manager HALO knows} · $form"
[[ $DISTRO_FAMILY == arch ]] || echo "  HALO is made and tested on Arch; elsewhere the packages differ (step 1 says which and where)"
# GPUs: NVIDIA needs its driver's modesetting for Hyprland; alone it also needs a few variables (hyprland.lua
# sets them by itself when the NVIDIA card is the only one); with an Intel / AMD beside it HALO leaves it asleep
declare -A gv=()
gl=()
while read -r card vendor driver; do
  gv[$vendor]=1; gl+=("$(tr a-z A-Z <<<"${vendor:0:1}")${vendor:1} ($driver)")
  if [[ $vendor == nvidia ]]; then
    case $driver in
      nvidia) [[ "$(cat /sys/module/nvidia_drm/parameters/modeset 2>/dev/null)" == Y ]] ||
                warn "NVIDIA: nvidia_drm modesetting is off — Hyprland needs it: add nvidia_drm.modeset=1 to the kernel command line" ;;
      nouveau) warn "NVIDIA on nouveau: it works, but slow and hot; NVIDIA's own driver (nvidia-open) suits Hyprland better" ;;
      none) warn "NVIDIA card $card has no driver loaded" ;;
    esac
  fi
done < <(halo_gpus)
echo "  GPU: $(IFS=+; echo "${gl[*]:-none found}" | sed 's/+/ + /g')"
if [[ -n ${gv[nvidia]:-} && -z ${gv[intel]:-}${gv[amd]:-} ]]; then echo "  NVIDIA alone: hyprland.lua sets NVIDIA's variables for Hyprland by itself"
elif [[ -n ${gv[nvidia]:-} ]]; then echo "  two GPUs: HALO draws on the integrated one and leaves the NVIDIA asleep when nothing needs it"
elif [[ -n ${gv[virtual]:-} && ${#gv[@]} == 1 ]]; then echo "  virtual GPU: software rendering — fine to try HALO, slow to use it"
fi
((${#gv[@]})) || warn "no GPU found in /sys/class/drm"
[[ -d /run/systemd/system ]] || warn "no systemd: HALO's shell and helpers are systemd user services (step 1 stops here)"
compgen -G "/usr/share/wayland-sessions/hyprland*.desktop" >/dev/null ||
  warn "no Hyprland entry for a login screen (/usr/share/wayland-sessions): start it from a text console with: Hyprland"
# other shells' pieces that run as user services would start beside HALO (two bars, two notification daemons)
if command -v systemctl >/dev/null; then
  for u in waybar mako dunst swaync hyprpaper swww ags eww; do
    [[ "$(systemctl --user is-enabled "$u.service" 2>/dev/null)" == enabled ]] &&
      warn "$u.service is enabled: it would start beside HALO — systemctl --user disable --now $u"
  done
fi
true

echo; echo "== 1. packages"
deps="$HALO_SRC/tools/check-deps.sh"
# pm_install PKG… — through this distro's package manager (sudo); false if it stopped
pm_install() {
  local pmcmd; read -ra pmcmd <<<"$PM_INSTALL"
  # it runs only after a yes (to the question, which shows the line, or --deps --yes): the package manager
  # doesn't ask a second time
  [[ -n $PM_YES ]] && pmcmd+=("$PM_YES")
  [[ $PM == apt ]] && run sudo apt update
  run "${pmcmd[@]}" "$@" || { echo "  (the package manager stopped; what it did install stays)"; return 1; }
}
depsok=1; bash "$deps" --cmd || depsok=0
mapfile -t need < <(bash "$deps" --pkgs req)
mapfile -t extra < <(bash "$deps" --pkgs opt)
# what to install now: --deps says it, else a question per group (only on a terminal)
take=()
if [[ -n $PM_INSTALL ]] && ((${#need[@]} + ${#extra[@]})); then
  if [[ -n $DEPS ]]; then
    take=("${need[@]}"); [[ $DEPS == all ]] && take+=("${extra[@]}")
    ((YES || DRY || !${#take[@]})) || ask "Install ${#take[@]} package(s) now with: $PM_INSTALL …?" || take=()
  elif ((ASK)); then
    ((${#need[@]})) && ask "Install the ${#need[@]} package(s) HALO needs now ($PM_INSTALL …)?" && take+=("${need[@]}")
    ((${#extra[@]})) && ask "And the ${#extra[@]} optional one(s), one feature each?" && take+=("${extra[@]}")
  fi
fi
if ((${#take[@]})); then
  pm_install "${take[@]}" || true
  ((DRY)) || { echo; depsok=1; bash "$deps" || depsok=0; }
fi
if ((!depsok)); then
  if ((FORCE)); then echo "(going on: --force)"
  elif ((DRY)); then echo "(a real install would stop here; --force goes on anyway)"
  else echo; echo "Install the missing packages and run this again (or add --deps, or --force)."; exit 1; fi
fi

echo; echo "== 2. files"
MANIFEST="$STATE/manifest"            # "sha256  path" of every file the last install put in ~
BACKUP="$HOME/halo-backup-$(date +%Y%m%d-%H%M%S)"
backed=0 copied=0 updated=0 removed=0
backup() {   # backup PATH-FROM-HOME
  run mkdir -p "$BACKUP/$(dirname "$1")"
  run mv "$HOME/$1" "$BACKUP/$1"
  backed=$((backed + 1))
  ((${#before[@]})) && echo "  your edited ~/$1 → backup (HALO's new one replaces it)"
  true
}
# a link counts by where it points (2026-12-03: waybar/scripts is a link to a folder, and sha256sum of a folder
# failed and stopped the install)
sum() { if [[ -L $1 ]]; then printf 'link:%s' "$(readlink "$1")" | sha256sum | cut -d' ' -f1; else sha256sum "$1" 2>/dev/null | cut -d' ' -f1; fi; }
same() { if [[ -L $1 || -L $2 ]]; then [[ -L $1 && -L $2 && "$(readlink "$1")" == "$(readlink "$2")" ]]; else cmp -s "$1" "$2"; fi; }
# PATH-FROM-HOME reached through a link (a folder that became a link): it isn't that file any more, it's the
# file the link leads to, which this install owns under its own name — never remove or back it up by this one
via_link() {
  local rel; rel=$(dirname "$1"); [[ $rel == . || ! -d "$HOME/$rel" ]] && return 1
  [[ "$(cd "$HOME/$rel" && pwd -P)" != "$(cd "$HOME" && pwd -P)/$rel" ]]
}
declare -A before=()                  # what the previous install put there (empty on a first install)
if [[ -s $MANIFEST ]]; then
  while read -r h p; do before["$p"]="$h"; done < "$MANIFEST"
  echo "  updating: $(grep -s '^version=' "$STATE/install" | cut -d= -f2 || echo '?') → $(cat "$REPO/.config/quickshell/halo/VERSION" 2>/dev/null || echo '?')"
fi
untouched() { [[ -n ${before[$1]:-} && "$(sum "$HOME/$1")" == "${before[$1]}" ]]; }
# yours once installed (2026-11-30): put there only when missing, never replaced by an update — your setups,
# and the idle file Settings writes from your idle times
userfile() { case "$1" in .config/hypr/setups.json|.config/hypr/hypridle.conf) return 0 ;; esac; return 1; }
[[ -e "$HOME/.config/hypr/hyprland.conf" ]] && backup ".config/hypr/hyprland.conf"
# 2026-12-03: the backends moved to quickshell/halo/backends and waybar/scripts became a link to them. A HALO from
# before has it as a folder: it goes to the backup (anything of yours in it stays there), the link takes its place
if [[ -d "$HOME/.config/waybar/scripts" && ! -L "$HOME/.config/waybar/scripts" ]]; then
  run mkdir -p "$BACKUP/.config/waybar"; run mv "$HOME/.config/waybar/scripts" "$BACKUP/.config/waybar/scripts"; backed=$((backed + 1))
  echo "  ~/.config/waybar/scripts → the backup: the backends live in ~/.config/quickshell/halo/backends now"
fi
declare -A now=()
manifest=""
while IFS= read -r -d '' f; do
  case "$f" in README.md|install.sh|uninstall.sh|try.sh|LICENSE|CHANGELOG.md|SECURITY.md|.gitignore|.gitattributes|.github/*) continue ;; esac
  now["$f"]=1
  manifest+="$(sum "$REPO/$f")  $f"$'\n'
  if [[ -e "$HOME/$f" || -L "$HOME/$f" ]]; then
    same "$REPO/$f" "$HOME/$f" && continue
    ((${#before[@]})) && userfile "$f" && continue      # an update: it's yours now
    if untouched "$f"; then updated=$((updated + 1)); else backup "$f"; fi
  else copied=$((copied + 1)); fi
  run mkdir -p "$HOME/$(dirname "$f")"
  # a link replaces what is there (cp -a onto a link to a folder would put the copy inside that folder)
  if [[ -L "$REPO/$f" ]]; then run ln -sfn "$(readlink "$REPO/$f")" "$HOME/$f"; continue; fi
  run cp -a "$REPO/$f" "$HOME/$f"
done < <(git -C "$REPO" ls-files -z)
# files the previous HALO had and this one doesn't (a stale .qml would still be loaded by its folder)
for f in "${!before[@]}"; do
  [[ -n ${now[$f]:-} || ! -e "$HOME/$f" ]] && continue
  via_link "$f" && continue
  if untouched "$f"; then run rm -f "$HOME/$f"; else backup "$f"; fi
  removed=$((removed + 1))
  ((DRY)) || rmdir -p --ignore-fail-on-non-empty "$(dirname "$HOME/$f")" 2>/dev/null || true
done
echo "  $copied new, $updated updated, $removed gone, $backed backed up$( ((backed)) && echo " to ${BACKUP/#$HOME/\~}")"

echo; echo "== 3. settings"
if [[ -e "$HOME/.config/hypr/settings.json" ]]; then echo "  keeping your settings.json"
else run sh -c "echo '{}' > \"\$HOME/.config/hypr/settings.json\""; echo "  settings.json: every setting at its default"; fi
# an older HALO's settings.json moves to this version's format (a copy goes to ~/.local/state/halo/settings-backups)
if ((DRY)); then python3 "$REPO/.config/hypr/scripts/settings-migrate.py" --check "$HOME/.config/hypr/settings.json" | sed 's/^/  would migrate: /'
else python3 "$HOME/.config/hypr/scripts/settings-migrate.py" | sed 's/^/  /'; fi
# plugins (2026-12-03): HALO's optional pieces (clock, now playing, the visualizer, the repo viewer…), links in
# ~/.config/halo/plugins so they update with HALO. A first install asks which (or --plugins); an update keeps what
# you have and offers only the ones that are new since the last install (plugins-offered); --plugins on an
# update makes HALO's plugins exactly that list. Later: Settings → Plugins, or halo plugin list.
echo "  plugins:"
PDIR="${XDG_CONFIG_HOME:-$HOME/.config}/halo/plugins"
ids=() names=() descs=() on=()
while IFS=$'\t' read -r id def name desc; do ids+=("$id"); names+=("$name"); descs+=("$desc"); on+=("$def"); done \
  < <(python3 "$HALO_SRC/tools/plugins.py" shipped)
first=1; [[ -e $STATE/plugins-migrated ]] && first=0
have() { [[ -L $PDIR/$1 ]]; }
if [[ -n $PLUGINS ]]; then
  for i in "${!ids[@]}"; do
    case $PLUGINS in default) ;; all) on[i]=1 ;; none) on[i]=0 ;; *) [[ ",$PLUGINS," == *",${ids[i]},"* ]] && on[i]=1 || on[i]=0 ;; esac
  done
  if [[ $PLUGINS != default && $PLUGINS != all && $PLUGINS != none ]]; then
    for x in ${PLUGINS//,/ }; do [[ " ${ids[*]} " == *" $x "* ]] || { echo "  HALO doesn't ship a plugin '$x' (it has: ${ids[*]})"; exit 2; }; done
  fi
elif ((first && ASK)); then
  echo "    HALO ships these, all optional (Settings → Plugins or halo plugin … change them later):"
  while :; do
    for i in "${!ids[@]}"; do
      printf '    %d %s %-11s %s — %s\n' $((i + 1)) "$( ((on[i])) && echo '[x]' || echo '[ ]')" "${ids[i]}" "${names[i]}" "${descs[i]}"
    done
    read -r -p "    numbers to switch (e.g. 2 5), a = all, n = none, Enter = that's it: " a </dev/tty || break
    [[ -z $a ]] && break
    case $a in
      a|all) for i in "${!ids[@]}"; do on[i]=1; done ;;
      n|none) for i in "${!ids[@]}"; do on[i]=0; done ;;
      *) for n in $a; do [[ $n =~ ^[0-9]+$ ]] && ((n >= 1 && n <= ${#ids[@]})) && on[n-1]=$((1 - on[n-1])); done ;;
    esac
  done
elif ((!first)); then
  # an update: what you have stays; HALO's plugins added since the last install are offered once
  offered=" "; [[ -r $STATE/plugins-offered ]] && offered=" $(tr '\n' ' ' < "$STATE/plugins-offered") "   # (none before 2026-12-03)
  for i in "${!ids[@]}"; do
    on[i]=0; have "${ids[i]}" && on[i]=1
    [[ -s $STATE/plugins-offered && $offered != *" ${ids[i]} "* ]] && ! have "${ids[i]}" || continue
    if ((ASK)) && ask "New plugin: ${names[i]} — ${descs[i]}. Install it?"; then on[i]=1
    else echo "    new: ${ids[i]} — ${names[i]} (halo plugin install ${ids[i]})"; fi
  done
fi
pick=()
for i in "${!ids[@]}"; do ((on[i])) && pick+=("${ids[i]}"); done
# what the picked plugins need (their plugin.json "needs": cava, git, /dev/uinput…) is asked here, not in step 1:
# HALO itself doesn't need it. Never stops the install — a plugin without it says so (halo plugin list).
if ((${#pick[@]})); then
  plist=$(IFS=,; echo "${pick[*]}")
  pout=$(bash "$deps" --plugins="$plist" --cmd 2>&1) || true
  grep -q '^Everything' <<<"$pout" || sed 's/^/    /' <<<"$pout"
  mapfile -t pneed < <(bash "$deps" --plugins="$plist" --pkgs req)
  if ((${#pneed[@]})) && [[ -n $PM_INSTALL ]]; then
    if [[ -n $DEPS ]]; then ((YES || DRY)) || ask "Install what those plugins need (${pneed[*]})?" || pneed=()
    elif ((ASK)); then ask "Install what those plugins need (${pneed[*]})?" || pneed=()
    else pneed=(); fi
    ((${#pneed[@]})) && { pm_install "${pneed[@]}" || true; }
  fi
fi
PLUGPY="$HOME/.config/quickshell/halo/tools/plugins.py"
if ((DRY)); then echo "    would have: ${pick[*]:-none}"
elif ((first)); then python3 "$PLUGPY" migrate --only "$(IFS=,; echo "${pick[*]}")"
else
  for i in "${!ids[@]}"; do
    if ((on[i])) && ! have "${ids[i]}"; then python3 "$PLUGPY" install "${ids[i]}" | sed 's/^/    /'
    elif ((!on[i])) && have "${ids[i]}" && [[ -n $PLUGINS ]]; then python3 "$PLUGPY" uninstall "${ids[i]}" | sed 's/^/    /'; fi
  done
fi
((DRY)) || { printf '%s\n' "${ids[@]}" > "$STATE/plugins-offered"; echo "    $(ls "$PDIR" 2>/dev/null | paste -sd' ' || true)"; }

echo; echo "== 4. commands and fonts"
run mkdir -p "$HOME/.local/bin" "$HOME/.local/share/fonts/halo"
run ln -sfn "$HOME/.config/quickshell/halo/tools/halo.sh" "$HOME/.local/bin/halo"
run ln -sfn "$HOME/.config/hypr/scripts/rice.sh" "$HOME/.local/bin/rice"
run cp "$HOME/.config/quickshell/halo/common/fonts/"*.ttf "$HOME/.local/share/fonts/halo/"
((DRY)) || fc-cache -f >/dev/null 2>&1 || true
command -v xdg-user-dirs-update >/dev/null && run xdg-user-dirs-update
# no user manager (a container, an ssh session without lingering): the units load at the next login anyway
command -v systemctl >/dev/null && { run systemctl --user daemon-reload 2>/dev/null || true; }

echo; echo "== 5. manifest"
if ((DRY)); then echo "  would write $STATE/manifest and install, and ~/.local/share/halo/uninstall.sh"
else
  mkdir -p "$STATE" "$HOME/.local/share/halo"
  printf '%s' "$manifest" > "$MANIFEST.new" && mv "$MANIFEST.new" "$MANIFEST"
  # original= the backup of the first install: what you had before HALO (uninstall.sh puts it back). Backups
  # made by updates hold your edits of HALO's own files, which must not come back once HALO is gone.
  original="$(grep -s '^original=' "$STATE/install" | cut -d= -f2- || true)"
  ((backed && ${#before[@]} == 0)) && [[ -z $original ]] && original="$BACKUP"
  {
    echo "version=$(cat "$REPO/.config/quickshell/halo/VERSION" 2>/dev/null || echo unknown)"
    echo "source=$REPO"
    echo "commit=$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo unknown)"
    echo "date=$(date -Iseconds)"
    echo "original=$original"
  } > "$STATE/install"
  [[ -f "$REPO/uninstall.sh" ]] && install -m 755 "$REPO/uninstall.sh" "$HOME/.local/share/halo/uninstall.sh"
  echo "  ${#now[@]} files listed in ${MANIFEST/#$HOME/\~} (halo update / halo uninstall use it)"
fi

cat <<'EOF'

Done. Log in to Hyprland (choose it in your login screen) and HALO starts.
  halo plugin list                 the plugins (Settings → Plugins too)
  Super+H   every keybinding        Super+I   Settings (keys, look, power, sounds…)
  halo status | logs | restart     from a terminal
  halo version | update | report   which HALO this is · get the newest · a bug report to paste
  halo uninstall                   take HALO out again (your backups come back)
EOF
# the optional root steps that apply to this machine, as commands to copy (2026-11-28; the installer itself
# never uses sudo — read each script first, they say what they do at the top)
echo "Optional root steps for this machine (each once, with sudo; README.md → Optional root steps):"
# shellcheck disable=SC2088  # the ~ is for showing, on purpose
H="~/.config"   # shown with ~ so it is short to copy; the shell expands it
echo "  sudo $H/quickshell/halo/boot/install-root.sh            # boot screens and login in HALO's look"
echo "  sudo $H/hypr/scripts/privacy-root-setup.sh              # privacy: DNS shield, camera unplug, ghost hostname"
echo "  sudo $H/hypr/scripts/usb-guard-root-setup.sh            # USB guard while locked"
for h in /sys/class/hwmon/hwmon*; do
    if [[ "$(cat "$h/name" 2>/dev/null)" == hp && -e $h/pwm1_enable ]]; then
        echo "  sudo $H/hypr/scripts/fan-root-setup.sh                  # HP: full-speed fans in game mode / when hot"; break
    fi
done
[[ -d $HOME/.zen ]] && echo "  $H/hypr/zen/install-startpage.sh                         # Zen's new tab = HALO's start page (no sudo)"
ls /sys/class/backlight/* >/dev/null 2>&1 || echo "  echo i2c-dev | sudo tee /etc/modules-load.d/i2c-dev.conf   # desktop: monitor brightness over DDC/CI"
true
