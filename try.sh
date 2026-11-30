#!/usr/bin/env bash
# try.sh — HALO in a window, before you install anything (2026-11-30). Never uses sudo.
#
#   ./try.sh            open it (from any Wayland desktop: GNOME, KDE, Hyprland, Sway…)
#   ./try.sh --fresh    start again from a clean copy (forgets the settings of earlier tries)
#
# A second Hyprland runs nested in a window of your desktop with its own home, ~/.cache/halo-try/home: a copy
# of this repo, its own settings, fonts and runtime folder. Your real ~ and your session are never written.
# Only the shell and the wallpaper run (hyprland.lua sees HALO_TRY): no idle or auto-lock, no privacy watchers,
# no power, fan or brightness changes, none of your apps restored.
#
# Keys: the main modifier is Alt here (your desktop keeps Super for itself): Alt+Space launcher, Alt+H every
# keybinding, Alt+I Settings. Alt+Shift+M (or closing the window) ends it.
# What can still reach your real system: the power menu (suspend / reboot / shut down are real), volume and
# media keys, and panels that start a service of your session (game mode…) if that service exists there.
set -euo pipefail

REPO="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
T="${XDG_CACHE_HOME:-$HOME/.cache}/halo-try"
H="$T/home"
die() { echo "$*" >&2; exit 1; }

[[ ${1:-} == -h || ${1:-} == --help ]] && { sed -n '2,15p' "$0"; exit 0; }
[[ -n ${WAYLAND_DISPLAY:-} ]] || die "try.sh needs a Wayland desktop to open its window in (WAYLAND_DISPLAY is empty)."
for c in Hyprland quickshell; do command -v "$c" >/dev/null || die "$c is not installed: see the Dependencies in README.md."; done
[[ ${1:-} == --fresh ]] && rm -rf "$T"

# ---- the home: this repo's files at their paths (refreshed each time; settings and wallpapers stay) ----
mkdir -p "$H"
while IFS= read -r -d '' f; do
  case "$f" in README.md|install.sh|uninstall.sh|try.sh|LICENSE|CHANGELOG.md|SECURITY.md|.gitignore|.gitattributes|.github/*) continue ;; esac
  mkdir -p "$H/$(dirname "$f")"
  cp -a "$REPO/$f" "$H/$f"
done < <(git -C "$REPO" ls-files -z)
mkdir -p "$H/.local/share/fonts/halo" "$H/.local/bin"
cp "$H/.config/quickshell/halo/common/fonts/"*.ttf "$H/.local/share/fonts/halo/"
ln -sfn "$H/.config/quickshell/halo/tools/halo.sh" "$H/.local/bin/halo"
if [[ ! -e $H/.config/hypr/settings.json ]]; then
  echo '{ "keys": { "mod": "ALT" } }' > "$H/.config/hypr/settings.json"
  printf -- '-- written by try.sh: Alt is the main modifier inside the window\nreturn { keys = { mod = "ALT" } }\n' > "$H/.config/hypr/settings.lua"
fi

# ---- its own runtime folder; the window, sound and D-Bus still go to your session ----
REAL_RUN="${XDG_RUNTIME_DIR:?}"
RUN="$REAL_RUN/halo-try"; mkdir -p "$RUN"; chmod 700 "$RUN"   # short: a socket path has 108 bytes at most
display="$WAYLAND_DISPLAY"; [[ $display == /* ]] || display="$REAL_RUN/$display"
echo "HALO opens in a window (Alt is the main key there; Alt+Shift+M ends it). Its home: ${H/#$HOME/\~}"
env -u HYPRLAND_INSTANCE_SIGNATURE -u DISPLAY -u HYPRLAND_CMD \
  HOME="$H" XDG_CONFIG_HOME="$H/.config" XDG_CACHE_HOME="$H/.cache" XDG_DATA_HOME="$H/.local/share" \
  XDG_STATE_HOME="$H/.local/state" XDG_RUNTIME_DIR="$RUN" WAYLAND_DISPLAY="$display" \
  PIPEWIRE_RUNTIME_DIR="${PIPEWIRE_RUNTIME_DIR:-$REAL_RUN}" PULSE_RUNTIME_PATH="${PULSE_RUNTIME_PATH:-$REAL_RUN/pulse}" \
  DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=$REAL_RUN/bus}" \
  PATH="$H/.local/bin:$PATH" HALO_TRY=1 HALO_EGL=default \
  "$(command -v start-hyprland || command -v Hyprland)"   # start-hyprland: Hyprland warns when started without it
