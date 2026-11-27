# HALO — Hyprland + Quickshell

> [!WARNING]
> **Work in progress.** HALO is under active development: it is used every day on one Arch laptop and is being
> made to work on other machines (laptops and desktops, Intel / AMD / NVIDIA), but it may not be stable yet.
> Expect rough edges, read the scripts before running them, and keep the backup the installer makes
> (`~/halo-backup-DATE/`). Bug reports are welcome in the issues.

**A night sky over a horizon of light.** HALO is an Arch Linux rice built from one idea:
deep black or paper white, a single periwinkle accent, glowing orbs, eclipse rings and film grain,
with tiny technical labels next to very big black words. The whole desktop shell is Quickshell:
bar, launcher, hub, notifications, lock screen, welcome screen and every menu. Everything follows
one theme, light or dark, live: the shell, kitty, Neovim, GTK/Qt, Zen, Spotify, Vesktop, VS Code,
GRUB, SDDM and the start page.

![HALO desktop](.config/quickshell/halo/docs/readme/dark-desktop.jpg)

![demo](.config/quickshell/halo/docs/readme/demo.webp)

▶ **[Full demo video (with sound)](.config/quickshell/halo/docs/readme/demo.mp4)**

### Dark and light

| dark | light |
|---|---|
| ![](.config/quickshell/halo/docs/readme/dark-desktop.jpg) | ![](.config/quickshell/halo/docs/readme/light-desktop.jpg) |
| ![](.config/quickshell/halo/docs/readme/dark-terminals.jpg) | ![](.config/quickshell/halo/docs/readme/light-terminals.jpg) |

---

## A tour

### Welcome

At login a point of light blooms, an eclipse covers it with the clock inside, and you're greeted.
It shows your quick apps, weather, battery, disk and RAM, the boot time, today's agenda, and the
apps from your last session, which you can restore with one key.

| | |
|---|---|
| ![welcome](.config/quickshell/halo/docs/readme/dark-welcome.jpg) | ![welcome](.config/quickshell/halo/docs/readme/light-welcome.jpg) |

### The desktop: clock, synced lyrics, island

On an empty workspace you see the horizon wallpaper, the clock, and the **synced lyrics** of whatever
is playing. You can also add sticky notes. The bar holds workspaces as orbs, cava with the accent
gradient, and a **dynamic island** for the clock, track changes, volume, timers, recording and modes.

| | |
|---|---|
| ![desktop](.config/quickshell/halo/docs/readme/dark-desktop.jpg) | ![island](.config/quickshell/halo/docs/readme/dark-island-volume.jpg) |

### Launcher — `Super + Space`

Apps, a calculator, run, web search, files, repos, glyphs, actions and open windows. Results are
ranked by match and usage, and the eclipse previews the selected item. `Super + Shift + V` opens
the clipboard history.

| | |
|---|---|
| ![launcher](.config/quickshell/halo/docs/readme/dark-launcher.jpg) | ![search](.config/quickshell/halo/docs/readme/light-launcher-search.jpg) |

### Hub — click the clock, or `Super + N`

One panel with tabs:
- **Today:** month calendar with .ics agenda, weather, a timer / pomodoro, quick toggles.
- **Control:** Wi-Fi, Bluetooth, VPN, do not disturb, focus, night light, game mode, volume,
  brightness, power profile.
- **System:** graphs, per-core usage, fans, processes.
- **Sound:** outputs, inputs and per-app volume.
- **Wi-Fi** and **Bluetooth.**

`A.VOL` and `B.BAT` in the bar jump straight to their tab.

| | |
|---|---|
| ![today](.config/quickshell/halo/docs/readme/dark-hub-today.jpg) | ![control](.config/quickshell/halo/docs/readme/dark-hub-control.jpg) |
| ![system](.config/quickshell/halo/docs/readme/dark-hub-system.jpg) | ![sound](.config/quickshell/halo/docs/readme/light-hub-sound.jpg) |

### Music, lyrics and a 10-band EQ

The music screen has the player, synced lyrics (LRCLIB) and a system-wide 10-band equalizer
(a PipeWire filter-chain) with presets.

| | |
|---|---|
| ![music](.config/quickshell/halo/docs/readme/dark-music.jpg) | ![music](.config/quickshell/halo/docs/readme/light-music.jpg) |

### Notifications

HALO is its own notification server. It supports actions, inline replies (`Super + Shift + N`),
images and do not disturb. The centre has search, grouping by app, and a clear-all you can undo.

| | |
|---|---|
| ![popups](.config/quickshell/halo/docs/readme/dark-notifications.jpg) | ![centre](.config/quickshell/halo/docs/readme/dark-notification-centre.jpg) |

### Windows: overview, setups, Alt+Tab

- **Overview** (`Super + Tab`): every workspace with live thumbnails. Drag a window to another
  workspace.
- **Setups** (`Super + U`): code, gaming, study and chill layouts, opened in one go.
- **Alt + Tab:** a switcher with thumbnails.

| | |
|---|---|
| ![overview](.config/quickshell/halo/docs/readme/dark-overview.jpg) | ![switcher](.config/quickshell/halo/docs/readme/dark-switcher.jpg) |

### Shortcuts, themes, settings

- **Keys** (`Super + H`): every shortcut, read live from Hyprland's binds, with a filter.
- **Themes** (`Super + Shift + T`): light or dark, the HALO accent or one taken from the wallpaper,
  and a wallpaper browser.
- **Settings** (`Super + I`): every option, fully usable from the keyboard.

| | |
|---|---|
| ![keys](.config/quickshell/halo/docs/readme/dark-keys.jpg) | ![themes](.config/quickshell/halo/docs/readme/dark-themes.jpg) |
| ![settings](.config/quickshell/halo/docs/readme/dark-settings.jpg) | ![settings](.config/quickshell/halo/docs/readme/light-settings.jpg) |

### Privacy — `Super + O`

- **Right now:** shows who is using the mic, camera or screen.
- **DNS shield:** dnscrypt-proxy with a blocklist.
- **Ghost mode:** VPN, encrypted DNS, and a new MAC and hostname.
- **Clipboard guard:** password-looking text is wiped after 30 s.
- **PANIC** (`Super + Esc`): mutes the mics, unplugs the webcam, wipes the clipboard and locks.

| | |
|---|---|
| ![privacy](.config/quickshell/halo/docs/readme/dark-privacy.jpg) | ![power](.config/quickshell/halo/docs/readme/dark-power.jpg) |

### Lock screen and screensaver

The lock is the "□ love?" box under a breathing eclipse. It authenticates through PAM, and
hyprlock takes over automatically if it ever dies. To unlock, the eclipse opens up to the whole
screen and "welcome back." fades into your desktop. The screensaver is the eclipse clock drifting
slowly across the screen.

| | |
|---|---|
| ![lock](.config/quickshell/halo/docs/readme/dark-lock.jpg) | ![lock](.config/quickshell/halo/docs/readme/light-lock.jpg) |
| ![screensaver](.config/quickshell/halo/docs/readme/dark-screensaver.jpg) | ![screensaver](.config/quickshell/halo/docs/readme/light-screensaver.jpg) |

### Zen's start page

Every new tab is a HALO page: the clock, the eclipse, a "□ search?" box, your most visited sites,
the agenda and the week's weather. Its colours and tab icon follow the theme.

| | |
|---|---|
| ![zen](.config/quickshell/halo/docs/readme/dark-zen-startpage.jpg) | ![zen](.config/quickshell/halo/docs/readme/light-zen-startpage.jpg) |

### Tools

- **Repo viewer** (`Super + K`): the commit graph, branches, staging, a merge simulation, blame,
  reflog recovery, rewriting history, and a secrets scan before every push.
- **Screenshots** (`Super + S`): region, window or screen. Afterwards you can edit, OCR, pin or save.
- **Shelf** (`Super + Y`): drop files, links or text on the left edge and drag them out later.
  New downloads land there too.

| | |
|---|---|
| ![repo](.config/quickshell/halo/docs/readme/dark-repo.jpg) | ![capture](.config/quickshell/halo/docs/readme/dark-capture.jpg) |

### From power-on

GRUB and SDDM follow light and dark. Plymouth is the point of light that blooms into the eclipse.

| | |
|---|---|
| ![grub](.config/quickshell/halo/docs/readme/dark-grub.jpg) | ![grub](.config/quickshell/halo/docs/readme/light-grub.jpg) |
| ![sddm](.config/quickshell/halo/docs/readme/dark-sddm.jpg) | ![plymouth](.config/quickshell/halo/docs/readme/plymouth.jpg) |

---

## Details

| | |
|---|---|
| **OS** | Arch Linux |
| **WM** | Hyprland 0.57 (Lua config) |
| **Shell** | Quickshell: one process, one lazily loaded part per screen, live reload, a safe mode |
| **Type** | Inter Tight (display), JetBrains Mono (labels), Instrument Serif (dates, lyrics) |
| **Terminal** | kitty + zsh, fastfetch with an animated eclipse logo |
| **Editor** | Neovim (LazyVim) with an eclipse dashboard; VS Code follows the theme too |
| **Apps themed** | GTK/Qt, Zen, Spotify (spicetify), Vesktop, btop, mpv |
| **Lock / idle** | the HALO lock (hyprlock as automatic fallback), hypridle, the HALO screensaver |
| **Boot** | GRUB, Plymouth, SDDM, all generated from the same palette |

Decorative motion runs at 30 fps or less and pauses when nothing is shown (the wallpaper only
moves on an empty workspace, on AC). Every panel works without the mouse.

## Keys

| Key | Action |
|---|---|
| `Super + Space` | Launcher |
| `Super + Q` / `W` / `E` | Terminal / browser / file manager |
| `Super + N` | Hub (control centre) |
| `Super + Tab` | Overview |
| `Alt + Tab` | Window switcher |
| `Super + U` | Setups |
| `Super + O` | Privacy |
| `Super + I` | Settings |
| `Super + Shift + T` | Themes and wallpapers |
| `Super + S` / `R` | Screenshot / record the screen |
| `Super + Y` | Shelf |
| `Super + K` | Repo viewer |
| `Super + D` / `Shift + D` | Focus mode / lofi mode |
| `Super + G` | Game mode |
| `Super + L` | Lock |
| `Super + M` | Power menu |
| `Super + Esc` | Panic |
| `Super + H` | **Every other shortcut** |

## Dependencies

All from Arch's official repos (`pacman -S`); `install.sh` checks them and prints the line
for what is missing (`.config/quickshell/halo/tools/check-deps.sh --pacman`).

**Required**

| Package | For |
|---|---|
| `hyprland` | the compositor (0.57 or newer: the config is Lua) |
| `quickshell` | the shell itself |
| `hypridle` | idle: dim, lock, screen off, suspend |
| `hyprlock` | the fallback lock screen |
| `hyprsunset` | night light and software brightness |
| `jq` | every backend reads settings.json with it |
| `python` | the watchers and most backends |
| `pipewire-audio` | sounds |
| `wireplumber` | volume |
| `libpulse` | audio devices |
| `playerctl` | media keys and the music panel |
| `libnotify` | notifications from scripts |
| `grim` | screenshots, the lock's frozen desktop |
| `slurp` | choosing a region |
| `wl-clipboard` | the clipboard |
| `cliphist` | clipboard history |
| `imagemagick` | wallpapers and thumbnails |
| `ffmpeg` | wallpaper colours, recordings |
| `awww` | the photo wallpaper (awww-daemon) |
| `cava` | the bar's sound bars |
| `xdg-user-dirs` | the Downloads / Pictures folders in your language |
| `fontconfig` | fonts |

**Optional** (each one only turns on one feature)

| Package | For |
|---|---|
| `hyprpolkitagent` | password prompts when an app asks for admin rights (polkit) |
| `networkmanager` | Wi-Fi in the hub |
| `bluez-utils` | Bluetooth in the hub |
| `upower` | battery (laptops) |
| `power-profiles-daemon` | power profiles |
| `brightnessctl` | backlight on screens that have one |
| `hyprpicker` | the colour picker |
| `satty` | editing a screenshot |
| `tesseract` | text from a screenshot (OCR) |
| `gpu-screen-recorder` | screen recording |
| `dnscrypt-proxy` | the DNS shield (privacy) |
| `kitty` | the default terminal |
| `wtype` | typing from the launcher |
| `pacman-contrib` | the update count |
| `usbutils` | the USB guard's device names |
| `udisks2` | mounting USB drives by themselves (usb-watch.py) |
| `zenity` | importing settings from a file |
| `fprintd` | unlocking with a fingerprint (laptops with a reader) |
| `ddcutil` | brightness of external monitors (desktops) |

Also `python-gobject` (required: the screensaver's idle filter).

From the AUR (optional): `zen-browser-bin` (the default browser; any browser works, Settings → Apps).

## Install

> HALO was made on one Arch laptop and is now meant to work on others, laptops and desktops alike. Read the
> scripts before you run them; the installer backs up everything it replaces.

**1. Packages.** Hyprland 0.57 or newer (the config is Lua) and Quickshell, both in Arch's `extra` repo.
The installer checks the rest and prints the `pacman` line for what's missing; to see it first:

```sh
git clone <this repo's URL> ~/halo-src && cd ~/halo-src
.config/quickshell/halo/tools/check-deps.sh --pacman
```

Optional extras: `swh-plugins` (a limiter for the equaliser), `proton-vpn-gtk-app` (ghost mode),
`zen-browser-bin` from the AUR (the default browser; any browser works, Settings → Apps).

**2. Run the installer.** `./install.sh --dry-run` shows what it would do; `./install.sh` does it. It copies
the files into your home, moves anything it replaces to `~/halo-backup-DATE/`, and never uses sudo.

**3. Log in to Hyprland.** `halo.service` starts the shell. `halo status`, `halo logs` and `halo restart`
work from a terminal; `Super+Ctrl+Alt+R` restarts the shell if it ever gets stuck.

**4. Make it yours.** Everything is in Settings (`Super+I`):

- **Keys** — change any keybinding, or the main modifier (Super / Alt). The cheat sheet (`Super+H`) follows.
- **Display / Input** — keyboard layout (empty = your system's), light, colour, text size, lite mode.
- **Power** — idle times, power profile; battery and lid options appear on laptops only.
- **Region** — date format, first day of the week, °C / °F, weather city (empty = by IP).

Monitors and scale come from `~/.config/hypr/hosts/`: `default.lua` (every monitor at its preferred mode)
fits most machines; the OMEN file shows how to describe a laptop panel with its own refresh rates.
The agenda reads one `.ics` link per line from `~/.config/hypr/calendars.txt`.
HP OMEN / Victus laptops: `sudo ~/.config/hypr/scripts/fan-root-setup.sh` once lets game mode (and the heat alarm,
CPU ≥ 90 °C / GPU ≥ 83 °C) run the fans at full speed — the firmware's own curve ramps late under Linux.
Wallpapers live in `~/Backgrounds` (Themes, `Super+Shift+T`, lists them); until you add some, a plain black or white
one is made there. Default apps (terminal, browser, files, editor) are whatever you pick in Settings → Apps;
if one isn't installed, HALO opens the first installed one it knows.

**Optional root steps** (each one is run once, by you, with sudo; each script says what it does at the top):

| Script | What for |
|---|---|
| `.config/quickshell/halo/boot/install-root.sh` | GRUB, Plymouth and SDDM in HALO's look, following the theme |
| `.config/hypr/scripts/privacy-root-setup.sh` | the privacy screen's root parts: the DNS shield, unplugging the camera, the random hostname for ghost mode |
| `.config/hypr/scripts/usb-guard-root-setup.sh` | the USB guard (new external devices get no driver while locked) |
| `.config/hypr/zen/install-startpage.sh` | Zen's new tab becomes HALO's start page |

**EndeavourOS and other Arch-based systems:** same packages, same steps. The boot step adapts: GRUB is themed
only where GRUB is used (systemd-boot has no themes), Plymouth's initramfs is rebuilt with `dracut-rebuild` /
`mkinitcpio`, and it tells you if the kernel line lacks `splash`.
**Desktops:** brightness keys dim the monitor itself over DDC/CI with `ddcutil` (Settings → Display →
Brightness: auto picks it when there is no laptop backlight). It needs the `i2c-dev` module once:
`echo i2c-dev | sudo tee /etc/modules-load.d/i2c-dev.conf && sudo modprobe i2c-dev`.
**NVIDIA:** on a laptop or desktop with two GPUs, the shell loads only Mesa's EGL when every screen is on the
Intel / AMD GPU (it saves memory; `tools/qs-run.sh`). Screens on the NVIDIA card, or a crash right after start,
keep the normal setup. To force either way: `HALO_EGL=default` or `HALO_EGL=mesa` in `~/.config/environment.d/halo.conf`.
**Fingerprint:** with `fprintd` and a finger enrolled (`fprintd-enroll`), the lock also takes the fingerprint.

## Layout

The repo mirrors your home: every file lands at the same path under `~`.

```
.config/quickshell/halo/   the shell: shell.qml + one folder per part (bar, hub, launcher, lock …),
                           common/ (Theme and shared components), tools/, boot/, docs/
.config/hypr/              Hyprland (Lua), hypridle, scripts, sounds, the start page
.config/waybar/scripts/    the backends the panels call (history: they once fed waybar)
.config/systemd/user/      halo.service and the helpers
```

The design system is documented in
[`docs/DESIGN.md`](.config/quickshell/halo/docs/DESIGN.md).
