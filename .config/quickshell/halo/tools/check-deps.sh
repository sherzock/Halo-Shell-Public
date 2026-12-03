#!/usr/bin/env bash
# check-deps.sh — what HALO needs, before it starts (2026-11-26, for people installing it).
#   check-deps.sh            list what is missing; exit 1 if something required is missing
#   check-deps.sh --cmd      also print one install line for this distro's package manager (--pacman: the same)
#   check-deps.sh --pkgs req|opt|all   only the missing packages, one per line (install.sh runs them through
#                                      the package manager when you say yes)
# 2026-12-03: other distros (tools/distro.sh): Fedora / openSUSE install by command path, Debian / Ubuntu by their
# own names, and what a family's repos lack is listed with where to get it instead of a pacman line.
# Required = without it a part of the shell doesn't start or a core feature breaks (the lock, the bar, sound,
# the wallpaper). Optional = one feature goes quiet (OCR, recording, the VPN of ghost mode…). Nothing is
# installed from here: it only says what to install.
set -uo pipefail
# shellcheck source=distro.sh
. "$(dirname "$(readlink -f "$0")")/distro.sh"; halo_distro
MODE=${1:-}
[[ $MODE == --pkgs ]] && exec 3>&1 >/dev/null   # only the package list, on the real stdout

# command  package  what for
REQUIRED=(
  "Hyprland hyprland the compositor (0.57 or newer: the config is Lua)"
  "quickshell quickshell the shell itself"
  "hypridle hypridle idle: dim, lock, screen off, suspend"
  "hyprlock hyprlock the fallback lock screen"
  "hyprsunset hyprsunset night light and software brightness"
  "jq jq every backend reads settings.json with it"
  "python3 python the watchers and most backends"
  "pw-play pipewire-audio sounds"
  "wpctl wireplumber volume"
  "pactl libpulse audio devices"
  "playerctl playerctl media keys and the music panel"
  "notify-send libnotify notifications from scripts"
  "grim grim screenshots, the lock's frozen desktop"
  "slurp slurp choosing a region"
  "wl-copy wl-clipboard the clipboard"
  "cliphist cliphist clipboard history"
  "magick imagemagick wallpapers and thumbnails"
  "ffmpeg ffmpeg wallpaper colours, recordings"
  "awww awww the photo wallpaper (awww-daemon)"
  "cava cava the visualizer plugin's sound bars"
  "xdg-user-dir xdg-user-dirs the Downloads / Pictures folders in your language"
  "fc-list fontconfig fonts"
)
OPTIONAL=(
  "/usr/lib/systemd/user/hyprpolkitagent.service hyprpolkitagent password prompts when an app asks for admin rights (polkit)"
  "nmcli networkmanager Wi-Fi in the hub"
  "bluetoothctl bluez-utils Bluetooth in the hub"
  "upower upower battery (laptops)"
  "powerprofilesctl power-profiles-daemon power profiles"
  "brightnessctl brightnessctl backlight on screens that have one"
  "hyprpicker hyprpicker the colour picker"
  "satty satty editing a screenshot"
  "tesseract tesseract text from a screenshot (OCR)"
  "gpu-screen-recorder gpu-screen-recorder screen recording"
  "dnscrypt-proxy dnscrypt-proxy the DNS shield (privacy)"
  "kitty kitty the default terminal"
  "wtype wtype typing from the launcher"
  "checkupdates pacman-contrib the update count"
  "lsusb usbutils the USB guard's device names"
  "udisksctl udisks2 mounting USB drives by themselves (usb-watch.py)"
  "zenity zenity importing settings from a file"
  "fprintd-list fprintd unlocking with a fingerprint (laptops with a reader)"
  "ddcutil ddcutil brightness of external monitors (desktops)"
)

missing_req=() missing_opt=() pkgs_req=() pkgs_opt=() norepo=()
check() {   # check KIND "cmd pkg what…"
  local cmd pkg what p
  read -r cmd pkg what <<<"$2"
  p=$(halo_pkg "$cmd" "$pkg")
  [[ $p == - ]] && return 0                             # not needed on this distro (pacman-contrib)
  if [[ $cmd == /* ]]; then [[ -e $cmd ]] && return 0   # a file (a service with no command in PATH)
  else command -v "$cmd" >/dev/null 2>&1 && return 0; fi
  local shown=${p:-$pkg}; [[ $shown == /* ]] && shown=$pkg
  if [[ $1 == req ]]; then missing_req+=("$cmd ($shown) — $what"); else missing_opt+=("$cmd ($shown) — $what"); fi
  if [[ -z $p ]]; then norepo+=("$pkg")
  elif [[ $1 == req ]]; then pkgs_req+=("$p"); else pkgs_opt+=("$p"); fi
}
for l in "${REQUIRED[@]}"; do check req "$l"; done
for l in "${OPTIONAL[@]}"; do check opt "$l"; done

# Python's GObject bindings (the screensaver's idle filter)
if ! python3 -c 'import gi' 2>/dev/null; then missing_req+=("python gi (python-gobject) — the screensaver's idle filter"); pkgs_req+=("$(halo_pkg - python-gobject)"); fi
# the shell and its helpers are systemd user services (halo.service…): no systemd, no HALO (Void, Artix, Gentoo
# with OpenRC). /run/systemd/system exists only when systemd is the init.
[[ -d /run/systemd/system || -n ${HALO_OS_RELEASE:-} ]] || missing_req+=("systemd — HALO's shell and helpers are systemd user services; this system runs another init")
# Hyprland's version: the config is Lua (0.57+)
if command -v hyprctl >/dev/null 2>&1; then
  v="$(hyprctl version -j 2>/dev/null | jq -r '.tag // empty' 2>/dev/null | tr -d v)"
  if [[ -n "$v" ]] && [[ "$(printf '%s\n0.57.0\n' "${v%%-*}" | sort -V | head -1)" != 0.57.0 ]]; then
    missing_req+=("Hyprland $v is too old — 0.57 or newer (Lua config)")
  fi
fi

if ((${#missing_req[@]})); then
  echo "Missing — HALO needs these:"; printf '  ✗ %s\n' "${missing_req[@]}"
fi
if ((${#missing_opt[@]})); then
  echo "Optional — one feature each:"; printf '  · %s\n' "${missing_opt[@]}"
fi

if [[ $MODE == --pkgs ]]; then   # (the lists above went to the terminal too: install.sh shows them)
  case ${2:-all} in req) set -- "${pkgs_req[@]}" ;; opt) set -- "${pkgs_opt[@]}" ;; *) set -- "${pkgs_req[@]}" "${pkgs_opt[@]}" ;; esac
  (($#)) && printf '%s\n' "$@" | sort -u >&3
  exit 0
fi
((${#missing_req[@]} + ${#missing_opt[@]})) || echo "Everything HALO uses is installed."
if [[ $MODE == --cmd || $MODE == --pacman ]] && ((${#pkgs_req[@]} + ${#pkgs_opt[@]})); then
  all=$(printf '%s\n' "${pkgs_req[@]}" "${pkgs_opt[@]}" | sort -u | tr '\n' ' ')
  if [[ -n $PM_INSTALL ]]; then echo; echo "$PM_INSTALL ${all% }"
  else echo; echo "Install with your package manager (Arch's names): ${all% }"; fi
fi
if ((${#norepo[@]})) || { ((${#missing_req[@]} + ${#missing_opt[@]})) && [[ $DISTRO_FAMILY != arch ]]; }; then
  echo; echo "On $DISTRO_NAME:"
  ((${#norepo[@]})) && echo "  not in its repos: ${norepo[*]}"
  halo_family_notes | sed 's/^/  /'
fi
((${#missing_req[@]} == 0))
