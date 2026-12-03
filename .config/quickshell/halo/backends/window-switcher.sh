#!/usr/bin/env bash
# Window switcher (Alt+Tab): the switcher part of HALO (halo/tools/switcher.sh), next / prev / confirm.
# 2026-11-30: the old rice's switchers (rice.service, quickshell/window-switcher) are gone with the dotfiles repo.
exec "$HOME/.config/quickshell/halo/tools/switcher.sh" "$@"
