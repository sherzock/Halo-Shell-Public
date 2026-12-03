#!/usr/bin/env bash
# mem-probe.sh — how much memory the shell takes, measured the same way each time (2026-12-03).
# The shell runs on a private headless display (sway, like tools/ci-boot.sh) with its own runtime dir and
# session bus, so the shell you use is never touched. Needs sway.
#   mem-probe.sh                      one run: idle, then after opening every panel once
#   mem-probe.sh --parts              one run per part left out (HALO_SKIP): what each part costs
#   mem-probe.sh --env 'K=V K2=V2'    one run with extra environment (allocator, renderer… experiments)
#   mem-probe.sh --label NAME         name the line
# Prints: label · PSS total · PSS anonymous · RSS · threads (MB, after the shell settled)
# Use the VM (tools/vm-test.sh --keep) or a machine without a session on it; numbers vary ±3 MB between runs.
# Like halo.service, without transparent huge pages; the desktop shows (HALO_FORCE_DESKTOP), as on an empty workspace.
set -uo pipefail
mode=one extra="" label=""
while (($#)); do
  case "$1" in
    --parts) mode=parts ;;
    --env) extra="$2"; shift ;;
    --label) label="$2"; shift ;;
    *) sed -n '2,11p' "$0"; exit 2 ;;
  esac; shift
done
command -v sway >/dev/null || { echo "mem-probe: needs sway (a headless display)" >&2; exit 2; }

probe() {   # probe LABEL SKIP OPEN(0|1) [ENV…]
  local lab=$1 skip=$2 open=$3; shift 3
  local R; R="$(mktemp -d /tmp/halo-mem.XXXX)"; chmod 700 "$R"
  # like halo.service: no transparent huge pages (qs-run.sh), unless --env sets another HALO_QS_WRAP
  printf '%s\n' '#!/usr/bin/env python3' 'import ctypes, os, sys' 'ctypes.CDLL(None).prctl(41, 1, 0, 0, 0)' \
    'os.execvp(sys.argv[1], sys.argv[1:])' > "$R/thp-off"; chmod +x "$R/thp-off"
  env -u WAYLAND_DISPLAY -u HYPRLAND_INSTANCE_SIGNATURE -u DISPLAY -u DBUS_SESSION_BUS_ADDRESS \
      XDG_RUNTIME_DIR="$R" HALO_SKIP="$skip" HALO_QS_WRAP="$R/thp-off" HALO_FORCE_DESKTOP=1 LANG="${LANG:-C.UTF-8}" "$@" \
      dbus-run-session -- bash -c '
    printf "output HEADLESS-1 resolution 1920x1080\n" > "$XDG_RUNTIME_DIR/sway.conf"
    WLR_BACKENDS=headless WLR_RENDERER=pixman WLR_LIBINPUT_NO_DEVICES=1 sway -c "$XDG_RUNTIME_DIR/sway.conf" >/dev/null 2>&1 & sw=$!
    for _ in $(seq 50); do [[ -S $XDG_RUNTIME_DIR/wayland-1 ]] && break; sleep 0.2; done
    export WAYLAND_DISPLAY=wayland-1
    ${HALO_QS_WRAP:-} quickshell -c halo >/dev/null 2>&1 & q=$!
    for _ in $(seq 60); do quickshell ipc -c halo call halo status 2>/dev/null | grep -q "^{" && break; sleep 0.5; done
    sleep 8
    if [[ '"$open"' == 1 ]]; then
      c() { quickshell ipc -c halo call "$@" >/dev/null 2>&1; sleep 0.8; }
      c onboard close; c welcome close
      c launcher open apps; c launcher close; for t in today control system wifi bt sound; do c hub goto $t; done; c hub close
      for p in keys themes power privacy overview; do c $p toggle x; c $p close; done
      c plugin toggle visualizer x; c plugin close visualizer
      c settings open 1; c settings close; c notif toggleCenter; c notif closeCenter
      sleep 6
    fi
    awk "/^Pss:/{p=\$2} /^Pss_Anon:/{a=\$2} /^Rss:/{r=\$2} END{printf \"%d %d %d\", p/1024, a/1024, r/1024}" /proc/$q/smaps_rollup
    echo " $(ls /proc/$q/task | wc -l)"
    kill $q; wait $q 2>/dev/null; kill $sw; wait $sw 2>/dev/null' 2>/dev/null | {
      read -r pss anon rss thr
      printf '%-28s PSS %4s MB · anon %4s MB · RSS %4s MB · %s threads\n' "$lab" "${pss:-?}" "${anon:-?}" "${rss:-?}" "${thr:-?}"
    }
  rm -rf "$R"
}

# the environment of the line (--env 'K=V …')
read -r -a envs <<<"$extra"
if [[ $mode == parts ]]; then
  probe "all parts" "" 0 "${envs[@]}"
  for p in wallpaper bar notifications osd launcher hub desktop shelf power privacy plugins overview switcher; do
    probe "without $p" "$p" 0 "${envs[@]}"
  done
else
  probe "${label:-idle}" "" 0 "${envs[@]}"
  probe "${label:-after every panel}${label:+ · panels}" "" 1 "${envs[@]}"
fi
