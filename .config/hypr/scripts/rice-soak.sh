#!/usr/bin/env bash
# rice-soak.sh [HOURS] [--every MIN] — long-uptime test of the rice shell (2026-11-16).
# Every MIN minutes (default 5) it records the shell's memory, CPU, process count and part status, and
# compares what the shell believes (ipc rice health) with Hyprland (hyprctl). At the end, or with
# `rice soak --report`, it prints a summary: memory growth, average CPU, desyncs, failed parts.
# Runs in the background as a transient user unit (rice-soak), so closing the terminal doesn't stop it.
#   rice soak 48          start a 48 h run          rice soak --report   summary of the last run
#   rice soak --stop      stop it early             rice soak --run ...  (internal: the unit's command)
set -uo pipefail
STATE="$HOME/.local/state/rice/soak"
mkdir -p "$STATE"
LAST="$STATE/last"
CG=/sys/fs/cgroup/user.slice/user-$(id -u).slice/user@$(id -u).service/app.slice/rice.service

report() {
  local f="${1:-$(cat "$LAST" 2>/dev/null)}"
  [[ -f "$f" ]] || { echo "no soak run yet (rice soak HOURS)"; return 1; }
  # The run is cut into stretches between shell restarts (uptime goes down): a restart resets memory and
  # the CPU counter, so growth across one means nothing. Memory moves ±80 MB as panels load and unload,
  # so a leak is judged on the floor: the lowest sample of each hour of a stretch, first vs last hour,
  # only for stretches of 3 h or more. A part that isn't ok in the first 90 s after a start is the
  # restart itself, not a failure. CPU samples that span a restart (negative or from a new counter) are skipped.
  awk -F'\t' '
    function close_seg(   k, h, f0, f1, nh) {
      if (!sn) return
      h = (st1 - st0) / 3600
      if (h > longest) longest = h
      if (h >= 3) {
        nh = int(h); f0 = floor[seg, 0]; f1 = floor[seg, nh - 1]
        rate = (f1 - f0) / (nh - 1 > 0 ? nh - 1 : 1)
        if (!judged || rate > worst) worst = rate
        judged++
      }
      sn = 0
    }
    NR==1 { next }
    { n++; if (n==1) t0=$1; t1=$1; if ($2>mmax) mmax=$2; if (!mmin || ($2>0 && $2<mmin)) mmin=$2
      if (n > 1 && $5 < prevup) { close_seg(); restarts++ }
      if (!sn) { seg++; st0=$1 } st1=$1; sn++; prevup=$5
      hr = int(($1 - st0) / 3600); if (!((seg, hr) in floor) || $2 < floor[seg, hr]) floor[seg, hr] = $2
      if ($3 >= 0 && $5 > 300) { cpu+=$3; cn++ }
      if ($6!="ok") { if ($5 < 90) blip++; else { bad++; lastb=strftime("%H:%M", $1)" "$6 } }
      if ($7!="ok") { desync++; lastd=strftime("%H:%M", $1)" "$7 } }
    END {
      if (!n) { print "no samples yet"; exit }
      close_seg()
      printf "samples        %d over %.1f h, %d shell restart%s (longest stretch %.1f h)\n", n, (t1-t0)/3600, restarts, (restarts==1?"":"s"), longest
      printf "memory (PSS)   %d–%d MB\n", mmin, mmax
      if (judged) printf "memory floor   %+.1f MB/h (worst of %d stretch%s of 3 h+)\n", worst, judged, (judged==1?"":"es")
      else        printf "memory floor   not judged yet (needs 3 h without a shell restart)\n"
      printf "CPU average    %.2f%% of one core\n", (cn ? cpu/cn : 0)
      printf "failed parts   %d samples%s%s\n", bad, (bad ? " (last: " lastb ")" : ""), (blip ? sprintf(", %d during a restart (ignored)", blip) : "")
      printf "desyncs        %d samples%s\n", desync, (desync ? " (last: " lastd ")" : "")
      if (desync>0 || bad>0 || (judged && worst>5)) print "verdict        NEEDS A LOOK"
      else if (!judged) print "verdict        OK so far (memory not judged yet)"
      else print "verdict        OK"
    }' "$f"
  echo "log: $f"
}

case "${1:-}" in
  --report) report "${2:-}"; exit ;;
  --stop)   systemctl --user stop rice-soak.service 2>/dev/null && echo "stopped"; report; exit ;;
  --run)    shift ;;
  -h|--help) sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'; exit ;;
  *)
    hours="${1:-48}"; shift || true
    systemctl --user is-active --quiet rice-soak.service && { echo "a soak run is already going (rice soak --stop)"; exit 1; }
    systemd-run --user --quiet --unit=rice-soak --collect "$0" --run "$hours" "$@"
    echo "soak test started: ${hours} h in the background (rice soak --report at any time)"
    exit ;;
esac

hours="${1:-48}"; every=5
[[ "${2:-}" == --every ]] && every="${3:-5}"
log="$STATE/soak-$(date +%Y%m%d-%H%M).tsv"
echo "$log" > "$LAST"
printf 'epoch\tpss_mb\tcpu_pct\tprocs\tuptime_s\tparts\thypr\n' > "$log"
end=$(( $(date +%s) + hours * 3600 ))
prev_cpu=$(awk '/usage_usec/{print $2}' "$CG/cpu.stat" 2>/dev/null || echo 0); prev_t=$(date +%s)

while (( $(date +%s) < end )); do
  sleep $(( every * 60 ))
  now=$(date +%s)
  pid=$(systemctl --user show -p MainPID --value rice.service)
  pss=$(awk '/^Pss:/{s+=$2} END{print int(s/1024)}' "/proc/$pid/smaps_rollup" 2>/dev/null || echo 0)
  cpu_now=$(awk '/usage_usec/{print $2}' "$CG/cpu.stat" 2>/dev/null || echo 0)
  # a shell restart makes a new cgroup whose counter starts at 0: mark the sample -1 (the report skips it)
  cpu=$(awk -v a="$prev_cpu" -v b="$cpu_now" -v dt=$(( now - prev_t )) 'BEGIN{printf "%.2f", (dt > 0 && b >= a ? (b-a)/1e6/dt*100 : -1)}')
  prev_cpu=$cpu_now; prev_t=$now
  procs=$(wc -l < "$CG/cgroup.procs" 2>/dev/null || echo 0)
  up=$(( now - $(date -d "$(systemctl --user show -p ActiveEnterTimestamp --value rice.service)" +%s 2>/dev/null || echo "$now") ))
  st=$(timeout 5 quickshell ipc -c rice call rice status 2>/dev/null)
  parts=$(jq -r 'if (to_entries | all(.value == "ok" or .value == "off")) then "ok" else (to_entries | map(select(.value != "ok" and .value != "off") | .key) | join(",")) end' <<<"$st" 2>/dev/null || echo "no-ipc")
  # what the shell thinks vs Hyprland: focused workspace and its window count. A short settle: a
  # workspace switch in the same instant would look like a desync.
  h=$(timeout 5 quickshell ipc -c rice call rice health 2>/dev/null)
  a=$(hyprctl activeworkspace -j 2>/dev/null)
  sleep 1
  h2=$(timeout 5 quickshell ipc -c rice call rice health 2>/dev/null)
  a2=$(hyprctl activeworkspace -j 2>/dev/null)
  hypr=ok
  if [[ "$(jq -c '[.ws,.wins]' <<<"$h2" 2>/dev/null)" != "$(jq -c '[.id,.windows]' <<<"$a2" 2>/dev/null)" ]] &&
     [[ "$(jq -c '[.id,.windows]' <<<"$a" 2>/dev/null)" == "$(jq -c '[.id,.windows]' <<<"$a2" 2>/dev/null)" ]]; then
    hypr="shell=$(jq -c '[.ws,.wins]' <<<"$h2" 2>/dev/null)/hypr=$(jq -c '[.id,.windows]' <<<"$a2" 2>/dev/null)"
  fi
  [[ -z "$h2" ]] && hypr="no-ipc"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$now" "$pss" "$cpu" "$procs" "$up" "$parts" "$hypr" >> "$log"
done
report "$log" | notify-send -a "Rice shell" "Soak test finished" "$(cat)" 2>/dev/null || true
