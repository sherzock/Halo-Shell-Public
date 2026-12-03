#!/usr/bin/env bash
# check-deps.sh — what HALO needs, before it starts (2026-11-26, for people installing it).
#   check-deps.sh            list what is missing; exit 1 if something required is missing
#   check-deps.sh --pacman   also print one `sudo pacman -S` line with the missing repo packages
# Required = without it a part of the shell doesn't start or a core feature breaks (the lock, the bar, sound,
# the wallpaper). Optional = one feature goes quiet (OCR, recording, the VPN of ghost mode…). Nothing is
# installed from here: it only says what to install.
set -uo pipefail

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

missing_req=() missing_opt=() pkgs=()
check() {   # check KIND "cmd pkg what…"
  local cmd pkg what
  read -r cmd pkg what <<<"$2"
  if [[ $cmd == /* ]]; then [[ -e $cmd ]] && return 0   # a file (a service with no command in PATH)
  else command -v "$cmd" >/dev/null 2>&1 && return 0; fi
  if [[ $1 == req ]]; then missing_req+=("$cmd ($pkg) — $what"); else missing_opt+=("$cmd ($pkg) — $what"); fi
  pkgs+=("$pkg")
}
for l in "${REQUIRED[@]}"; do check req "$l"; done
for l in "${OPTIONAL[@]}"; do check opt "$l"; done

# Python's GObject bindings (the screensaver's idle filter)
if ! python3 -c 'import gi' 2>/dev/null; then missing_req+=("python gi (python-gobject) — the screensaver's idle filter"); pkgs+=(python-gobject); fi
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
((${#missing_req[@]} + ${#missing_opt[@]})) || echo "Everything HALO uses is installed."
if [[ "${1:-}" == --pacman ]] && ((${#pkgs[@]})); then
  echo; echo "sudo pacman -S --needed $(printf '%s\n' "${pkgs[@]}" | sort -u | tr '\n' ' ')"
fi
((${#missing_req[@]} == 0))
