#!/usr/bin/env bash
# halo-boot-root.sh (2026-11-25, phase 8): installs HALO's boot chain, built by make-boot.py in the user's
# ~/.cache/halo/boot, into the system. Runs as root through sudo (NOPASSWD for this one file only — see
# install-root.sh, which copies it to /usr/local/bin with @USER@/@HOME@ filled in).
#   halo-boot-root.sh grub|plymouth|sddm|all
# Takes only plain files with expected names (no links, no paths), like the old rice's helpers.
#   grub      → /boot/grub/themes/halo; GRUB_THEME points there (grub-mkconfig only when that or the fonts change)
#   plymouth  → /usr/share/plymouth/themes/halo; default theme + initramfs only when something changed
#   sddm      → /usr/share/sddm/themes/halo; [Theme] Current=halo in /etc/sddm.conf
# Going back to the old chain: the old helpers are untouched (sddm-theme-root.sh, grub-theme-root.sh …).
# Other Arch-based systems (2026-11-27, EndeavourOS): each piece runs only where its tool is there — GRUB only
# with /etc/default/grub + grub-mkconfig (systemd-boot / Limine have no theme: skipped), Plymouth only when
# installed, and its initramfs through what the system uses (dracut-rebuild on EndeavourOS, mkinitcpio on Arch,
# else dracut), SDDM only when installed. The kernel line is never edited: without "splash" it only says so.
# Security (2026-11-30): the login screen runs Main.qml and is where every password on this machine is typed,
# so a user-level program must not be able to put its own QML there through this NOPASSWD helper. Main.qml
# goes in only if it is the one HALO ships (its sha256, pinned by install-root.sh: after an update that
# changes it, run install-root.sh again); theme.conf only as known key=value lines; metadata.desktop is
# written here. GRUB / Plymouth get images, fonts and a theme / script file: no way to run commands, but
# they are parsed by root at boot, so keep GRUB and Plymouth updated.
set -euo pipefail
U=@USER@; SRC=@HOME@/.cache/halo/boot
MAIN_SHA=@MAINSHA@
what="${1:-all}"
copy() {   # copy SRC_DIR DEST_DIR REGEX
    local from=$1 dest=$2 re=$3 name
    rm -rf "$dest.new"; mkdir -p "$dest.new"
    while IFS= read -r -d '' name; do
        [[ $name =~ $re ]] || continue
        runuser -u "$U" -- cat -- "$from/$name" > "$dest.new/$name"
    done < <(runuser -u "$U" -- find "$from" -maxdepth 1 -type f -printf '%f\0')
}
same() { [[ -d $1 ]] && diff -rq "$1" "$1.new" >/dev/null 2>&1; }

if [[ $what == grub || $what == all ]] && ! { [[ -f /etc/default/grub ]] && command -v grub-mkconfig >/dev/null; }; then
    echo "grub: not used here (systemd-boot / Limine?) — skipped"
elif [[ $what == grub || $what == all ]]; then
    D=/boot/grub/themes/halo
    copy "$SRC/grub" "$D" '^[A-Za-z0-9_-][A-Za-z0-9_.-]*\.(png|pf2)$|^theme\.txt$'
    [[ -f $D.new/theme.txt ]] || { echo "no theme.txt in $SRC/grub" >&2; rm -rf "$D.new"; exit 1; }
    fonts_changed=1; [[ -d $D ]] && diff <(ls "$D"/*.pf2 2>/dev/null | xargs -n1 basename) <(ls "$D.new"/*.pf2 | xargs -n1 basename) >/dev/null && fonts_changed=0
    rm -rf "$D"; mv "$D.new" "$D"
    if ! grep -q "^GRUB_THEME=\"$D/theme.txt\"" /etc/default/grub || (( fonts_changed )); then
        cp -n /etc/default/grub /etc/default/grub.before-halo
        if grep -q '^GRUB_THEME=' /etc/default/grub; then sed -i "s|^GRUB_THEME=.*|GRUB_THEME=\"$D/theme.txt\"|" /etc/default/grub
        else echo "GRUB_THEME=\"$D/theme.txt\"" >> /etc/default/grub; fi
        grub-mkconfig -o /boot/grub/grub.cfg >/dev/null 2>&1
    fi
fi
initramfs() {
    if command -v dracut-rebuild >/dev/null; then nice -n 19 ionice -c3 dracut-rebuild >/dev/null
    elif command -v mkinitcpio >/dev/null; then nice -n 19 ionice -c3 mkinitcpio -P >/dev/null
    elif command -v dracut >/dev/null; then nice -n 19 ionice -c3 dracut --regenerate-all --force >/dev/null
    else echo "plymouth: no mkinitcpio / dracut found — rebuild the initramfs yourself" >&2; fi
}
if [[ $what == plymouth || $what == all ]] && ! command -v plymouth-set-default-theme >/dev/null; then
    echo "plymouth: not installed — skipped (install the plymouth package to have the boot animation)"
elif [[ $what == plymouth || $what == all ]]; then
    D=/usr/share/plymouth/themes/halo
    copy "$SRC/plymouth" "$D" '^h[0-9]+\.png$|^halo\.script$'
    [[ -f $D.new/halo.script ]] || { echo "no halo.script in $SRC/plymouth" >&2; rm -rf "$D.new"; exit 1; }
    printf '[Plymouth Theme]\nName=halo\nDescription=HALO: a point of light, then the eclipse (halo/boot/make-boot.py)\nModuleName=script\n\n[script]\nImageDir=%s\nScriptFile=%s/halo.script\n' "$D" "$D" > "$D.new/halo.plymouth"
    if same "$D" && [[ "$(plymouth-set-default-theme)" == halo ]]; then rm -rf "$D.new"
    else
        rm -rf "$D"; mv "$D.new" "$D"
        plymouth-set-default-theme halo
        initramfs
    fi
    grep -qw splash /proc/cmdline || echo "plymouth: the kernel line has no 'splash', so it won't show — add 'quiet splash' (GRUB: /etc/default/grub; systemd-boot on EndeavourOS: /etc/kernel/cmdline, then reinstall-kernels)"
fi
if [[ $what == sddm || $what == all ]] && ! [[ -d /usr/share/sddm ]]; then
    echo "sddm: not installed (another login screen?) — skipped"
elif [[ $what == sddm || $what == all ]]; then
    D=/usr/share/sddm/themes/halo
    copy "$SRC/sddm/halo" "$D" '^(Main\.qml|metadata\.desktop|theme\.conf)$'
    mkdir -p "$D.new/fonts"
    while IFS= read -r -d '' name; do
        [[ $name =~ ^[A-Za-z0-9_-]+\.ttf$ ]] && runuser -u "$U" -- cat -- "$SRC/sddm/halo/fonts/$name" > "$D.new/fonts/$name"
    done < <(runuser -u "$U" -- find "$SRC/sddm/halo/fonts" -maxdepth 1 -type f -printf '%f\0')
    [[ -f $D.new/Main.qml ]] || { echo "no Main.qml in $SRC/sddm/halo" >&2; rm -rf "$D.new"; exit 1; }
    if [[ "$(sha256sum < "$D.new/Main.qml" | cut -d' ' -f1)" != "$MAIN_SHA" ]]; then
        echo "sddm: Main.qml is not the one pinned when install-root.sh ran (HALO updated? run it again) — skipped" >&2
        rm -rf "$D.new"; exit 1
    fi
    if grep -vqE '^(\[General\]|mode=(dark|light)|(peri|lilac)=#[0-9a-fA-F]{6}|clock24=(true|false))$' "$D.new/theme.conf" 2>/dev/null; then
        echo "sddm: unexpected line in theme.conf — skipped" >&2; rm -rf "$D.new"; exit 1
    fi
    printf '[SddmGreeterTheme]\nName=HALO\nDescription=The HALO lock as the login screen (halo/boot/sddm)\nType=sddm-theme\nVersion=1.0\nMainScript=Main.qml\nConfigFile=theme.conf\nTheme-Id=halo\nTheme-API=2.0\nQtVersion=6\n' > "$D.new/metadata.desktop"
    chmod -R u=rwX,go=rX "$D.new"
    rm -rf "$D"; mv "$D.new" "$D"
    if grep -q '^Current=' /etc/sddm.conf 2>/dev/null; then sed -i 's|^Current=.*|Current=halo|' /etc/sddm.conf
    else printf '[Theme]\nCurrent=halo\n' >> /etc/sddm.conf; fi
fi
