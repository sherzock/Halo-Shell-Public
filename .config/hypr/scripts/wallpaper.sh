#!/usr/bin/env bash
# Wallpapers per theme (awww). Each mode (light/dark) remembers its own wallpaper; the predefined
# theme and the wallpaper one (wall-light / wall-dark) share their mode's. With a
# wall-* theme, changing the wallpaper rebuilds the colours (apply-theme.sh → make-wall-theme.py).
#   wallpaper.sh restore   → sets the saved wallpaper of the current theme (login / theme change)
#   wallpaper.sh set FILE  → sets FILE and saves it for the current theme
#   wallpaper.sh sddm      → copies the current wallpaper to the SDDM theme and installs it ("set" does it by itself)
#   wallpaper.sh sddm-copy → only the copy (apply-theme.sh installs the theme afterwards)
#   wallpaper.sh sync-boot → rebuilds GRUB and Plymouth with the current wallpaper ("set" does it by itself)
#   wallpaper.sh current [light|dark] → saved wallpaper of the current mode (or the given one)
#   wallpaper.sh list      → one JSON per line (path, thumbnail, palette, favourite, current) for the
#                            themes and wallpapers panel (quickshell theme-center, Super+Shift+T)
#   wallpaper.sh fav FILE  → marks/unmarks FILE as a favourite
#   wallpaper.sh random    → a random wallpaper (among favourites if there are any)
set -uo pipefail

WALL_DIR="$HOME/Backgrounds"
BASE="$HOME/.config/hypr"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/hypr-wallpaper"
THUMB_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/wallpaper-thumbs"
mkdir -p "$STATE_DIR" "$THUMB_DIR"

theme() { cat "$BASE/.current_theme" 2>/dev/null || echo dark; }
mode() { local t; t="$(theme)"; echo "${t#wall-}"; }

default_for() {   # a fresh install has no ~/Backgrounds: the plain ones are made once (2026-11-27)
  local f c
  case "$1" in
    light) f="$WALL_DIR/white.png"; c="#e9e9ee" ;;
    *)     f="$WALL_DIR/black.png"; c="#040406" ;;
  esac
  [[ -f "$f" ]] || { mkdir -p "$WALL_DIR" && magick -size 64x64 "xc:$c" "$f" 2>/dev/null; }
  echo "$f"
}

current() {
  local t f; t="${1:-$(mode)}"
  f="$(cat "$STATE_DIR/$t" 2>/dev/null)"
  [[ -f "$f" ]] || f="$(default_for "$t")"
  echo "$f"
}

# Waits for awww-daemon to be ready (they start at the same time at login)
wait_daemon() {
  local i
  for i in {1..50}; do awww query &>/dev/null && return 0; sleep 0.1; done
  return 1
}

apply() {  # file transition
  wait_daemon || return 1
  # The "grow" transition starts where the mouse is (awww: fractions, origin bottom-left)
  local pos
  pos="$(jq -rn --argjson c "$(hyprctl cursorpos -j 2>/dev/null || echo '{"x":0,"y":0}')" \
                --argjson m "$(hyprctl monitors -j 2>/dev/null | jq '.[] | select(.focused)')" \
          '"\(($c.x - $m.x) / ($m.width / $m.scale) * 100 | floor / 100),\(1 - ($c.y - $m.y) / ($m.height / $m.scale) | . * 100 | floor / 100)"' 2>/dev/null)"
  # The desktop shows the treated version (scripts/wall-treat.sh); what's saved is still the original
  local shown
  shown="$("$BASE/scripts/wall-treat.sh" "$1" 2>/dev/null)"
  [[ -f "$shown" ]] || shown="$1"
  awww img "$shown" --transition-type "${2:-grow}" --transition-duration 1 --transition-fps 120 \
    --transition-pos "${pos:-center}" &>/dev/null
  # the desktop widget re-reads the wallpaper luminance only when this file changes (no polling)
  printf '%s\n' "$shown" > "${XDG_RUNTIME_DIR:-/tmp}/wall-shown"
  # the browser's start page uses the same wallpaper (scripts/startpage.py)
  (setsid "$BASE/scripts/startpage.py" &>/dev/null &)
}

set_wall() {
  [[ -f "$1" ]] || { echo "No existe: $1" >&2; return 1; }
  apply "$1" grow && printf '%s\n' "$(readlink -f "$1")" > "$STATE_DIR/$(mode)" || return 1
  # HALO (2026-11-26): its boot chain (halo/boot/make-boot.py) is pure black and doesn't use the wallpaper, so
  # with it installed nothing here touches GRUB / Plymouth / SDDM — the old chain below (Tamzen, the old
  # themes) would even put the old GRUB theme back. It only runs where the HALO boot helper isn't installed.
  [[ -x /usr/local/bin/halo-boot-root.sh ]] && return 0
  if [[ "$(theme)" == wall-* ]]; then   # new colours (also copies the wallpaper to SDDM)
    (setsid "$BASE/scripts/apply-theme.sh" "$(theme)" --keep-wallpaper &>/dev/null &)
  else
    (sync_sddm "$1" &>/dev/null &)
    (setsid "$BASE/scripts/wallpaper.sh" sync-boot &>/dev/null &)   # GRUB + Plymouth (wall-* get it from apply-theme.sh)
  fi
}

# Reduced copy of the wallpaper into this theme's SDDM theme (source + installed), so
# the login uses the same wallpaper. The sddm user can't read ~/Backgrounds.
sddm_name() {
  case "$(theme)" in light) echo "silent light" ;; wall-*) echo "silent-wall wall" ;; *) echo "silent-dark dark" ;; esac
}
sddm_copy() {
  local name dir src tmp
  read -r name dir < <(sddm_name)
  src="$BASE/themes/$dir/sddm/$name/backgrounds"
  [[ -d "$src" ]] || return 1
  tmp="$(mktemp --suffix=.jpg)"
  magick "$1[0]" -auto-orient -resize '3840x3840>' -strip -quality 90 "$tmp" || { rm -f "$tmp"; return 1; }
  install -m 644 "$tmp" "$src/wallpaper.jpg"
  rm -f "$tmp"
}
sync_sddm() {
  local name dir src dst
  read -r name dir < <(sddm_name)
  sddm_copy "$1" || return 1
  src="$BASE/themes/$dir/sddm/$name/backgrounds"
  dst="/usr/share/sddm/themes/$name/backgrounds"
  # The installed theme belongs to root: it's reinstalled from the source with the helper (sudo NOPASSWD)
  if [[ -w "$dst" ]]; then
    install -m 644 "$src/wallpaper.jpg" "$dst/wallpaper.jpg"
  elif [[ -x /usr/local/bin/sddm-theme-root.sh ]]; then
    sudo -n /usr/local/bin/sddm-theme-root.sh "$name"
  fi
}

list_walls() {
  find "$WALL_DIR" -maxdepth 1 -type f \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.webp' \) \
    ! -iname 'pfp*' | sort -f
}

thumb() {  # creates the thumbnail if it doesn't exist or the image changed
  local src="$1" out="$THUMB_DIR/$(basename "$1").png"
  if [[ ! -f "$out" || "$src" -nt "$out" ]]; then
    magick "${src}[0]" -thumbnail 480x300^ -gravity center -extent 480x300 "$out" &>/dev/null
  fi
  echo "$out"
}

palette() {  # 4 dominant colours of the thumbnail, cached next to it
  local th="$1" out="${1%.png}.colors"
  if [[ ! -f "$out" || "$th" -nt "$out" ]]; then
    magick "$th" -resize 64x64 -colors 4 -unique-colors -depth 8 txt:- 2>/dev/null \
      | grep -o '#[0-9A-Fa-f]\{6\}' | head -4 | paste -sd, > "$out"
  fi
  cat "$out"
}

FAV_FILE="$STATE_DIR/favorites"
is_fav() { grep -qxF "$1" "$FAV_FILE" 2>/dev/null; }

list_json() {
  local cur f th
  cur="$(readlink -f "$(current)")"
  while IFS= read -r f; do
    f="$(readlink -f "$f")"; th="$(thumb "$f")"
    jq -cn --arg path "$f" --arg thumb "$th" --arg colors "$(palette "$th")" \
          --argjson fav "$(is_fav "$f" && echo true || echo false)" \
          --argjson cur "$([[ "$f" == "$cur" ]] && echo true || echo false)" \
      '{path:$path, name:($path|split("/")|last), thumb:$thumb,
        colors:($colors|split(",")|map(select(.!=""))), fav:$fav, current:$cur}'
  done < <(list_walls)
}

toggle_fav() {
  local f; f="$(readlink -f "$1")"
  if is_fav "$f"; then grep -vxF "$f" "$FAV_FILE" > "$FAV_FILE.tmp"; mv "$FAV_FILE.tmp" "$FAV_FILE"
  else printf '%s\n' "$f" >> "$FAV_FILE"; fi
}

random_wall() {
  local pool=()
  [[ -s "$FAV_FILE" ]] && mapfile -t pool < <(grep -v '^$' "$FAV_FILE" | while read -r f; do [[ -f "$f" ]] && echo "$f"; done)
  (( ${#pool[@]} )) || mapfile -t pool < <(list_walls)
  local cur; cur="$(readlink -f "$(current)")"
  (( ${#pool[@]} > 1 )) && mapfile -t pool < <(printf '%s\n' "${pool[@]}" | grep -vxF "$cur")
  set_wall "${pool[RANDOM % ${#pool[@]}]}"
}

case "${1:-}" in
  restore) apply "$(current)" "${2:-fade}" ;;
  set)     set_wall "${2:?falta el archivo}" ;;
  sddm)    sync_sddm "$(current)" ;;
  sddm-copy) sddm_copy "$(current)" ;;
  # boot screens with the current wallpaper (GRUB + Plymouth; Plymouth rebuilds the initramfs, ~20 s, low priority)
  sync-boot)
    [[ -x /usr/local/bin/halo-boot-root.sh ]] && exit 0   # HALO's boot doesn't use the wallpaper (see set_wall)
    t="$(theme)"; d="${t#wall-}"; [[ $t == wall-* ]] && d=wall
    [[ -x /usr/local/bin/grub-theme-root.sh ]] && "$BASE/scripts/make-grub-theme.sh" "$d" "$(current)" >/dev/null 2>&1 \
      && sudo -n /usr/local/bin/grub-theme-root.sh "$d" >/dev/null 2>&1
    [[ -x /usr/local/bin/plymouth-theme-root.sh ]] && "$BASE/scripts/make-plymouth-theme.sh" >/dev/null 2>&1 \
      && sudo -n /usr/local/bin/plymouth-theme-root.sh >/dev/null 2>&1
    true ;;
  list)    list_json ;;
  current) current "${2:-}" ;;
  fav)     toggle_fav "${2:?falta el archivo}" ;;
  random)  random_wall ;;
  *)       echo "uso: $0 restore|set FILE|sddm|sddm-copy|list|current [MODO]|fav FILE|random" >&2; exit 1 ;;
esac
