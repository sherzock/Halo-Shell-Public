# shellcheck shell=bash disable=SC2034  # sourced: the variables are for the scripts that source it
# distro.sh — which Linux this is, its package manager and its GPUs (2026-12-03). Sourced, never run:
#   . "$HALO/tools/distro.sh"; halo_distro     → DISTRO_ID DISTRO_NAME DISTRO_FAMILY PM PM_INSTALL PM_UPGRADE
#                                                PM_YES (the manager's own "don't ask" flag, for install.sh --yes)
#   halo_pkg CMD ARCHPKG                       → the package (or install token) for CMD on this family:
#                                                "" = not in its repos, "-" = not needed here
#   halo_family_notes                          → where this family gets what its repos lack (lines)
#   halo_gpus                                  → "cardN VENDOR DRIVER" per GPU (VENDOR nvidia|amd|intel|virtual|other)
#   halo_updates                               → "N TOOL" pending updates (N = -1: this family has no way to count)
#   halo_pkg_count                             → installed packages
# HALO was made on Arch; everything here is so the installer, check-deps.sh, the doctor and the update count
# say the right thing elsewhere (Fedora, openSUSE, Debian / Ubuntu…) instead of printing pacman lines.
# HALO_OS_RELEASE=FILE pretends to be another distro (tests).

halo_distro() {
  local f=${HALO_OS_RELEASE:-/etc/os-release} ID="" ID_LIKE="" NAME="" PRETTY_NAME=""
  # shellcheck disable=SC1090
  [[ -r $f ]] && . "$f"
  DISTRO_ID=${ID:-linux} DISTRO_NAME=${PRETTY_NAME:-${NAME:-Linux}}
  case " $ID $ID_LIKE " in
    *" arch "*|*" archlinux "*|*" artix "*|*" endeavouros "*|*" manjaro "*|*" cachyos "*) DISTRO_FAMILY=arch ;;
    *" fedora "*|*" rhel "*|*" centos "*|*" nobara "*|*" ultramarine "*) DISTRO_FAMILY=fedora ;;
    *" opensuse"*|*" suse "*|*" sles "*) DISTRO_FAMILY=suse ;;
    *" debian "*|*" ubuntu "*|*" linuxmint "*|*" pop "*) DISTRO_FAMILY=debian ;;
    *" void "*) DISTRO_FAMILY=void ;;
    *" gentoo "*) DISTRO_FAMILY=gentoo ;;
    *" nixos "*) DISTRO_FAMILY=nixos ;;
    *" alpine "*) DISTRO_FAMILY=alpine ;;
    *) DISTRO_FAMILY=other ;;
  esac
  case $DISTRO_FAMILY in arch) PM_YES=--noconfirm ;; suse) PM_YES=--no-confirm ;; fedora|debian|void) PM_YES=-y ;; *) PM_YES="" ;; esac
  case $DISTRO_FAMILY in
    arch)   PM=pacman;      PM_INSTALL="sudo pacman -S --needed"; PM_UPGRADE="sudo pacman -Syu" ;;
    fedora) PM=dnf;         PM_INSTALL="sudo dnf install --skip-unavailable";      PM_UPGRADE="sudo dnf upgrade --refresh" ;;
    suse)   PM=zypper;      PM_INSTALL="sudo zypper install"
            if [[ $ID == *tumbleweed* || $ID == *slowroll* ]]; then PM_UPGRADE="sudo zypper dup"; else PM_UPGRADE="sudo zypper update"; fi ;;
    debian) PM=apt;         PM_INSTALL="sudo apt install";        PM_UPGRADE="sudo apt update && sudo apt upgrade" ;;
    void)   PM=xbps;        PM_INSTALL="sudo xbps-install -S";    PM_UPGRADE="sudo xbps-install -Su" ;;
    gentoo) PM=emerge;      PM_INSTALL="sudo emerge -av";         PM_UPGRADE="sudo emerge -avuDN @world" ;;
    alpine) PM=apk;         PM_INSTALL="doas apk add";            PM_UPGRADE="doas apk upgrade" ;;
    *)      PM="";          PM_INSTALL="";                        PM_UPGRADE="" ;;
  esac
  # Arch's pacman is also there for its forks; an Arch box with a dnf binary lying around stays Arch
  [[ -n $PM ]] && ! command -v "$PM" >/dev/null 2>&1 && [[ -z ${HALO_OS_RELEASE:-} ]] && { PM=""; PM_INSTALL=""; PM_UPGRADE=""; }
  return 0
}

# Debian / Ubuntu names that differ from Arch's ("" = not packaged there, "-" = not needed there)
declare -gA HALO_PKG_DEBIAN=(
  [python]=python3 [pipewire-audio]=pipewire-bin [libpulse]=pulseaudio-utils [libnotify]=libnotify-bin
  [awww]="" [python-gobject]=python3-gi [networkmanager]=network-manager [bluez-utils]=bluez
  [tesseract]=tesseract-ocr [gpu-screen-recorder]="" [pacman-contrib]=- [satty]=""
)
# Fedora and openSUSE resolve a command's path to its package (dnf / zypper install /usr/bin/X), so commands go
# by path there and nobody has to guess a name; these are the ones that aren't commands
declare -gA HALO_PKG_RPM=( [awww]="" [gpu-screen-recorder]="" [python-gobject]=python3-gobject [hyprpolkitagent]=hyprpolkitagent [pacman-contrib]=- )
declare -gA HALO_PKG_VOID=(
  [hyprland]=hyprland [python]=python3 [pipewire-audio]=pipewire [libpulse]=pulseaudio-utils [python-gobject]=python3-gobject
  [networkmanager]=NetworkManager [bluez-utils]=bluez [imagemagick]=ImageMagick [pacman-contrib]=- [tesseract]=tesseract-ocr
)

halo_pkg() {   # halo_pkg CMD ARCHPKG
  local cmd=$1 pkg=$2
  case $DISTRO_FAMILY in
    arch) echo "$pkg" ;;
    fedora|suse)
      if [[ -v HALO_PKG_RPM[$pkg] ]]; then echo "${HALO_PKG_RPM[$pkg]}"
      elif [[ $cmd == /* ]]; then echo "$pkg"
      else echo "/usr/bin/$cmd"; fi ;;
    debian) if [[ -v HALO_PKG_DEBIAN[$pkg] ]]; then echo "${HALO_PKG_DEBIAN[$pkg]}"; else echo "$pkg"; fi ;;
    void)   if [[ -v HALO_PKG_VOID[$pkg] ]]; then echo "${HALO_PKG_VOID[$pkg]}"; else echo "$pkg"; fi ;;
    *)      [[ $pkg == pacman-contrib ]] && echo - || echo "$pkg" ;;
  esac
}

halo_family_notes() {
  case $DISTRO_FAMILY in
    arch) ;;
    fedora)
      echo "Hyprland 0.57+, hypridle, hyprlock, hyprsunset, hyprpolkitagent: from a Hyprland COPR when Fedora's own is older"
      echo "  (sudo dnf copr enable nett00n/hyprland — or solopasha/hyprland)"
      echo "Quickshell: Fedora 44+ has it; older: sudo dnf copr enable errornointernet/quickshell"
      echo "awww (the wallpaper daemon, formerly swww): build it from its source (cargo build --release)"
      echo "ffmpeg: Fedora's ffmpeg-free is enough" ;;
    suse)
      echo "Quickshell: the OBS repo home:AvengeMedia:danklinux"
      echo "Hyprland 0.57+: Tumbleweed's own once it is there (zypper info hyprland); Leap is too old"
      echo "awww (the wallpaper daemon, formerly swww): build it from its source (cargo build --release)" ;;
    debian)
      echo "Debian / Ubuntu don't ship Hyprland 0.57 (the first with a Lua config) yet: build it from source"
      echo "  (wiki.hypr.land → Installation) or use Arch / Fedora; HALO can't run on an older Hyprland"
      echo "Quickshell: Debian testing / unstable; Ubuntu: the PPA avengemedia/danklinux"
      echo "awww, satty, gpu-screen-recorder: build them from source (or skip them: one feature each)" ;;
    void)
      echo "Void has no systemd: HALO's shell and helpers are systemd user services, so it can't run there as it is" ;;
    nixos)
      echo "NixOS: add the packages to your configuration (or home-manager); install.sh only copies files" ;;
    *)
      echo "Package names above are Arch's; yours may differ. HALO was tested on Arch only." ;;
  esac
}

halo_gpus() {
  local c v d
  for c in /sys/class/drm/card[0-9]*; do
    [[ $c == *-* || ! -e $c/device/vendor ]] && continue
    case "$(cat "$c/device/vendor" 2>/dev/null)" in
      0x10de) v=nvidia ;; 0x1002) v=amd ;; 0x8086) v=intel ;;
      0x1af4|0x1234|0x15ad|0x80ee|0x1b36) v=virtual ;; *) v=other ;;
    esac
    d=$(basename "$(readlink "$c/device/driver" 2>/dev/null)" 2>/dev/null)
    echo "${c##*/} $v ${d:-none}"
  done
}

halo_updates() {
  local n
  case $PM in
    pacman) command -v checkupdates >/dev/null || { echo "-1 pacman"; return; }
            n=$(checkupdates 2>/dev/null | wc -l); echo "$n pacman" ;;
    dnf)    n=$(dnf -q check-update --refresh 2>/dev/null | grep -cE '^[[:alnum:]_.+-]+\.[[:alnum:]_]+[[:space:]]'); echo "$n dnf" ;;
    zypper) n=$(zypper -q --non-interactive list-updates 2>/dev/null | grep -c '^v '); echo "$n zypper" ;;
    apt)    n=$(apt list --upgradable 2>/dev/null | grep -c '/'); echo "$n apt" ;;
    xbps)   n=$(xbps-install -Mnu 2>/dev/null | wc -l); echo "$n xbps" ;;
    *)      echo "-1 ${PM:-none}" ;;
  esac
}

halo_pkg_count() {
  case $PM in
    pacman) pacman -Qq 2>/dev/null | wc -l ;;
    dnf|zypper) rpm -qa 2>/dev/null | wc -l ;;
    apt)    dpkg-query -f '.\n' -W 2>/dev/null | wc -l ;;
    xbps)   xbps-query -l 2>/dev/null | wc -l ;;
    *)      echo 0 ;;
  esac
}
