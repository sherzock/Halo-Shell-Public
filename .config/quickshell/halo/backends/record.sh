#!/usr/bin/env bash
# Screen recording with gpu-screen-recorder (system audio included).
# Encodes on the GPU with VAAPI (intel-media-driver); without it, falls back to the CPU.
#   record.sh            → starts recording the active monitor, or stops if already recording
#   record.sh region     → the same, but choosing an area with slurp
#   record.sh stop       → only stops the recording
set -uo pipefail
source "$(dirname "$(readlink -f "$0")")/menu-lib.sh"

APP="Recorder"
SIGNAL=10
DIR="$(xdg-user-dir VIDEOS 2>/dev/null || echo "$HOME/Videos")/Grabaciones"
# Settings → Apps → Recording (2026-11-14): capture.rec_dir, rec_fps (30 | 60), rec_audio (none | system | both)
S="$HOME/.config/hypr/settings.json"
d="$(jq -r '.capture.rec_dir // empty' "$S" 2>/dev/null)"; [[ -n "$d" ]] && DIR="${d/#\~/$HOME}"
FPS="$(jq -r '.capture.rec_fps // 60' "$S" 2>/dev/null)"
case "$(jq -r '.capture.rec_audio // "system"' "$S" 2>/dev/null)" in
  none) AUDIO=() ;;
  both) AUDIO=(-a "default_output|default_input") ;;
  *)    AUDIO=(-a default_output) ;;
esac
STATE="${XDG_RUNTIME_DIR:-/tmp}/waybar-recording"   # "start<TAB>file" while recording

stop() {
  pkill -INT -f "^gpu-screen-recorder" || return 1
  local file=""; [[ -f "$STATE" ]] && file="$(cut -f2 "$STATE")"
  # Waits for it to finish writing the file
  while pgrep -f "^gpu-screen-recorder" >/dev/null; do sleep 0.2; done
  rm -f "$STATE"; refresh_waybar "$SIGNAL"
  "$HOME/.config/hypr/scripts/sound.sh" record-stop
  notify "$APP" "Recording saved" "${file/#$HOME/\~}"
}

if [[ "${1:-}" == stop ]] || pgrep -f "^gpu-screen-recorder" >/dev/null; then
  stop; exit 0
fi

mkdir -p "$DIR"
file="$DIR/$(date +%Y-%m-%d_%H-%M-%S).mp4"
if [[ "${1:-}" == region ]]; then
  geom="$(slurp -f '%wx%h+%x+%y')" || exit 0
  target=(-w region -region "$geom")
else
  target=(-w "$(hyprctl monitors -j | jq -r '.[] | select(.focused) | .name')")
fi

gpu-screen-recorder "${target[@]}" -f "$FPS" "${AUDIO[@]}" -fallback-cpu-encoding yes -o "$file" >/dev/null 2>&1 &
pid=$!
sleep 0.5
if ! kill -0 "$pid" 2>/dev/null; then
  notify "$APP" "Couldn't start recording"; exit 1
fi
printf '%s\t%s\n' "$(date +%s)" "$file" > "$STATE"
"$HOME/.config/hypr/scripts/sound.sh" record-start   # system audio is recorded too: it plays right at the start
refresh_waybar "$SIGNAL"
