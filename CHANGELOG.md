# Changelog

Every HALO version, newest first. The lines are the development repo's commit messages.

## Unreleased

- ci: tests in the check job; memory and every screen compared with the published version
- tests: unit tests (Python + qmltestrunner) and common/Logic.js for the pure QML logic
- ci-boot: wait up to 6 s more for a panel to draw / close, and a closed one may differ from the desktop by the clock

## 0.2.0 — 2026-12-16

- HALO 0.2.0: plugins, bars on any side, auto-hide, sizes, the hub's weather page and any-length timer, doctor, CI gallery
- doctor: flag a Quickshell built against another Qt (from the shell's own log) with the rebuild line
- bar: N. centred; the end zone ends one pad from the edge like the start one
- hub: the shrunk timer stays centred in the ring (fixed-height slot)
- hub: the timer's time shrinks to stay inside the ring from an hour up
- hub: weather detail page + timer of any length
- hub: its veil covers the whole screen (the bar's band too, blurred); the panel keeps clear of the bar by its reach
- bar auto-hide: stays while a panel that drops from it is open (Hyprland's openlayer / closelayer)
- hub, notifications: drop a clear step past the windows' real edge (Sys.winEdge = gaps_out + border), not a scaled guess that lined up with it
- bar auto-hide: fixed layer margin (the floating gap drawn inside) — changing it on tuck made the bar flicker under a pointer at the edge
- bar auto-hide: coming back it takes its room again (windows move down, not under it); no peeks; OSD levels while it is away
- bar: auto-hide over tiled windows (bar.autohide, off by default) — back at the screen edge, on a workspace switch, during an island flash
- theme: ui.size (default 1.2) instead of screen width / 1440 — HALO was scaled twice, 42 % bigger than every app
- repo viewer: the header sentence ends before the buttons (a fixed width ran under them); tracking line elides
- lock: entrance starts once the snapshot is decoded, grain preloaded and at 24 steps/s, tinted in the accent over the wallpaper's haze
- zen: HALO details removed (the user's call); back to the theme colours + square corners
- frame: corner brackets removed (the user's call); the active border is full again
- zen: HALO type (mono address bar and tabs), an accent rule on the selected tab, hairlines instead of shadows
- lock: the desktop dissolves into the lock through a burst of grain (.9 s) instead of a hard cut
- frame: corner brackets around the focused window (glide with the orb's curve); the active border steps back to 45 % — windows.brackets, Settings → Windows
- hypr: workspaces land with the bar orb's glide (overshoot), slide 20 %
- bar: dividers between every module (left zone, modes, plugins), not only the status pieces
- bar: status pieces restyled — quiet labels, bright values, level hairline, AC / FULL / VOL —, N. lit only when there is something, 1 px dividers
- media titles: always one line (island, music panel, hub, now playing) — line breaks inside a title drew two lines over each other
- downloads: sorted into folders a minute after they finish; old never-opened ones offered to the trash once a week
- notifications: later (10 min · 1 hour · tomorrow) on every card, and one summary when a silence ends
- desktop: a floating window opening on an empty workspace no longer blinks the widgets out
- agenda: a notice before each event (Settings → Region → Remind me of events)
- desktop + horizon: floating windows don't stop them, only a tiled one does
- capture: Super+S right after a capture works again
- repo viewer: 'o repos' in the footer's key hints
- capture: Super+S works while the last popup is up, no pointer in the picture, a close button
- notifications: 4 / 3 s, an app can only shorten it, a real close button
- repo viewer: back to the repo list (O or the 'repos' button), Esc there returns
- check-deps --plugins=A,B; cava out of HALO's own list
- plugins: needs — what a plugin needs that HALO doesn't
- system panel: no 'null°C · 0.0 GHz' on machines without those sensors
- install.sh --yes --deps: the package manager doesn't ask either (--noconfirm, -y…)
- system panel: an unknown GPU (a VM's) isn't 'integrated'
- hints without pacman; privacy root setup installs through any distro's manager
- updates and package count on any distro; rice update without yay
- system panel: AMD and Intel GPUs, not always 'NVIDIA'
- hyprland.lua: NVIDIA's variables when it is the only GPU
- plugins.py: shipped (for install.sh's chooser), migrate --only LIST
- tools: distro.sh — check-deps, the doctor say the install line of any distro
- git-backend: split into the gitbackend package
- repo: split the viewer's Repo.qml into its panes
- settings: split Settings.qml into the model, the rows and two tabs' logic
- bar: split Bar.qml into BarState, Island, IslandV
- backends: from ~/.config/waybar/scripts into HALO (quickshell/halo/backends)
- scripts: shellcheck clean (warnings)
- colours: the inline hex values move to Theme
- Proc for the backends; broken data files are kept, not overwritten
- common/Media: one rule for which player HALO shows
- Sys.tools: HALO's tools found from common/, not a fixed path
- settings: bring back moveRow() and gb()
- plugins: uninstalling one also forgets the keys you gave it
- settings: every plugin's settings in the Plugins tab
- plugins: the autoclicker, as a plugin HALO ships
- plugins v2: the optional pieces leave the shell
- settings: HALO's own pieces in the Plugins section
- settings: a Plugins section
- plugins: your own bar modules and desktop widgets
- hub: the battery's last 24 hours
- themes you can share: halo theme export / import / list / apply
- ci: a public gallery of every panel, light and dark
- doctor: a notice at login, and in bug reports
- memory: no huge pages for the shell, three more parts on demand
- ci: open every panel and check it drew and closed
- halo doctor: one pass over what HALO leans on
- settings: per-app notification modes and the hub tab order
- old rice leftovers removed (make-sea-gtk-theme, make-vesktop-theme, notif-menu, nm-applet autostart, stray images); configs of apps no longer installed or being removed (Dolphin, easyeffects, nwg-look)
- before uninstalling the old rice's packages: hyprlock uses JetBrains Mono (not Tamzen), GTK settings name halo-dark (not catppuccin / sea-dark); launcher's dark / light run HALO's apply-theme (the old one is gone) and the broken 'wallpaper colors' entry is dropped (Themes panel does it)
- old rice's test tools removed (rice shots / sheet / video / soak / motion: they drove the old panels and rice.service; HALO's are tools/readme-*), and the unused radar / wall-luma backends
- old rice's boot chain and wall theme removed (GRUB / SDDM / Plymouth generators and root-helper installers, hypr/sddm, themes/*/grub|sddm|grub.env, themes/wall, Tamzen, x_spin.py, the old apply-theme.sh); wallpaper.sh keeps only the wallpaper (HALO's boot is halo/boot)
- arch-restore removed (it restored the old dotfiles-sxe setup, which is kept on GitHub); hyprland.lua drops its first-login hook
- app configs, wallpapers and the Arch restore kit move here from the retired ~/dotfiles repo (kitty, nvim, zsh, gtk / qt, btop, cava, mpv, Thunar…, ~/Backgrounds): private, excluded from the public repo except cava/music-menu.conf (the music panel's waveform)
- the old rice is retired: no fallback to its panels or rice.service (switcher, qs-menu, rescue's B, halo try/back, dev.sh, rice-doctor, resident panels); hypr/scripts/lock.sh only hands over to HALO's lock or hyprlock; old launchers and units untracked
- old boot-theme generators: TamzenBar moves to hypr/fonts (it lived in the old rice's quickshell/common, being retired)
- launcher: 'screenshot' and 'repo viewer' (and Alt+Enter on a project) run HALO's tools; they ran the old rice's hypr/scripts launchers (old selector / old repo viewer)
- capture: the pinned screenshot is HALO's now (capture/Pin.qml, own entry pin/shell.qml so it neither blocks nor gets closed by the next capture); was the old rice's quickshell/shot-pin
- CI boot: drop sway's file capability in the container (exec failed: Operation not permitted); ci-boot.sh fails when the shell never wrote a log instead of passing the QML check, and starts from an empty log
- hub comes out of the island wherever the bar is: under a top bar, over a bottom one, beside a side bar centred on the island; slides and grows from that side, goes back the same way
- bar: content clipped at the bar's edge (the island's and cava's glow spilled past a floating / compact bar); only the overshoot lines go beyond
- desktop: the layout scales to the width a side bar leaves (was only pushed over, so the commit grid ran off the right edge)
- desktop widgets keep clear of a left / right / bottom bar: the bar publishes its edge and reach (Shared.barEdge / barReach), the widget stage is inset by it
- bar, side layout: the island stands up (time hours over minutes, day over month, upright level / timer / REC faces, long words turned), volume and battery get a level line, the workspace number stays upright
- bar: zones placed by x / y — switching anchors with the position left them off screen after left → top (only the island stayed); IPC bar layout describes what each bar holds
- Settings: bar position and style, BAR MODULES (show / hide, shift ↑↓ to reorder), workspace look, notification corner
- bar: top / bottom / left / right (a column on the sides, turned pieces read like a spine), edge / floating / compact, modules in any order or hidden, workspaces as orbs / numbers / both; notifications in any corner
- Settings → Region → Calendars: show / hide, add an iCal link (checked by downloading it), remove — no more editing calendars.txt by hand
- hub Wi-Fi: saved networks can be forgotten (→ / right-click / F opens their options: connect, forget, new password, edit); forget reports a failure instead of hiding it
- CI boot job: clean Arch container, install.sh as a user, tools/ci-boot.sh (Hyprland --verify-config, the shell on headless sway with every part loaded, no QML errors); install.sh copes without a user manager
- tools/vm-test.sh: install HALO on a clean Arch VM the README's way (qemu + KVM, no sudo), log in, collect status, report, journal; README and CONTRIBUTING say so
- bluetoothctl gets a deadline everywhere: without bluetoothd it waited forever (halo report, the bar, the hub on machines without Bluetooth)
- lock, screensaver: a hung screen snapshot (grim) can no longer hold the lock back — 2 s at most (found on a clean VM)
- README: every keybinding in docs/KEYS.md (defaults from the live bind list, built by publish.sh); the setups bind no longer names one person's groups
- settings.json gets a format version: settings-migrate.py moves an older file forward (backup first) on install/update, login and import; schema knows version and welcome.apps
- rice-check: run by hand it checks both bare repos (it fell back to ~/dotfiles alone and never saw HALO's files)
- English everywhere: comments, docstrings, usage lines and messages of the shipped scripts and configs (the Spanish date words the launcher parses and the localized window titles in rules stay); palette-header matching in make-halo-theme/make-wall-theme follows
- first start (onboard/): six keyboard-first screens — layout, main key, look, apps, region, ready — written at the end; startup.sh opens it on a fresh install, halo firstrun again
- generic defaults: welcome apps = your browser/files/terminal/editor (Settings → Apps), updates through yay/paru/pacman in your terminal; setups skip apps that aren't installed and take alternatives; public setups.json without personal apps (tools/public/defaults); updates keep setups.json and hypridle.conf
- security: privacy helper reads a blocklist only from a file the caller owns (was any file, as root); boot helper takes only the pinned SDDM Main.qml and known theme.conf lines; SECURITY.md

## 0.1.0 — 2026-11-30

- First public version.
