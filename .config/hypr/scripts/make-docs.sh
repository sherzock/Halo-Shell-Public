#!/usr/bin/env bash
# make-docs.sh — docs/keys.md from the live keybinds (2026-11-15) and docs/settings.md from the settings
# schema (2026-11-16). `rice docs` runs it.
# Every hl.bind in hyprland.lua carries desc = "Category: what it does" (the same text the Super+H
# cheatsheet shows), so the table is never out of date with the config. Needs Hyprland running.
set -euo pipefail
OUT="$HOME/docs/keys.md"
mkdir -p "$(dirname "$OUT")"
binds=$(hyprctl binds -j) || { echo "make-docs: Hyprland is not answering" >&2; exit 1; }

{
  echo "# Keybindings"
  echo
  echo "Generated from the live config by \`rice docs\` ($(date +%F)); the same list as the **Super + H**"
  echo "cheatsheet. Edit the \`desc\` of the bind in \`.config/hypr/hyprland.lua\`, not this file."
  jq -r '
    def mods: [ (if . / 64 % 2 >= 1 then "Super" else empty end),
                (if . / 4 % 2 >= 1 then "Ctrl" else empty end),
                (if . / 8 % 2 >= 1 then "Alt" else empty end),
                (if . % 2 >= 1 then "Shift" else empty end) ];
    def keyname: {"return":"Enter","space":"Space","tab":"Tab","escape":"Esc","print":"Print","up":"↑","down":"↓","left":"←","right":"→","period":".",
                  "mouse:272":"Left click","mouse:273":"Right click","mouse_down":"Wheel down","mouse_up":"Wheel up",
                  "xf86audioraisevolume":"Volume up","xf86audiolowervolume":"Volume down","xf86audiomute":"Mute",
                  "xf86audiomicmute":"Mic mute","xf86monbrightnessup":"Brightness up","xf86monbrightnessdown":"Brightness down",
                  "xf86audioplay":"Play","xf86audionext":"Next","xf86audioprev":"Previous","xf86audiopause":"Pause"}[ascii_downcase] // .;
    [ .[] | select(.description != "" and .submap == "")
          | (.description | capture("^(?<cat>[^:]+):\\s*(?<what>.*)$") // {cat: "Other", what: .description}) as $d
          | { cat: $d.cat, what: $d.what,
              combo: ((.modmask | mods) + [ .key | keyname ] | map("`" + . + "`") | join(" + ")) } ]
    | unique_by([.cat, .what, .combo])
    | group_by(.cat)[]
    | "\n## \(.[0].cat)\n\n| Keys | Action |\n|---|---|\n" + (map("| \(.combo) | \(.what) |") | join("\n"))
  ' <<<"$binds"
} > "$OUT"
echo "$OUT ($(grep -c '^| `' "$OUT") binds)"
# docs/settings.md from settings.schema.json (2026-11-16)
python3 "$HOME/.config/hypr/scripts/settings-schema.py" docs > "$HOME/docs/settings.md" \
  && echo "$HOME/docs/settings.md ($(grep -c '^| `' "$HOME/docs/settings.md") settings)"
