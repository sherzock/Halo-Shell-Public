#!/usr/bin/env bash
# apply-theme.sh (2026-11-24, phase 8): HALO's palettes into every app. The old rice's apply-theme.sh, step for
# step, with HALO's colours and type:
#   apply-theme.sh MODE [SRC [PALETTE_JSON]]     MODE dark|light · SRC halo|wall (default: ~/.local/state/halo)
# 1. tools/make-halo-theme.py builds ~/.config/hypr/themes/halo (palette files, Zen, Code) + ~/.themes/halo-MODE
# 2. ~/.config/hypr/theme → themes/halo/palette: every app config reads its colours from there (kitty, btop,
#    mpv, Qt, hyprlock, hyprland, spicetify, vesktop …) — the same link the old themes use
# 3. live apps: kitty (set-colors), GTK 3/4 + folder icons in the accent + HALO fonts, Qt icons, Spotify,
#    Vesktop, ncspot/Telegram, Zen, Code; Hyprland reload
# 4. the boot chain (GRUB, Plymouth, SDDM): only when HALO's root helper is installed (boot/, see
#    install-root.sh) — until then the old one stays as it is.
# ~/.config/hypr/.current_theme gets the plain MODE: the old scripts (wallpaper.sh, lock.sh …) read only the
# mode from it, and "wall-*" there would make wallpaper.sh run the OLD wall theme on every wallpaper change.
# The theme centre (tools/theme-apply.sh) calls this; HALO's own parts follow ~/.local/state/halo live.
set -uo pipefail
MODE="${1:-}"; [[ $MODE == dark || $MODE == light ]] || { sed -n '2,4p' "$0"; exit 1; }
HERE="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
BASE="$HOME/.config/hypr"; OLD="$BASE/scripts"; T="$BASE/themes/halo"
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/halo-apply-theme.lock"; flock 9

python3 "$HERE/make-halo-theme.py" "$MODE" "${@:2}" >/dev/null || { echo "make-halo-theme.py failed" >&2; exit 1; }
[[ -d $T/palette ]] || exit 1
ln -sfn themes/halo/palette "$BASE/theme"
echo "$MODE" > "$BASE/.current_theme"

# fastfetch's logo (the eclipse) for this mode and accent — ~/.zshrc shows it in new terminals
python3 "$HERE/make-fastfetch-logo.py" all >/dev/null 2>&1
# kitty: the open windows too
if command -v kitty >/dev/null; then
    for sock in /tmp/kitty-*.sock; do
        [[ -S $sock ]] && kitty @ --to "unix:$sock" set-colors -a -c "$BASE/theme/kitty.conf" 2>/dev/null
    done
fi

# GTK 3 / 4: halo-MODE (sea-dark or adw-gtk3 in HALO colours). Same name as before → GTK doesn't reread it,
# so pass through Adwaita first (as the old script does)
GTK="halo-$MODE"
[[ "$(gsettings get org.gnome.desktop.interface gtk-theme)" == "'$GTK'" ]] && gsettings set org.gnome.desktop.interface gtk-theme Adwaita
gsettings set org.gnome.desktop.interface gtk-theme "$GTK"
if [[ -d $HOME/.themes/$GTK/gtk-4.0 ]]; then
    mkdir -p "$HOME/.config/gtk-4.0"
    find "$HOME/.config/gtk-4.0" -maxdepth 1 -type l -lname "$HOME/.themes/*" -delete
    for f in "$HOME/.themes/$GTK/gtk-4.0"/*; do ln -sfn "$f" "$HOME/.config/gtk-4.0/"; done
    for f in gtk.css gtk-dark.css; do
        [[ -f $HOME/.themes/$GTK/gtk-4.0/$f ]] || continue
        rm -f "$HOME/.config/gtk-4.0/$f"
        cat "$HOME/.themes/$GTK/gtk-4.0/$f" "$BASE/themes/gtk-shape.css" > "$HOME/.config/gtk-4.0/$f"
    done
fi
# folders in the accent's hue (make-folder-icons.py: Adwaita-tinted)
read -r HUE < <(python3 -c 'import json,sys,colorsys; a=json.load(open(sys.argv[1]))["accent"]["peri"].lstrip("#"); r,g,b=(int(a[i:i+2],16)/255 for i in (0,2,4)); print(round(colorsys.rgb_to_hls(r,g,b)[0]*360))' "$T/info.json" 2>/dev/null) || HUE=239
ICONS=Adwaita
python3 "$OLD/make-folder-icons.py" "$HUE" "$([[ $MODE == light ]] && echo 0.5 || echo 0.55)" >/dev/null 2>&1 && ICONS=Adwaita-tinted
[[ "$(gsettings get org.gnome.desktop.interface icon-theme)" == "'$ICONS'" && $ICONS != Adwaita ]] && gsettings set org.gnome.desktop.interface icon-theme Adwaita
gsettings set org.gnome.desktop.interface icon-theme "$ICONS"
# prefer-light, not default (2026-11-27): "default" reaches apps through the portal as "no preference" (0), and
# browsers / Electron then guess; prefer-light is a clear "light" (2) for prefers-color-scheme on websites.
gsettings set org.gnome.desktop.interface color-scheme "$([[ $MODE == light ]] && echo prefer-light || echo prefer-dark)" 2>/dev/null \
  || gsettings set org.gnome.desktop.interface color-scheme "$([[ $MODE == light ]] && echo default || echo prefer-dark)"
gsettings set org.gnome.desktop.interface gtk-application-prefer-dark-theme "$([[ $MODE == light ]] && echo false || echo true)" 2>/dev/null
# HALO type (the old rice used Tamzen everywhere)
gsettings set org.gnome.desktop.interface font-name 'Inter Tight 11'
gsettings set org.gnome.desktop.interface monospace-font-name 'JetBrains Mono 11'

# Qt (qt5ct / qt6ct, Fusion): colours from theme/qt.conf; icons by mode
QT_ICONS=breeze-dark; [[ $MODE == light ]] && QT_ICONS=breeze
for f in "$HOME/.config/qt5ct/qt5ct.conf" "$HOME/.config/qt6ct/qt6ct.conf"; do
    [[ -f $f ]] && sed -i "s|^icon_theme=.*|icon_theme=$QT_ICONS|" "$f"
done

# Spotify, Vesktop, Code - OSS: HALO's tokens and type (make-halo-apps.py writes theme/spicetify.ini, Vesktop's
# hypr.theme.css and merges Code's settings)
python3 "$HERE/make-halo-apps.py" "$MODE" >/dev/null 2>&1
# Spotify (spicetify "hypr"): color.ini without '#'; -n = don't restart it while it plays
SPICE="$HOME/.config/spicetify/Themes/hypr"
if [[ -x $HOME/.spicetify/spicetify && -d $SPICE && -f $BASE/theme/spicetify.ini ]]; then
    sed 's/=\( *\)#/=\1/' "$BASE/theme/spicetify.ini" > "$SPICE/color.ini"
    CMD=refresh; [[ -f /opt/spotify/Apps/xpui.spa ]] && CMD="backup apply"
    # select the theme on a fresh install (2026-11-28: user.css now ships with HALO); a theme you picked yourself
    # (anything but empty / spicetify's defaults) is left alone
    cur="$("$HOME/.spicetify/spicetify" config current_theme 2>/dev/null | tail -n1)"
    if [[ $cur != hypr && ( -z $cur || $cur == SpicetifyDefault || $cur == Default || $cur == marketplace ) ]]; then
        "$HOME/.spicetify/spicetify" config current_theme hypr color_scheme base inject_css 1 replace_colors 1 >/dev/null 2>&1
        CMD="backup apply"
    fi
    ( "$HOME/.spicetify/spicetify" $CMD -n >/dev/null 2>&1 & ) 9>&-
fi
# ncspot + Telegram (read theme/kitty.conf)
python3 "$OLD/make-app-themes.py" >/dev/null 2>&1

# Zen's start page (new tab + home): HALO's, in this mode (hypr/scripts/startpage.py)
( HALO_MODE="$MODE" setsid "$BASE/scripts/startpage.py" >/dev/null 2>&1 & ) 9>&-   # the mode given: the state file isn't written yet
# Zen: userChrome (HALO colours + square corners), userContent (about: pages), user.js (dark / light UI)
ZEN="$HOME/.zen"
if [[ -f $ZEN/profiles.ini && -f $T/zen/userChrome.css ]]; then
    P="$(awk -F= '/^\[Install/{i=1;next} /^\[/{i=0} i && $1=="Default"{print $2; exit}' "$ZEN/profiles.ini")"
    if [[ -n $P && -d $ZEN/$P ]]; then
        mkdir -p "$ZEN/$P/chrome"
        cat "$T/zen/userChrome.css" "$T/zen-shape.css" > "$ZEN/$P/chrome/userChrome.css"
        if [[ -f $T/zen-content.css ]]; then
            zc() { awk -v k="$1" '$1==k{sub(/^#/,"",$2); print toupper($2); exit}' "$BASE/theme/kitty.conf"; }
            sed -e "s/@BG@/$(zc background)/g" -e "s/@FG@/$(zc foreground)/g" -e "s/@URL@/$(zc url_color)/g" -e "s/@DIM@/$(zc color8)/g" \
                "$T/zen-content.css" > "$ZEN/$P/chrome/userContent.css"
        fi
        JS="$ZEN/$P/user.js"; touch "$JS"
        sed -i '/legacyUserProfileCustomizations.stylesheets/d; /browser.theme.toolbar-theme/d; /browser.theme.content-theme/d; /prefers-color-scheme.content-override/d' "$JS"
        Z=0; [[ $MODE == light ]] && Z=1
        { echo 'user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);'
          echo "user_pref(\"browser.theme.toolbar-theme\", $Z);"
          echo "user_pref(\"browser.theme.content-theme\", $Z);"
          # websites follow the theme (2026-11-27): Settings → Website appearance "Dark" (0) forced every site dark
          # in the light theme; 2 = automatic, i.e. the browser theme set just above
          echo 'user_pref("layout.css.prefers-color-scheme.content-override", 2);'; } >> "$JS"
    fi
fi
# the boot chain, only through HALO's own root helper (boot/install-root.sh installs it)
if [[ -x /usr/local/bin/halo-boot-root.sh ]]; then
    ( python3 "$HERE/../boot/make-boot.py" all >/dev/null 2>&1 && sudo -n /usr/local/bin/halo-boot-root.sh all ) >/dev/null 2>&1 9>&- &
fi

hyprctl reload >/dev/null 2>&1
# HALO's parts follow ~/.local/state/halo live; its notifications reread the palette (old rice dropped 2026-11-25)
quickshell ipc -c halo call notif reloadTheme >/dev/null 2>&1 9>&-
exit 0
