#!/usr/bin/env bash
set -euo pipefail

# Temas: light / dark (predefinidos) y wall-light / wall-dark: los mismos retenidos con el
# tono del fondo actual (scripts/make-wall-theme.py los genera en themes/wall). Con
# --keep-wallpaper no se vuelve a poner el fondo (lo usa wallpaper.sh al cambiarlo).
THEME="${1:-}"
KEEP_WALL=false; [[ "${2:-}" == --keep-wallpaper ]] && KEEP_WALL=true
BASE="$HOME/.config/hypr"

case "$THEME" in
  light|dark)           MODE="$THEME"; DIR_NAME="$THEME" ;;
  wall-light|wall-dark) MODE="${THEME#wall-}"; DIR_NAME=wall ;;
  *) echo "Uso: apply-theme.sh <light|dark|wall-light|wall-dark> [--keep-wallpaper]"; exit 1 ;;
esac
THEME_DIR="$BASE/themes/$DIR_NAME"

# Uno a la vez (cambiar de fondo rápido en un tema wall-* lanza varios)
exec 9>"${XDG_RUNTIME_DIR:-/tmp}/apply-theme.lock"
flock 9


# El fondo se guarda por modo (claro/oscuro), compartido entre el tema predefinido y el del fondo
echo "$THEME" > "$BASE/.current_theme.new"
if [[ "$DIR_NAME" == wall ]]; then
    WALL="$("$BASE/scripts/wallpaper.sh" current "$MODE")"
    python3 "$BASE/scripts/make-wall-theme.py" "$MODE" "$WALL" || { rm -f "$BASE/.current_theme.new"; exit 1; }
fi

if [[ ! -d "$THEME_DIR" ]]; then
  echo "No existe el tema: $THEME_DIR"
  exit 1
fi

# Cada configuración (hyprland.lua, hyprlock, rofi, kitty, quickshell...) existe una
# sola vez y lee sus colores de ~/.config/hypr/theme/: un enlace a la paleta del tema
# (themes/<tema>/palette). Cambiar de tema = mover el enlace y recargar los programas.
[[ -d "$THEME_DIR/palette" ]] || { echo "Falta la paleta: $THEME_DIR/palette"; exit 1; }
ln -sfn "themes/$DIR_NAME/palette" "$BASE/theme"


mv -f "$BASE/.current_theme.new" "$BASE/.current_theme"

# Fondo guardado para este tema (se cambia desde el panel de Super+Shift+T)
$KEEP_WALL || "$BASE/scripts/wallpaper.sh" restore fade >/dev/null 2>&1 || true

# Kitty: kitty.conf incluye la paleta; a las ventanas abiertas se les aplican los colores nuevos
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
    GTK_THEME="wall-$MODE"  # sea-dark / adw-gtk3 retenidos con el fondo (make-wall-theme.py)
    # Carpetas de Adwaita con el tono del fondo (~/.local/share/icons/Adwaita-tinted)
    # La saturación sigue a la intensidad del tinte del tema (k: 0 = fondo gris → carpetas grises;
    # 1 = como sea2.jpg). Antes era fija y con fondos casi grises salían carpetas azules en un tema gris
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
    GTK_THEME="sea-dark"   # Catppuccin recoloreado con la paleta del mar (scripts/make-sea-gtk-theme.py)
    # Carpetas en el azul de la paleta (tono 213) pero apagadas: el de Adwaita es demasiado vivo
    ICON_THEME="Adwaita"
    python3 "$BASE/scripts/make-folder-icons.py" 213 0.45 && ICON_THEME="Adwaita-tinted"
    COLOR_SCHEME="prefer-dark"
    GTK_DARK="true"
    ;;
  light)
    GTK_THEME="Raleigh"
    # Paleta casi gris (#DADFE1): carpetas casi grises en vez del azul de Adwaita
    ICON_THEME="Adwaita"
    python3 "$BASE/scripts/make-folder-icons.py" 198 0.12 && ICON_THEME="Adwaita-tinted"
    COLOR_SCHEME="default"
    GTK_DARK="false"
    ;;
esac

# Mismo nombre que antes (wall-* regenerado con otro fondo): GTK no relee el tema si el
# nombre no cambia, así que se pasa un momento por Adwaita
[[ "$(gsettings get org.gnome.desktop.interface gtk-theme)" == "'$GTK_THEME'" ]] \
    && gsettings set org.gnome.desktop.interface gtk-theme Adwaita
gsettings set org.gnome.desktop.interface gtk-theme "$GTK_THEME"
# GTK4 / libadwaita no usan gtk-theme: leen ~/.config/gtk-4.0/gtk.css, enlazado al tema
# (sea-dark en los predefinidos, como siempre; wall-<modo> en los del fondo)
GTK4_THEME="$HOME/.themes/sea-dark"; [[ "$DIR_NAME" == wall ]] && GTK4_THEME="$HOME/.themes/$GTK_THEME"
if [[ -d "$GTK4_THEME/gtk-4.0" ]]; then
    find "$HOME/.config/gtk-4.0" -maxdepth 1 -type l -lname "$HOME/.themes/*" -delete
    for f in "$GTK4_THEME/gtk-4.0"/*; do ln -sfn "$f" "$HOME/.config/gtk-4.0/"; done
    # gtk.css y gtk-dark.css: copia del tema + esquinas rectas (themes/gtk-shape.css)
    for f in gtk.css gtk-dark.css; do
        [[ -f "$GTK4_THEME/gtk-4.0/$f" ]] || continue
        rm -f "$HOME/.config/gtk-4.0/$f"
        cat "$GTK4_THEME/gtk-4.0/$f" "$BASE/themes/gtk-shape.css" > "$HOME/.config/gtk-4.0/$f"
    done
fi
# Igual con los iconos: Adwaita-tinted regenerado con otro tono conserva el nombre
[[ "$(gsettings get org.gnome.desktop.interface icon-theme)" == "'$ICON_THEME'" && "$ICON_THEME" != Adwaita ]] \
    && gsettings set org.gnome.desktop.interface icon-theme Adwaita
gsettings set org.gnome.desktop.interface icon-theme "$ICON_THEME"
gsettings set org.gnome.desktop.interface color-scheme "$COLOR_SCHEME"
gsettings set org.gnome.desktop.interface gtk-application-prefer-dark-theme "$GTK_DARK" >/dev/null 2>&1 || true
# Qt (qt5ct/qt6ct, Fusion): los colores salen de theme/qt.conf; los iconos breeze según el modo.
# Las apps abiertas releen la config al cambiar el fichero.
QT_ICONS=breeze-dark; [[ "$MODE" == light ]] && QT_ICONS=breeze
for f in "$HOME/.config/qt5ct/qt5ct.conf" "$HOME/.config/qt6ct/qt6ct.conf"; do
    [[ -f "$f" ]] && sed -i "s|^icon_theme=.*|icon_theme=$QT_ICONS|" "$f"
done
# Spotify (spicetify, tema "hypr"): color.ini sale de la paleta sin "#" (spicetify no lo acepta;
# la paleta lo lleva para que make-wall-theme.py la retiña). -n: sin reiniciar Spotify si suena
# (los colores nuevos se ven al volver a abrirlo).
SPICE_THEME="$HOME/.config/spicetify/Themes/hypr"
if [[ -x "$HOME/.spicetify/spicetify" && -d "$SPICE_THEME" && -f "$BASE/theme/spicetify.ini" ]]; then
    sed 's/=\( *\)#/=\1/' "$BASE/theme/spicetify.ini" > "$SPICE_THEME/color.ini"
    # Spotify recién actualizado (vuelve a estar xpui.spa sin parchear): refresh se niega por la
    # copia de la versión anterior, así que se rehace la copia y se aplica de nuevo
    SPICE_CMD=refresh; [[ -f /opt/spotify/Apps/xpui.spa ]] && SPICE_CMD="backup apply"
    ( "$HOME/.spicetify/spicetify" $SPICE_CMD -n >/dev/null 2>&1 & ) 9>&-
fi
# Vesktop: tema "hypr" regenerado con la paleta (se recarga solo si está abierto)
"$BASE/scripts/make-vesktop-theme.sh" || true
# ncspot y Telegram (scripts/make-app-themes.py; Telegram hay que abrir el fichero una vez para aplicarlo)
python3 "$BASE/scripts/make-app-themes.py" || true
# Zen Browser: colores de la interfaz (userChrome.css) según el tema
ZEN_DIR="$HOME/.zen"
if [ -f "$ZEN_DIR/profiles.ini" ] && [ -f "$THEME_DIR/zen/userChrome.css" ]; then
    # Perfil en uso = el "Default" de la sección [Install...]
    ZEN_PROFILE="$(awk -F= '/^\[Install/{i=1;next} /^\[/{i=0} i && $1=="Default"{print $2; exit}' "$ZEN_DIR/profiles.ini")"
    if [ -n "$ZEN_PROFILE" ] && [ -d "$ZEN_DIR/$ZEN_PROFILE" ]; then
        mkdir -p "$ZEN_DIR/$ZEN_PROFILE/chrome"
        cat "$THEME_DIR/zen/userChrome.css" "$BASE/themes/zen-shape.css" > "$ZEN_DIR/$ZEN_PROFILE/chrome/userChrome.css"
        # páginas internas (ajustes, descargas, about:…): colores de la paleta y esquinas rectas
        if [ -f "$BASE/themes/zen-content.css" ] && [ -f "$BASE/theme/kitty.conf" ]; then
            zc() { awk -v k="$1" '$1==k{sub(/^#/,"",$2); print toupper($2); exit}' "$BASE/theme/kitty.conf"; }
            sed -e "s/@BG@/$(zc background)/g" -e "s/@FG@/$(zc foreground)/g" \
                -e "s/@URL@/$(zc url_color)/g" -e "s/@DIM@/$(zc color8)/g" \
                "$BASE/themes/zen-content.css" > "$ZEN_DIR/$ZEN_PROFILE/chrome/userContent.css"
        fi
        # user.js (se aplica al arrancar Zen): permitir userChrome.css y poner la interfaz
        # en modo oscuro o claro según el tema (antes estaba forzada siempre a oscuro)
        ZEN_USERJS="$ZEN_DIR/$ZEN_PROFILE/user.js"
        touch "$ZEN_USERJS"
        sed -i '/legacyUserProfileCustomizations.stylesheets/d; /browser.theme.toolbar-theme/d; /browser.theme.content-theme/d; /browser.startup.homepage"/d; /zen.urlbar.replace-newtab/d' "$ZEN_USERJS"
        ZEN_MODE=0; [ "$MODE" = "light" ] && ZEN_MODE=1     # 0 = oscuro, 1 = claro
        {
            echo 'user_pref("toolkit.legacyUserProfileCustomizations.stylesheets", true);'
            echo "user_pref(\"browser.theme.toolbar-theme\", $ZEN_MODE);"
            echo "user_pref(\"browser.theme.content-theme\", $ZEN_MODE);"
            # página de inicio del rice (scripts/startpage.py); la de pestaña nueva la pone zen/zen.cfg
            # (autoconfig, en /opt/zen-browser-bin). Ctrl+T abre una pestaña de verdad, no la barra flotante.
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
# El tema SDDM usa el fondo actual (copia reducida; la hace wallpaper.sh sddm)
[[ "$DIR_NAME" == wall ]] && "$BASE/scripts/wallpaper.sh" sddm-copy >/dev/null 2>&1 || true

# Helper propiedad de root en /usr/local/bin (instalado por scripts/install-sddm-helper.sh)
sudo -n /usr/local/bin/sddm-theme-root.sh "$SDDM_THEME" || true

# === GRUB Theme === (helper instalado por scripts/install-grub-theme.sh)
# El de "wall" se regenera con el fondo (unos segundos: en segundo plano)
if [[ -x /usr/local/bin/grub-theme-root.sh ]]; then
    if [[ "$DIR_NAME" == wall ]]; then
        ( "$BASE/scripts/make-grub-theme.sh" wall "$WALL" >/dev/null 2>&1 \
            && sudo -n /usr/local/bin/grub-theme-root.sh wall ) >/dev/null 2>&1 9>&- &
    else
        sudo -n /usr/local/bin/grub-theme-root.sh "$THEME" || true
    fi
fi

# === Plymouth === (helper instalado por scripts/setup-root-extras.sh). Si los colores cambian
# rehace el initramfs (~20 s, prioridad baja): en segundo plano
if [[ -x /usr/local/bin/plymouth-theme-root.sh ]]; then
    ( "$BASE/scripts/make-plymouth-theme.sh" >/dev/null 2>&1 \
        && sudo -n /usr/local/bin/plymouth-theme-root.sh ) >/dev/null 2>&1 9>&- &
fi

hyprctl reload >/dev/null 2>&1 || true
# La barra (Quickshell) relee la paleta al crearse: se re-crea solo esa parte del rice (no todo el proceso)
quickshell ipc -c halo call halo restart bar >/dev/null 2>&1 9>&- || true
# Notificaciones (Quickshell): no se reinicia (perdería el historial); relee la paleta por IPC
quickshell ipc -c halo call notif reloadTheme >/dev/null 2>&1 9>&- || true

# Sin aviso al regenerar por un cambio de fondo (wallpaper.sh)
$KEEP_WALL || { "$BASE/scripts/sound.sh" theme; command -v notify-send >/dev/null 2>&1 && notify-send -h boolean:suppress-sound:true "Tema aplicado" "$THEME"; } || true
