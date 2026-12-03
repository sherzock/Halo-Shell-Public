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

▦ **[Every panel, light and dark](https://sherzock.github.io/Halo-Shell-Public/)** — screenshotted by the CI on every change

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

All of them, grouped (windows, workspaces, media keys…): **[docs/KEYS.md](.config/quickshell/halo/docs/KEYS.md)**.
Settings → Keys changes any shortcut, or makes Alt the main key.

## Dependencies

All from Arch's official repos (`pacman -S`); `install.sh` checks them and prints the line
for what is missing (`.config/quickshell/halo/tools/check-deps.sh --cmd`).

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

## Try it first

`./try.sh` opens HALO in a window of the desktop you already use (GNOME, KDE, Sway, Hyprland… anything on
Wayland), without installing anything: a nested Hyprland with its own home under `~/.cache/halo-try`. Inside
the window the main key is **Alt** (your desktop keeps Super): `Alt+Space` launcher, `Alt+H` every keybinding,
`Alt+I` Settings, `Alt+Shift+M` ends it. Only the shell runs there: no auto-lock, no privacy watchers, no fan or
power changes. The power menu inside it is real (suspend, reboot and shut down act on your machine).
It needs the packages below; `./try.sh --fresh` starts over from a clean copy.

## Install

> HALO was made on one Arch laptop and is now meant to work on others, laptops and desktops alike. Read the
> scripts before you run them; the installer backs up everything it replaces.

**1. Packages.** Hyprland 0.57 or newer (the config is Lua), Quickshell and systemd. The installer checks
the rest and prints the install line for your distro; with `--deps` (or a yes when it asks) it runs it. To see
it first:

```sh
git clone <this repo's URL> ~/halo-src && cd ~/halo-src
.config/quickshell/halo/tools/check-deps.sh --cmd
```

| Distro | Packages |
|---|---|
| Arch, EndeavourOS, CachyOS, Manjaro | everything in the official repos (`pacman`) — where HALO is made and tested |
| Fedora | `dnf`, by command path; Hyprland 0.57 from a Hyprland COPR, Quickshell in Fedora 44+ (or its COPR), `awww` from source |
| openSUSE Tumbleweed | `zypper`, by command path; Quickshell from OBS `home:AvengeMedia:danklinux` |
| Debian, Ubuntu | no Hyprland 0.57 in their repos yet: it has to be built from source; the rest by `apt` |
| Void, Artix, Gentoo with OpenRC | not supported: HALO's shell and helpers are systemd user services |
| NixOS | the packages through your configuration; `install.sh` only copies files |

Only Arch has been tried; the rest follow from each distro's packages — reports are welcome.

Optional extras: `swh-plugins` (a limiter for the equaliser), `proton-vpn-gtk-app` (ghost mode),
`zen-browser-bin` from the AUR (the default browser; any browser works, Settings → Apps).

**2. Run the installer.** `./install.sh --dry-run` shows what it would do; `./install.sh` does it, asking a few
things on the way: whether to install missing packages (the only time it uses sudo) and which plugins you want —
all optional, numbers to switch them, Enter to go on; then what those plugins need, and only that:

```
    1 [ ] clicker     Autoclicker — clicks for you, only in the window you allow
    2 [x] clock       Clock — the big clock and the date on the desktop
    …
```

First it looks at the machine and only warns: the distro, the GPUs (NVIDIA without modesetting, nouveau),
laptop or desktop, a missing Hyprland entry for the login screen, another bar or notification daemon enabled
as a user service. Options: `--yes` (no questions: default plugins), `--deps` / `--deps=all` (install the
missing packages, the optional ones too), `--plugins=clock,repo` (or `default`, `all`, `none`), `--force`.
Everything it prints is also kept in `~/.local/state/halo/install.log`. What it changes in your home:

- the files of this repo, at the same paths (`~/.config/hypr`, `~/.config/quickshell/halo`,
  `~/.config/quickshell/halo/backends`, `~/.config/systemd/user`, a few app themes);
- anything it replaces, and an old `~/.config/hypr/hyprland.conf`, is moved first to `~/halo-backup-DATE/`;
- `halo` and `rice` in `~/.local/bin`, HALO's fonts in `~/.local/share/fonts/halo`;
- a list of what it installed in `~/.local/state/halo/` (for `halo update` and `halo uninstall`).

Outside your home: nothing, unless you run the optional root steps below yourself.

**3. Log in to Hyprland.** `halo.service` starts the shell. The first time, six short screens ask for your keyboard
layout, the main key (Super or Alt), dark or paper, your apps and your region — all keyboard, `Esc` skips;
`halo firstrun` opens them again. `halo status`, `halo logs` and `halo restart`
work from a terminal; `Super+Ctrl+Alt+R` restarts the shell if it ever gets stuck.

**4. Make it yours.** Everything is in Settings (`Super+I`):

- **Keys** — change any keybinding, or the main modifier (Super / Alt). The cheat sheet (`Super+H`) follows.
- **Display / Input** — keyboard layout (empty = your system's), light, colour, text size, lite mode.
- **Power** — idle times, power profile; battery and lid options appear on laptops only.
- **Region** — date format, first day of the week, °C / °F, weather city (empty = by IP).

Monitors and scale come from `~/.config/hypr/hosts/`: `default.lua` (every monitor at its preferred mode)
fits most machines; the OMEN file shows how to describe a laptop panel with its own refresh rates.
The agenda reads one `.ics` link per line from `~/.config/hypr/calendars.txt`.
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
| `.config/hypr/scripts/fan-root-setup.sh` | HP OMEN / Victus: fans at full speed in game mode, and when the CPU (≥ 90 °C) or GPU (≥ 83 °C) runs hot; if the CPU still stays ≥ 97 °C it is slowed to 75 % until it cools — the firmware's own fan curve ramps late under Linux |

**EndeavourOS and other Arch-based systems:** same packages, same steps. The boot step adapts: GRUB is themed
only where GRUB is used (systemd-boot has no themes), Plymouth's initramfs is rebuilt with `dracut-rebuild` /
`mkinitcpio`, and it tells you if the kernel line lacks `splash`.
**Desktops:** brightness keys dim the monitor itself over DDC/CI with `ddcutil` (Settings → Display →
Brightness: auto picks it when there is no laptop backlight). It needs the `i2c-dev` module once:
`echo i2c-dev | sudo tee /etc/modules-load.d/i2c-dev.conf && sudo modprobe i2c-dev`.
**GPUs:** NVIDIA, AMD and Intel all work; the system panel shows the NVIDIA or AMD card's load, temperature and
memory, and only "integrated" for Intel (it has no load counter without root). With an NVIDIA card as the only
GPU, `hyprland.lua` sets the variables Hyprland's wiki asks for (`LIBVA_DRIVER_NAME`, `__GLX_VENDOR_LIBRARY_NAME`,
`NVD_BACKEND`; `HALO_NO_NVIDIA_ENV=1` skips it); NVIDIA's driver needs `nvidia_drm.modeset=1`, the installer
says so if it's off. On a laptop or desktop with two GPUs, the shell loads only Mesa's EGL when every screen is on the
Intel / AMD GPU (it saves memory; `tools/qs-run.sh`). Screens on the NVIDIA card, or a crash right after start,
keep the normal setup. To force either way: `HALO_EGL=default` or `HALO_EGL=mesa` in `~/.config/environment.d/halo.conf`.
**Fingerprint:** with `fprintd` and a finger enrolled (`fprintd-enroll`), the lock also takes the fingerprint.

## Update

```sh
halo update --check   # is there anything new?
halo update           # pull the repo you installed from and install again
```

Files you never touched are replaced; a file you edited is moved to `~/halo-backup-DATE/` first (the summary
names each one), and files HALO no longer has are taken away. Your settings (`settings.json`), wallpapers and
calendars stay. What changed is in [`CHANGELOG.md`](CHANGELOG.md); `halo version` says which one you run.

## Uninstall

`halo uninstall` (or `./uninstall.sh` from the repo; `--dry-run` shows what it would do). It stops HALO's
services, removes every file the installer put in your home (files you edited and your `settings.json` are
kept in `~/halo-uninstalled-DATE/`), puts back what the installer had backed up, and prints the `--remove`
command for each root step you had run. Run it from a TTY or log out right after: the bar and lock stop with it.
Packages stay installed.

## Share a look

`halo theme export "Night Rose"` saves your mode, accent and wallpaper as one `night-rose.halotheme` file
(in Documents). Someone else runs `halo theme import FILE` (or an https link), then `halo theme apply night-rose`.
`halo theme list` shows the themes you have. An import is checked before anything is kept: only a theme.json
and one real image, nothing that runs.

## Plugins

The clock, now playing with synced lyrics, the commit grid, the bar's audio visualizer (with the music screen it
opens) and the repo viewer are plugins: installed by default, and Settings → Plugins switches each one off or
uninstalls it (Del) — gone means gone: no code loaded, no key bound, no settings left. HALO also ships an
autoclicker you can install from there. A plugin's settings show in that same tab while it's on.
What only a plugin uses is its own business: `cava` for the visualizer, `git` for the repo viewer and the commit
grid, write access to `/dev/uinput` for the autoclicker. The installer asks for them in its plugin step, for the
plugins you picked; Settings → Plugins, `halo plugin list` and `halo doctor` say when one is missing.

`halo plugin new "Load"` makes `~/.config/halo/plugins/load/` with a working bar module to start from
(`--desktop` for a desktop widget). A plugin is a folder with `plugin.json` and its QML: a bar module, a desktop
widget, a panel, an app of its own, keys, window rules, settings and what it needs (`needs`: commands with
their package, devices to write; `halo plugin` explains the format). It gets
HALO's colours, fonts and sizes through `halo`; only plugins that are on are loaded, inside the windows the
shell already has — `halo plugin cost` measures what yours add. A plugin is code: install only what you trust.

## When something breaks

- `halo doctor`: checks what HALO leans on (packages, the login entry, services, configs, themes, fonts, disk)
  and says how to fix what it finds. It also runs a minute after login and flashes in the island if something
  is broken.
- `halo problems`: what went wrong lately (panels that couldn't read their data, services that crashed,
  missing packages, the shell's warnings).
- `Super+Ctrl+Alt+R` restarts the shell; `halo safe on` keeps only the basic parts (wallpaper, bar,
  notifications, OSD, launcher) until `halo safe off`.
- `Super+Ctrl+Alt+L` replaces a lock screen that stopped answering with hyprlock.
- To report it: open an issue and paste `halo report` (versions, machine, status and problems; your user,
  host, home folder and network names are taken out — read it before you paste it).

## Not tested yet

HALO is used every day on one machine: an HP OMEN laptop, Intel CPU + NVIDIA GPU, one 2560×1600 screen.
It has also been installed on a clean Arch VM by following this README (`tools/vm-test.sh`: no battery,
backlight, lid, Bluetooth or NVIDIA, software rendering), and every push boots the shell on a headless display
in the CI (`tools/ci-boot.sh`). These are written for, but nobody has tried them on real hardware yet; reports
are very welcome:

- AMD CPUs and GPUs (temperatures, fan readings, the GPU in the system panel)
- several monitors, and desktops (brightness over DDC/CI)
- fingerprint unlock
- fan control on HP models other than the OMEN, and EndeavourOS / other Arch-based systems
- Fedora, openSUSE, Debian / Ubuntu (the installer knows their package managers, nobody has run HALO there yet),
  and a desktop whose only GPU is NVIDIA

## FAQ

**The wallpaper doesn't move.** On purpose, while you run on battery, while a window is open on that workspace,
or while something is fullscreen: it would redraw behind your windows 30 times a second for nothing.

**The screen goes dark / locks too soon (or never).** Settings → Power: idle times, on battery and on AC.

**I use Alt (or another layout) for my window manager keys.** Settings → Keys → main modifier: every bind and
every key hint on screen follow it. Any bind can be changed there too.

**An app opens in the wrong terminal / browser.** Settings → Apps. If the chosen app isn't installed, HALO
opens the first installed one it knows.

**Games run badly or the laptop gets hot.** Game mode (`Super+G`) turns off blur and animations; on a laptop
with two GPUs, start games on the dedicated one (Steam: `prime-run %command%` or
`__NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia %command%`) and cap their frame rate.

**The shell is gone.** `Super+Ctrl+Alt+R`, or `halo rescue` from a terminal (`Ctrl+Alt+F3` for a TTY).

## License

[MIT](LICENSE). The bundled fonts keep their own license, the SIL Open Font License (next to them in
`common/fonts/`); the interface sounds are synthesised by HALO itself (`tools/make-sounds.py`).

## Layout

The repo mirrors your home: every file lands at the same path under `~`.

```
.config/quickshell/halo/   the shell: shell.qml + one folder per part (bar, hub, launcher, lock …),
                           common/ (Theme and shared components), tools/, boot/, docs/
.config/hypr/              Hyprland (Lua), hypridle, scripts, sounds, the start page
.config/quickshell/halo/backends/    the backends the panels call (history: they once fed waybar)
.config/systemd/user/      halo.service and the helpers
```

The design system is documented in
[`docs/DESIGN.md`](.config/quickshell/halo/docs/DESIGN.md).
