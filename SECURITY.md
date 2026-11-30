# Security

HALO runs as your user. `install.sh`, `try.sh`, `uninstall.sh` and the shell never use sudo. Only the
**optional root steps** (README → Optional root steps), which you run yourself, put anything outside your home.
Each one installs a small helper in `/usr/local/bin`, owned by root, plus a sudoers rule that lets your user run
**that one file** without a password, so panels can use it. They copy the script when you run the step: editing
the one in `~/.config` later changes nothing until you run the step again.

| Helper (installed by) | What your user can make it do | What it checks |
|---|---|---|
| `halo-fan` (`fan-root-setup.sh`) | HP fans to full speed / back to auto; every CPU's top frequency to 75 % / 100 % | fixed values only, nothing from you is written |
| `hypr-usb-guard` (`usb-guard-root-setup.sh`) | while locked, take the driver from new external USB devices; authorise one again | device ids must be real USB devices in `/sys` |
| `hypr-privacy-helper` (`privacy-root-setup.sh`) | DNS shield on/off, allow-list a domain, install a blocklist, random hostname, unplug the webcam | domains by pattern; the blocklist file must be owned by you (read through one open file) |
| `halo-boot-root.sh` (`boot/install-root.sh`) | install the GRUB, Plymouth and SDDM themes built in `~/.cache/halo/boot` | files read as you, fixed names only; SDDM's `Main.qml` must match the checksum taken when you ran the step, `theme.conf` only known lines |

**Limits, plainly:**

- A program that already runs as your user can call these helpers too, with the same limits. It can make the
  fans loud, turn the DNS shield off or allow a USB device. It cannot run commands as root or read root's
  files through them.
- The USB guard knows a device by vendor, product and serial number. A device built to copy those of one you
  trust passes.
- GRUB and Plymouth themes are images, fonts and a theme / script file read by root at boot. They can't run
  commands, but they go through GRUB's and Plymouth's parsers, so keep those packages updated.
- Updating HALO doesn't update the helpers. After an update that changes one of these scripts, run its
  step again; `boot/install-root.sh` also re-pins the login screen.

To take a helper out: run its step with `--remove` (`uninstall.sh` lists the ones you installed).

## Reporting a vulnerability

Please don't open a public issue. Use GitHub's **Report a vulnerability** button (Security tab) on this
repository, with what you found and how to reproduce it.
