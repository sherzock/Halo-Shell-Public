#!/usr/bin/env bash
set -euo pipefail

# Themes: light / dark (predefined) and wall-light / wall-dark: the same ones re-tinted with the
# current wallpaper's hue (scripts/make-wall-theme.py builds them in themes/wall). With
# --keep-wallpaper the wallpaper isn't set again (wallpaper.sh uses it when changing it).
THEME="${1:-}"
KEEP_WALL=false; [[ "${2:-}" == --keep-wallpaper ]] && KEEP_WALL=true
BASE="$HOME/.config/hypr"

case "$THEME" in
  light|dark)           MODE="$THEME"; DIR_NAME="$THEME" ;;
  wall-light|wall-dark) MODE="${THEME#wall-}"; DIR_NAME=wall ;;
  *) echo "Uso: apply-theme.sh <light|dark|wall-light|wall-dark> [--keep-wallpaper]"; exit 1 ;;
esac
THEME_DIR="$BASE/themes/$DIR_NAME"

# One at a time (changing wallpapers quickly in a wall-* theme starts several)
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/apply-theme.lock"
flock 9


# The wallpaper is saved per mode (light/dark), shared between the predefined theme and the wallpaper one
echo "$THEME" > "$BASE/.current_theme.new"
if [[ "$DIR_NAME" == wall ]]; then
    WALL="$("$BASE/scripts/wallpaper.sh" current "$MODE")"
    python3 "$BASE/scripts/make-wall-theme.py" "$MODE" "$WALL" || { rm -f "$BASE/.current_theme.new"; exit 1; }
fi

if [[ ! -d "$THEME_DIR" ]]; then
  echo "No existe el tema: $THEME_DIR"
  exit 1
fi

# Each config (hyprland.lua, hyprlock, rofi, kitty, quickshell...) exists only
# once and reads its colours from ~/.config/hypr/theme/: a link to the theme's palette
# (themes/<theme>/palette). Changing theme = moving the link and reloading the programs.
[[ -d "$THEME_DIR/palette" ]] || { echo "Missing palette: $THEME_DIR/palette"; exit 1; }
ln -sfn "themes/$DIR_NAME/palette" "$BASE/theme"


mv -f "$BASE/.current_theme.new" "$BASE/.current_theme"

# Wallpaper saved for this theme (changed from the Super+Shift+T panel)
$KEEP_WALL || "$BASE/scripts/wallpaper.sh" restore fade >/dev/null 2>&1 || true

# Kitty: kitty.conf includes the palette; open windows get the new colours
if command -v kitty >/dev/null 2>&1; then
    kitty @ set-colors -a -c "$BASE/theme/kitty.conf" 2>/dev/null || true
    for sock in /tmp/kitty-*.sock; do
        [ -S "$sock" ] || continue
        kitty @ --to "unix:$sock" set-colors -a -c "$BASE/theme/kitty.conf" 2>/dev/null || true
    done
fi

# === GTK / ICON THEMES ===
case "$THEME" in
  wall-*)
    GTK_THEME="wall-$MODE"  # sea-dark / adw-gtk3 re-tinted with the wallpaper (make-wall-theme.py)
    # Adwaita folders in the wallpaper's hue (~/.local/share/icons/Adwaita-tinted)
    # Saturation follows the strength of the theme's tint (k: 0 = grey wallpaper → grey folders;
    # 1 = like sea2.jpg). It used to be fixed, and almost-grey wallpapers gave blue folders in a grey theme
    read -r FOLDER_HUE FOLDER_SAT < <(python3 -c '
import json, sys
i = json.load(open(sys.argv[1]))
base = 0.6 if sys.argv[2] == "light" else 0.75
print(i["hue"], round(base * min(1.0, i.get("k", 1.0)), 3))' "$THEME_DIR/info.json" "$MODE" 2>/dev/null) || true
    ICON_THEME="Adwaita"
    [[ -n "$FOLDER_HUE" ]] && python3 "$BASE/scripts/make-folder-icons.py" "$FOLDER_HUE" "$FOLDER_SAT" && ICON_THEME="Adwaita-tinted"
    COLOR_SCHEME="prefer-dark"; GTK_DARK="true"
    [[ "$MODE" == light ]] && { COLOR_SCHEME="default"; GTK_DARK="false"; }
    ;;
  dark)
    GTK_THEME="sea-dark"   # Catppuccin recoloured with the sea palette (scripts/make-sea-gtk-theme.py)
    # Folders in the palette's blue (hue 213) but muted: Adwaita's is too bright
    ICON_THEME="Adwaita"
    python3 "$BASE/scripts/make-folder-icons.py" 213 0.45 && ICON_THEME="Adwaita-tinted"
    COLOR_SCHEME="prefer-dark"
    GTK_DARK="true"
    ;;
  light)
    GTK_THEME="Raleigh"
    # Almost grey palette (#DADFE1): almost grey folders instead of Adwaita's blue
    ICON_THEME="Adwaita"
    python3 "$BASE/scripts/make-folder-icons.py" 198 0.12 && ICON_THEME="Adwaita-tinted"
    COLOR_SCHEME="default"
    GTK_DARK="false"
    ;;
esac

# Same name as before (wall-* rebuilt with another wallpaper): GTK doesn't re-read the theme if the
# name doesn't change, so it goes through Adwaita for a moment
[[ "$(gsettings get org.gnome.desktop.interface gtk-theme)" == "'$GTK_THEME'" ]] \
    && gsettings set org.gnome.desktop.interface gtk-theme Adwaita
gsettings set org.gnome.desktop.interface gtk-theme "$GTK_THEME"
# GTK4 / libadwaita don't use gtk-theme: they read ~/.config/gtk-4.0/gtk.css, linked to the theme
# (sea-dark for the predefined ones, as always; wall-<mode> for the wallpaper ones)
GTK4_THEME="$HOME/.themes/sea-dark"; [[ "$DIR_NAME" == wall ]] && GTK4_THEME="$HOME/.themes/$GTK_THEME"
if [[ -d "$GTK4_THEME/gtk-4.0" ]]; then
    find "$HOME/.config/gtk-4.0" -maxdepth 1 -type l -lname "$HOME/.themes/*" -delete
    for f in "$GTK4_THEME/gtk-4.0"/*; do ln -sfn "$f" "$HOME/.config/gtk-4.0/"; done
    # gtk.css and gtk-dark.css: a copy of the theme + square corners (themes/gtk-shape.css)
    for f in gtk.css gtk-dark.css; do
        [[ -f "$GTK4_THEME/gtk-4.0/$f" ]] || continue
        rm -f "$HOME/.config/gtk-4.0/$f"
        cat "$GTK4_THEME/gtk-4.0/$f" "$BASE/themes/gtk-shape.css" > "$HOME/.config/gtk-4.0/$f"
    done
fi
# Same with the icons: Adwaita-tinted rebuilt with another hue keeps its name
[[ "$(gsettings get org.gnome.desktop.interface icon-theme)" == "'$ICON_THEME'" && "$ICON_THEME" != Adwaita ]] \
    && gsettings set org.gnome.desktop.interface icon-theme Adwaita
gsettings set org.gnome.desktop.interface icon-theme "$ICON_THEME"
gsettings set org.gnome.desktop.interface color-scheme "$COLOR_SCHEME"
gsettings set org.gnome.desktop.interface gtk-application-prefer-dark-theme "$GTK_DARK" >/dev/null 2>&1 || true
# Qt (qt5ct/qt6ct, Fusion): the colours come from theme/qt.conf; breeze icons by mode.
# Open apps re-read the config when the file changes.
QT_ICONS=breeze-dark; [[ "$MODE" == light ]] && QT_ICONS=breeze
for f in "$HOME/.config/qt5ct/qt5ct.conf" "$HOME/.config/qt6ct/qt6ct.conf"; do
    [[ -f "$f" ]] && sed -i "s|^icon_theme=.*|icon_theme=$QT_ICONS|" "$f"
done
# Spotify (spicetify, "hypr" theme): color.ini comes from the palette without "#" (spicetify doesn't take it;
# the palette has it so make-wall-theme.py can re-tint it). -n: without restarting Spotify if it's playing
# (the new colours show when it's opened again).
SPICE_THEME="$HOME/.config/spicetify/Themes/hypr"
if [[ -x "$HOME/.spicetify/spicetify" && -d "$SPICE_THEME" && -f "$BASE/theme/spicetify.ini" ]]; then
    sed 's/=\( *\)#/=\1/' "$BASE/theme/spicetify.ini" > "$SPICE_THEME/color.ini"
    # Freshly updated Spotify (xpui.spa unpatched again): refresh refuses because of the
    # previous version's backup, so the backup is redone and applied again
    SPICE_CMD=refresh; [[ -f /opt/spotify/Apps/xpui.spa ]] && SPICE_CMD="backup apply"
    ( "$HOME/.spicetify/spicetify" $SPICE_CMD -n >/dev/null 2>&1 & ) 9>&-
fi
# Vesktop: "hypr" theme rebuilt from the palette (reloads by itself if it's open)
"$BASE/scripts/make-vesktop-theme.sh" || true
# ncspot and Telegram (scripts/make-app-themes.py; Telegram needs the file opened once to apply it)
python3 "$BASE/scripts/make-app-themes.py" || true
# Zen Browser: interface colours (userChrome.css) by theme
ZEN_DIR="$HOME/.zen"
if [ -f "$ZEN_DIR/profiles.ini" ] && [ -f "$THEME_DIR/zen/userChrome.css" ]; then
    # Profile in use = the "Default" of the [Install...] section
    ZEN_PROFILE="$(awk -F= '/^\[Install/{i=1;next} /^\[/{i=0} i && $1=="Default"{print $2; exit}' "$ZEN_DIR/profiles.ini")"
    if [ -n "$ZEN_PROFILE" ] && [ -d "$ZEN_DIR/$ZEN_PROFILE" ]; then
        mkdir -p "$ZEN_DIR/$ZEN_PROFILE/chrome"
        cat "$THEME_DIR/zen/userChrome.css" "$BASE/themes/zen-shape.css" > "$ZEN_DIR/$ZEN_PROFILE/chrome/userChrome.css"
        # internal pages (settings, downloads, about:…): palette colours and square corners
        if [ -f "$BASE/themes/zen-content.css" ] && [ -f "$BASE/theme/kitty.conf" ]; then
            zc() { awk -v k="$1" '$1==k{sub(/^#/,"",$2); print toupper($2); exit}' "$BASE/theme/kitty.conf"; }
            sed -e "s/@BG@/$(zc background)/g" -e "s/@FG@/$(zc foreground)/g" \
                -e "s/@URL@/$(zc url_color)/g" -e "s/@DIM@/$(zc color8)/g" \
                "$BASE/themes/zen-content.css" > "$ZEN_DIR/$ZEN_PROFILE/chrome/userContent.css"
        fi
        # user.js (applied when Zen starts): allow userChrome.css and set the interface
        # to dark or light by theme (it used to be forced to dark)
        ZEN_USERJS="$ZEN_DIR/$ZEN_PROFILE/user.js"
        touch "$ZEN_USERJS"
        sed -i '/legacyUserProfileCustomizations.stylesheets/d; /browser.theme.toolbar-theme/d; /browser.theme.content-theme/d; /browser.startup.homepage"/d; /zen.urlbar.replace-newtab/d' "$ZEN_USERJS"
        ZEN_MODE=0; [ "$MODE" = "light" ] && ZEN_MODE=1     # 0 = oscuro, 1 = claro
        {
            echo 'user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);'
            echo "user_pref(\"browser.theme.toolbar-theme\", $ZEN_MODE);"
            echo "user_pref(\"browser.theme.content-theme\", $ZEN_MODE);"
            # the rice's start page (scripts/startpage.py); zen/zen.cfg sets the new-tab one
            # (autoconfig, in /opt/zen-browser-bin). Ctrl+T opens a real tab, not the floating bar.
            echo "user_pref(\"browser.startup.homepage\", \"file://$HOME/.cache/startpage/index.html\");"
            echo 'user_pref("zen.urlbar.replace-newtab", false);'
        } >> "$ZEN_USERJS"
        "$BASE/scripts/startpage.py" &>/dev/null &
    fi
fi

# Code - OSS / VS Code
if [ -f "$THEME_DIR/code/settings.json" ]; then
    mkdir -p "$HOME/.config/Code - OSS/User"
    cp -f "$THEME_DIR/code/settings.json" "$HOME/.config/Code - OSS/User/settings.json"
fi

# === SDDM Theme ===
case "$THEME" in
    wall-*) SDDM_THEME="silent-wall" ;;
    dark)   SDDM_THEME="silent-dark" ;;
    *)      SDDM_THEME="silent" ;;
esac
# The SDDM theme uses the current wallpaper (a reduced copy; wallpaper.sh sddm makes it)
[[ "$DIR_NAME" == wall ]] && "$BASE/scripts/wallpaper.sh" sddm-copy >/dev/null 2>&1 || true

# Root-owned helper in /usr/local/bin (installed by scripts/install-sddm-helper.sh)
sudo -n /usr/local/bin/sddm-theme-root.sh "$SDDM_THEME" || true

# === GRUB Theme === (helper installed by scripts/install-grub-theme.sh)
# The "wall" one is rebuilt with the wallpaper (a few seconds: in the background)
if [[ -x /usr/local/bin/grub-theme-root.sh ]]; then
    if [[ "$DIR_NAME" == wall ]]; then
        ( "$BASE/scripts/make-grub-theme.sh" wall "$WALL" >/dev/null 2>&1 \
            && sudo -n /usr/local/bin/grub-theme-root.sh wall ) >/dev/null 2>&1 9>&- &
    else
        sudo -n /usr/local/bin/grub-theme-root.sh "$THEME" || true
    fi
fi

# === Plymouth === (helper installed by scripts/setup-root-extras.sh). If the colours change
# it rebuilds the initramfs (~20 s, low priority): in the background
if [[ -x /usr/local/bin/plymouth-theme-root.sh ]]; then
    ( "$BASE/scripts/make-plymouth-theme.sh" >/dev/null 2>&1 \
        && sudo -n /usr/local/bin/plymouth-theme-root.sh ) >/dev/null 2>&1 9>&- &
fi

hyprctl reload >/dev/null 2>&1 || true
# The bar (Quickshell) re-reads the palette when created: only that part of the rice is re-created (not the whole process)
quickshell ipc -c halo call halo restart bar >/dev/null 2>&1 9>&- || true
# Notifications (Quickshell): not restarted (it would lose the history); re-reads the palette through IPC
quickshell ipc -c halo call notif reloadTheme >/dev/null 2>&1 9>&- || true

# No notice when rebuilding because of a wallpaper change (wallpaper.sh)
$KEEP_WALL || { "$BASE/scripts/sound.sh" theme; command -v notify-send >/dev/null 2>&1 && notify-send -h boolean:suppress-sound:true "Tema aplicado" "$THEME"; } || true
