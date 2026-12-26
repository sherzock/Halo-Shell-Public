#!/usr/bin/env bash
# gaming-root-setup.sh (2026-12-24): what CachyOS sets up for games, on this Arch. Run it yourself, once:
#     sudo ~/.config/hypr/system/gaming/gaming-root-setup.sh            install (then reboot)
#     sudo ~/.config/hypr/system/gaming/gaming-root-setup.sh --remove   take everything out again
#     ... --nvidia-fast-alloc   also NVreg_InitializeSystemMemoryAllocations=0 (CachyOS's; see below)
# Installs (each file explains itself): /etc/sysctl.d/70-halo-gaming.conf, /etc/tmpfiles.d/halo-thp.conf,
# /etc/systemd/zram-generator.conf (the old one kept as .bak), /etc/udev/rules.d/61-halo-writeback-limits.rules.
# --nvidia-fast-alloc: the NVIDIA driver skips zeroing system memory before handing it to the GPU — a bit
# faster allocations, but memory of another process could be read by GPU work: a security trade-off, off by default.
set -euo pipefail
[[ $EUID -eq 0 ]] || { echo "run it with sudo" >&2; exit 1; }
U=${SUDO_USER:-}; [[ -n $U && $U != root ]] || { echo "run it with sudo from your user" >&2; exit 1; }
D="$(dirname "$(readlink -f "$0")")"
Z=/etc/systemd/zram-generator.conf
if [[ ${1:-} == --remove ]]; then
  rm -f /etc/systemd/system/powertop.service.d/halo-gaming.conf; systemctl daemon-reload
  rm -f /etc/sysctl.d/70-halo-gaming.conf /etc/tmpfiles.d/halo-thp.conf /etc/udev/rules.d/61-halo-writeback-limits.rules /etc/modprobe.d/halo-nvidia-fast.conf
  if [[ -f $Z.halo-bak ]]; then mv "$Z.halo-bak" "$Z"; elif [[ -f $Z.halo-none ]]; then rm -f "$Z" "$Z.halo-none"; fi   # none before: ours goes
  sysctl --system >/dev/null; udevadm control --reload-rules
  echo "removed; reboot to get the old zram and kernel values back"; exit 0
fi
install -m 644 "$D/70-halo-gaming.conf" /etc/sysctl.d/70-halo-gaming.conf
install -m 644 "$D/thp.conf" /etc/tmpfiles.d/halo-thp.conf
if [[ ! -f $Z.halo-bak && ! -f $Z.halo-none ]]; then [[ -f $Z ]] && cp -a "$Z" "$Z.halo-bak" || touch "$Z.halo-none"; fi
install -m 644 "$D/zram-generator.conf" "$Z"
install -m 644 "$D/61-halo-writeback-limits.rules" /etc/udev/rules.d/61-halo-writeback-limits.rules
if [[ ${1:-} == --nvidia-fast-alloc ]]; then
  echo "options nvidia NVreg_InitializeSystemMemoryAllocations=0   # gaming-root-setup.sh --nvidia-fast-alloc" > /etc/modprobe.d/halo-nvidia-fast.conf
  echo "nvidia: fast allocations on (needs the initramfs rebuilt: mkinitcpio -P, then a reboot)"
fi
# powertop --auto-tune (powertop.service) sets vm.dirty_ratio to 50 after systemd-sysctl has run (seen
# 2026-12-24): ours again right after it. Re-running this script is enough to add it.
if systemctl cat powertop.service >/dev/null 2>&1; then
  mkdir -p /etc/systemd/system/powertop.service.d
  printf '# gaming-root-setup.sh (2026-12-24): powertop sets vm.dirty_ratio 50; HALO gaming values again after it\n[Service]\nExecStartPost=/usr/bin/sysctl -q -p /etc/sysctl.d/70-halo-gaming.conf\n' \
    > /etc/systemd/system/powertop.service.d/halo-gaming.conf
  systemctl daemon-reload
fi
sysctl --system >/dev/null
systemd-tmpfiles --create /etc/tmpfiles.d/halo-thp.conf
udevadm control --reload-rules && udevadm trigger --subsystem-match=block
echo "installed. The kernel values and huge pages apply now; the bigger zram after a reboot."
echo "check: sysctl vm.swappiness kernel.split_lock_mitigate; cat /sys/kernel/mm/transparent_hugepage/defrag"
