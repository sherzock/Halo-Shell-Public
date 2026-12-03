#!/usr/bin/env bash
# vm-test.sh — HALO installed on a clean Arch, the way the README says, in a throwaway VM (2026-11-30).
# Needs qemu (qemu-system-x86_64 + KVM), no sudo on this machine. Everything lives in ~/.cache/halo-vm.
#
#   tools/vm-test.sh [--repo DIR] [--keep]   install + log in + report; DIR = a public-repo checkout
#                                            (default: tools/publish.sh builds one from ~/halo into the cache)
#   tools/vm-test.sh --shell                 ssh into the VM left by --keep
#   tools/vm-test.sh --stop                  stop it
#
# The VM: Arch's official "basic" cloud image (user arch / arch, verified by its SHA256), a fresh overlay each
# run, 4 cores, 6 GB, user networking, no window. GPU: virtio + virgl on this machine's GPU when qemu has it;
# else a plain framebuffer the guest kernel has no driver for, so Hyprland runs on a virtual headless output,
# software-rendered (the shell runs the same; only screen captures get no frame). It is a "desktop": no battery, no backlight, no lid, no NVIDIA, no HP fans — the machine HALO was
# never made on. Steps inside, as a new user would: pacman -Syu, the packages check-deps.sh asks for,
# ./install.sh, then log in to Hyprland on tty1 (autologin: the VM's stand-in for a login screen).
# Out, in ~/.cache/halo-vm/out/: status.json (every part), report.txt (halo report), journal.txt (the shell's
# warnings), configerrors.txt, ci-boot.txt (tools/ci-boot.sh, the CI's headless check), screen.png (what the
# first login looks like: the onboarding).
set -euo pipefail
VM="${XDG_CACHE_HOME:-$HOME/.cache}/halo-vm"
# an Arch mirror for the image and for pacman inside (the geo redirector can be slow): HALO_VM_MIRROR=URL
MIRROR="${HALO_VM_MIRROR:-https://ftp.fau.de/archlinux}"
IMG_URL="$MIRROR/images/latest/Arch-Linux-x86_64-basic.qcow2"
BASE="$VM/Arch-Linux-x86_64-basic.qcow2" DISK="$VM/run.qcow2" KEY="$VM/key" OUT="$VM/out"
PORT=2222
SSH=(ssh -q -i "$KEY" -p "$PORT" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5
     -o BatchMode=yes arch@127.0.0.1)
die() { echo "vm-test: $*" >&2; exit 1; }
say() { printf '\n== %s\n' "$*"; }
vm() { "${SSH[@]}" "$@"; }
running() { [[ -f $VM/qemu.pid ]] && kill -0 "$(cat "$VM/qemu.pid")" 2>/dev/null; }

case "${1:-}" in
  --shell) running || die "no VM running (run with --keep)"; exec "${SSH[@]/BatchMode=yes/BatchMode=no}" -t ;;
  --stop)  running && kill "$(cat "$VM/qemu.pid")"; rm -f "$VM/qemu.pid"; exit 0 ;;
esac
REPO="" KEEP=0
while (($#)); do
  case "$1" in
    --repo) REPO="$(readlink -f "$2")"; shift ;;
    --keep) KEEP=1 ;;
    -h|--help) sed -n '2,18p' "$0"; exit 0 ;;
    *) die "unknown option $1" ;;
  esac; shift
done
command -v qemu-system-x86_64 >/dev/null || die "qemu-system-x86_64 is not installed"
[[ -r /dev/kvm && -w /dev/kvm ]] || die "no access to /dev/kvm"
running && die "a VM is already running (tools/vm-test.sh --stop)"
mkdir -p "$VM" "$OUT"; rm -f "$OUT"/*

say "image"
if [[ ! -f $BASE ]]; then
  curl -fL "$([[ -t 2 ]] && echo --progress-bar || echo -sS)" -o "$BASE.part" "$IMG_URL"
  want="$(curl -fsL "$IMG_URL.SHA256" | cut -d' ' -f1)"
  [[ "$(sha256sum "$BASE.part" | cut -d' ' -f1)" == "$want" ]] || { rm -f "$BASE.part"; die "image checksum mismatch"; }
  mv "$BASE.part" "$BASE"
fi
qemu-img create -q -f qcow2 -b "$BASE" -F qcow2 "$DISK" 40G
[[ -f $KEY ]] || ssh-keygen -q -t ed25519 -N "" -C halo-vm -f "$KEY"

say "repo"
if [[ -z $REPO ]]; then
  REPO="$VM/public"
  rm -rf "$REPO"; mkdir -p "$REPO"; git -C "$REPO" init -q
  git -C "$REPO" config user.name "HALO test"; git -C "$REPO" config user.email "test@example.invalid"
  "$HOME/.config/quickshell/halo/tools/publish.sh" "$REPO" --no-try --no-check >/dev/null || die "publish.sh failed"
fi
git -C "$REPO" bundle create -q "$VM/halo.bundle" HEAD 2>/dev/null || git -C "$REPO" bundle create "$VM/halo.bundle" HEAD
echo "  $(git -C "$REPO" log --oneline -1)"

say "boot"
# a GPU: virgl rendered on this machine's GPU when qemu has it (qemu-hw-display-virtio-vga-gl, qemu-ui-egl-headless),
# else a plain framebuffer (bochs) where Mesa draws in software (llvmpipe): slower, but the same code paths
if qemu-system-x86_64 -display help 2>/dev/null | grep -q egl-headless && qemu-system-x86_64 -device help 2>/dev/null | grep -q virtio-vga-gl; then
  gpu=(-device virtio-vga-gl -display egl-headless); echo "  GPU: virtio + virgl"
else
  gpu=(-device bochs-display -display none); echo "  GPU: bochs framebuffer, software rendering (install qemu-hw-display-virtio-vga-gl and qemu-ui-egl-headless for virgl)"
fi
qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 6G -name halo-vm \
  -drive file="$DISK",if=virtio,discard=unmap "${gpu[@]}" \
  -nic user,model=virtio-net-pci,hostfwd=tcp:127.0.0.1:$PORT-:22 \
  -device virtio-keyboard-pci -device virtio-tablet-pci -audiodev none,id=a -device intel-hda -device hda-output,audiodev=a \
  -qmp unix:"$VM/qmp.sock",server=on,wait=off -serial file:"$VM/serial.log" \
  -daemonize -pidfile "$VM/qemu.pid"
trap '((KEEP)) || { running && kill "$(cat "$VM/qemu.pid")"; rm -f "$VM/qemu.pid"; }' EXIT
# the first login: the image's password (arch), through SSH_ASKPASS, only to put our key in
ask="$VM/askpass"; printf '#!/bin/sh\necho arch\n' > "$ask"; chmod 700 "$ask"
for _ in $(seq 1 90); do
  SSH_ASKPASS="$ask" SSH_ASKPASS_REQUIRE=force DISPLAY=none setsid -w ssh -q -p "$PORT" -o StrictHostKeyChecking=no \
    -o UserKnownHostsFile=/dev/null -o ConnectTimeout=3 -o PreferredAuthentications=password arch@127.0.0.1 \
    "mkdir -p ~/.ssh && cat > ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys" < "$KEY.pub" 2>/dev/null && break
  sleep 2
done
vm true || die "no ssh into the VM (see $VM/serial.log)"
echo "  up"

say "packages (as the README: pacman -Syu, then what check-deps.sh asks for)"
echo "Server = $MIRROR/\$repo/os/\$arch" | vm 'sudo tee /etc/pacman.d/mirrorlist >/dev/null'
vm 'sudo pacman-key --init >/dev/null 2>&1; sudo pacman-key --populate archlinux >/dev/null 2>&1
    sudo pacman -Syu --noconfirm --needed git >/dev/null' || die "pacman -Syu failed"
cat "$VM/halo.bundle" | vm 'cat > /tmp/halo.bundle && rm -rf ~/halo-src && git clone -q /tmp/halo.bundle ~/halo-src'
line="$(vm 'cd ~/halo-src && .config/quickshell/halo/tools/check-deps.sh --pacman' | grep -E '^sudo pacman' | head -1 || true)"
echo "  ${line:-nothing missing}"
if [[ -n $line ]]; then vm "$line --noconfirm >/dev/null" || die "installing the packages failed: $line"; fi
vm 'cd ~/halo-src && .config/quickshell/halo/tools/check-deps.sh --pacman' > "$OUT/deps.txt" 2>&1 || true

say "install.sh"
# --deps: what the default plugins need (cava, git) — install.sh asks for it in its plugin step
vm 'cd ~/halo-src && ./install.sh --yes --deps' > "$OUT/install.txt" 2>&1 || { tail -20 "$OUT/install.txt"; die "install.sh failed"; }
grep -E 'new,|backed up|Done' "$OUT/install.txt" | sed 's/^/  /'

say "ci-boot.sh (the CI's check: headless, before any login)"
vm 'sudo pacman -S --needed --noconfirm sway >/dev/null && timeout 300 ~/.config/quickshell/halo/tools/ci-boot.sh' > "$OUT/ci-boot.txt" 2>&1 || true
sed 's/^/  /' "$OUT/ci-boot.txt"

say "log in to Hyprland (tty1 autologin)"
printf '[Service]\nExecStart=\nExecStart=-/sbin/agetty -o "-p -f -- \\\\u" --noclear --autologin arch %%I $TERM\n' \
  | vm 'sudo mkdir -p /etc/systemd/system/getty@tty1.service.d && sudo tee /etc/systemd/system/getty@tty1.service.d/autologin.conf >/dev/null'
printf '[[ -z $WAYLAND_DISPLAY && $(tty) == /dev/tty1 ]] && exec start-hyprland > ~/.hyprland.log 2>&1\n' | vm 'cat >> ~/.bash_profile'
vm 'sudo systemctl daemon-reload && sudo systemctl restart getty@tty1'
RUN='export XDG_RUNTIME_DIR=/run/user/1000 WAYLAND_DISPLAY=wayland-1 LANG=C.UTF-8; export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t $XDG_RUNTIME_DIR/hypr 2>/dev/null | head -1)'
ok=0
for _ in $(seq 1 60); do
  vm "$RUN; timeout 10 quickshell ipc -c halo call halo status 2>/dev/null | grep '^{'" > "$OUT/status.json" 2>/dev/null \
    && [[ -s $OUT/status.json ]] && { ok=1; break; }
  sleep 3
done
((ok)) || { vm 'tail -40 ~/.hyprland.log' > "$OUT/hyprland.log" 2>&1; die "the shell never answered (out/hyprland.log)"; }
sleep 12   # the welcome / onboarding opens a few seconds after the bar

say "results"
# every call has a deadline (2026-11-30: a hung grim and a hung bluetoothctl each stopped a run here)
vm "$RUN; timeout 10 grim /tmp/screen.png && cat /tmp/screen.png" > "$OUT/screen.png" 2>/dev/null || true
if [[ ! -s $OUT/screen.png ]]; then   # no frame from the compositor: qemu's own picture of the screen
  rm -f "$OUT/screen.png"
  python3 - "$VM/qmp.sock" "$OUT/screen.png" <<'PY' || true
import json, socket, sys
s = socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); f = s.makefile("rw"); f.readline()
for c, a in (("qmp_capabilities", None), ("screendump", {"filename": sys.argv[2], "format": "png"})):
    f.write(json.dumps({"execute": c, **({"arguments": a} if a else {})}) + "\n"); f.flush()
    while "return" not in (r := json.loads(f.readline())) and "error" not in r: pass
PY
fi
vm "$RUN; timeout 10 hyprctl configerrors" > "$OUT/configerrors.txt" 2>&1 || true
vm "$RUN; journalctl --user -u halo.service -b --no-pager -o cat | grep -iE 'warn|error|TypeError|ReferenceError' | grep -v 'qt.qpa' | sort | uniq -c | sort -rn" > "$OUT/journal.txt" 2>&1 || true
vm "$RUN; systemctl --user --failed --no-legend" > "$OUT/failed.txt" 2>&1 || true
vm "$RUN; timeout 60 ~/.local/bin/halo report" > "$OUT/report.txt" 2>&1 || echo "  (halo report did not finish in 60 s)"
echo "  parts:    $(jq -r 'to_entries | map(select(.value == "failed") | .key) | if length == 0 then "none failed" else "FAILED: " + join(", ") end' "$OUT/status.json")"
echo "  config:   $(grep -c . "$OUT/configerrors.txt" || true) line(s) of Hyprland config errors"
echo "  services: $(grep -c . "$OUT/failed.txt" || true) failed"
echo "  journal:  $(awk '{s+=$1} END {print s+0}' "$OUT/journal.txt") warning(s), $(grep -c . "$OUT/journal.txt" || true) kind(s)"
echo "  files:    ${OUT/#$HOME/\~}/ (status.json report.txt journal.txt failed.txt configerrors.txt screen.png)"
((KEEP)) && echo "  the VM keeps running: tools/vm-test.sh --shell / --stop"
true
