#!/bin/bash
# Zeal Benchmark for Linux (Wine + gamescope). Same demo, same measured stretch as the Windows tool.
#   linux/run-benchmark.sh <game folder> [runs=3] [seconds=60]
# WINEPREFIX is used as set in your environment. The game always draws through Vulkan on Linux, so
# the modes here are stock DXVK, DXVK with the Cordite settings, and Vulkan as Zeal ships it.
# Two more runs at the end sample where the time goes. Everything is packed into one file to send
# (ZEALBENCH_NODETAILS=1 skips that).
set -u
game=${1:?usage: run-benchmark.sh <game folder> [runs] [seconds]}; runs=${2:-3}; secs=${3:-60}; delay=20; res=${ZEALBENCH_RES:-1920x1080}
here=$(cd "$(dirname "$0")/.." && pwd); out="$here/results"; stamp=$(date +%Y%m%d-%H%M%S)
data="$out/details-$stamp"; details=1; [ -n "${ZEALBENCH_NODETAILS:-}" ] && details=0
# Text from the game goes into the details without your user name or home folder in it.
scrub() { sed -e "s|$HOME|~|g" -e "s|${USER:-nobody-here}|~|g"; }
keeprun() { [ $details = 1 ] || return 0; local to="$data/$1"; mkdir -p "$to"
  [ -f "$game/userraw/zeal_profile.txt" ] && scrub <"$game/userraw/zeal_profile.txt" >"$to/profile.txt"
  [ -f "$game/userraw/console_mp.log" ] && grep -a -E '\[ZEAL\]|ERROR|Error:|failed' "$game/userraw/console_mp.log" | grep -a -v -i -E 'password|token|guid|xuid|\] bg |texture|Animated camo|Menus:' | head -300 | scrub >"$to/client-log.txt"
  for f in "$game"/*_d3d9.log; do [ -f "$f" ] && scrub <"$f" >"$to/$(basename "$f")"; done; return 0; }
launch() { ( cd "$game" && exec gamescope --backend "${ZEALBENCH_BACKEND:-wayland}" -W "${res%x*}" -H "${res#*x}" -w "${res%x*}" -h "${res#*x}" -r 1000 -- \
      wine iw4x.exe -nosteam +set intro 0 +set logfile 2 +set r_mode "$res" +set r_fullscreen 0 +set r_noborder 1 +set com_maxfps 0 +set r_vsync 0 +set zeal_stutter 0 \
      +zeal_bench_demo zealbench "$@" ) >"$out/last-run.log" 2>&1 & }
closegame() { wineserver -k 2>/dev/null; sleep 2; pkill -TERM -x gamescope-wl 2>/dev/null; pkill -TERM -x gamescope 2>/dev/null; sleep 3; }
step() { printf '\n\033[36mSTEP %s of 5  %s\033[0m\n' "$1" "$2"; }
calc() { awk "BEGIN { print ($1) }"; }
ok() { printf '  \033[32mOK\033[0m   %s\n' "$1"; }
step 1 "Finding the game"
[ -f "$game/iw4x.exe" ] && [ -f "$game/players/iw4x_config.cfg" ] || { echo "  iw4x.exe or players/iw4x_config.cfg not found in $game (start the game once first)"; exit 1; }
command -v gamescope >/dev/null || { echo "  gamescope is needed (a plain Wine window can be frame-limited by the desktop)"; exit 1; }
pgrep -x iw4x.exe >/dev/null && { echo "  The game is running. Close it first."; exit 1; }
ok "$game"
cpu=$(lscpu | sed -n 's/^Model name: *//p' | head -1); gpu=$(nvidia-smi --query-gpu=name,driver_version --format=csv,noheader 2>/dev/null | head -1); [ -n "$gpu" ] || gpu=$(lspci 2>/dev/null | grep -i -m1 'vga\|3d' | sed 's/.*: //')
echo "       $cpu | $gpu | $(uname -sr) | $(wine --version 2>/dev/null)"
step 2 "Getting ready"
mkdir -p "$out" "$game/userraw/demos"; [ $details = 1 ] && { mkdir -p "$data"; rm -f "$game"/*_d3d9.log; }; cp -p "$game/players/iw4x_config.cfg" "$out/settings-before-benchmark.cfg"; cp "$here/demo/zealbench.dm_13" "$game/userraw/demos/zealbench.dm_13"
restore() { cp -p "$out/settings-before-benchmark.cfg" "$game/players/iw4x_config.cfg"; }
trap restore EXIT
names=("Vulkan (stock DXVK)" "Vulkan + Cordite settings" "Vulkan as Zeal ships it"); extra=("+zeal_perf_off +zeal_dxvk_vanilla" "+zeal_perf_off" ""); total=$((runs * 3)); per=$((12 + 15 + delay + secs + 8))
ok "Settings saved. $total runs, about $((total * per / 60 + 1)) minutes. Do not click into the game window."
step 3 "Running the benchmark"
declare -A sum cnt lo hi avg lsum lcnt; n=0; lines=()
for ((r = 1; r <= runs; r++)); do for m in 0 1 2; do
  n=$((n + 1)); restore; rm -f "$game/userraw/zeal_profile.txt"
  launch +zeal_profile_auto $delay "$secs" 0 ${extra[$m]}
  t=0; until [ -s "$game/userraw/zeal_profile.txt" ] || [ $t -ge $((per + 90)) ]; do
    printf '\r  Run %2d of %d  %-32s %3d s (about %d:%02d left)   ' $n $total "${names[$m]}" $t $((((total - n) * per + (per > t ? per - t : 0)) / 60)) $((((total - n) * per + (per > t ? per - t : 0)) % 60)); sleep 1; t=$((t + 1)); done
  sleep 1; fps=$(sed -n 's/.*: \([0-9.]*\) frames a second.*/\1/p' "$game/userraw/zeal_profile.txt" 2>/dev/null | head -1)
  low=$(sed -n 's/.*(\([0-9.]*\) fps, the "1% low").*/\1/p' "$game/userraw/zeal_profile.txt" 2>/dev/null | head -1)
  work=$(sed -n 's/.* \([0-9.]*\) ms a frame without the wait.*/\1/p' "$game/userraw/zeal_profile.txt" 2>/dev/null | head -1)
  [ -n "$low" ] && [ -n "$fps" ] && [ "$(calc "$low > $fps")" = 1 ] && low=""
  keeprun "run$r-mode$m"
  lost=$(grep -a -c 'Focus lost' "$game/userraw/console_mp.log" 2>/dev/null); why=""; [ -n "$fps" ] || why="no result"; [ "${lost:-0}" -gt 0 ] && why="window lost focus"
  printf '\r%110s\r  Run %2d of %d  %-32s %s%s\n' "" $n $total "${names[$m]}" "${fps:+$fps fps}${low:+, 1% low $low}" "${why:+ (not counted: $why)}"
  lines+=("run $r, ${names[$m]}: ${fps:-none} fps${low:+, 1% low $low fps}${work:+, $work ms of work a frame}${why:+ (not counted: $why)}")
  if [ -z "$why" ] && [ -n "$low" ]; then lsum[$m]=$(calc "${lsum[$m]:-0} + $low"); lcnt[$m]=$((${lcnt[$m]:-0} + 1)); fi
  if [ -z "$why" ]; then sum[$m]=$(calc "${sum[$m]:-0} + $fps"); cnt[$m]=$((${cnt[$m]:-0} + 1))
    [ -z "${lo[$m]:-}" ] || [ "$(calc "$fps < ${lo[$m]}")" = 1 ] && lo[$m]=$fps; [ -z "${hi[$m]:-}" ] || [ "$(calc "$fps > ${hi[$m]}")" = 1 ] && hi[$m]=$fps; fi
  closegame
done; done
if [ $details = 1 ]; then pn=0; for what in "main thread" "busiest other thread"; do
  pn=$((pn + 1)); restore; rm -f "$game/userraw/zeal_profile.txt"; launch +zeal_profile_auto $delay 30 $pn
  t=0; until [ -s "$game/userraw/zeal_profile.txt" ] || [ $t -ge 175 ]; do printf '\r  Profiling %d of 2  where the time of the %s goes  %3d s   ' $pn "$what" $t; sleep 1; t=$((t + 1)); done
  sleep 1; got="no result"; [ -s "$game/userraw/zeal_profile.txt" ] && got=saved; keeprun "profile$pn"
  printf '\r%110s\r  Profiling %d of 2  where the time of the %s goes: %s\n' "" $pn "$what" "$got"; closegame
done; fi
step 4 "Putting your settings back"; restore; ok "Settings restored."
step 5 "Results"
txt="$out/results-$stamp.txt"
{ echo "ZEAL BENCHMARK (Linux)  $(date '+%Y-%m-%d %H:%M')"; echo "$cpu | $gpu | $(uname -sr) | $(wine --version 2>/dev/null)"
  echo "$res in gamescope, no frame cap, vsync off, seconds $delay to $((delay + secs)) of the benchmark demo, $runs run(s) per mode"; echo
  for m in 0 1 2; do if [ "${cnt[$m]:-0}" -gt 0 ]; then avg[$m]=$(calc "${sum[$m]} / ${cnt[$m]}"); printf '%-32s average %8.1f fps   lowest %8.1f   highest %8.1f   1%% low %8s   runs %d\n' "${names[$m]}" "${avg[$m]}" "${lo[$m]}" "${hi[$m]}" "$([ "${lcnt[$m]:-0}" -gt 0 ] && printf '%.1f' "$(calc "${lsum[$m]} / ${lcnt[$m]}")" || echo n/a)" "${cnt[$m]}"; else printf '%-32s no valid run\n' "${names[$m]}"; fi; done
  echo; [ -n "${avg[0]:-}" ] && [ -n "${avg[1]:-}" ] && printf 'Cordite settings over stock DXVK:      %+.1f%%\n' "$(calc "(${avg[1]} / ${avg[0]} - 1) * 100")"
  [ -n "${avg[1]:-}" ] && [ -n "${avg[2]:-}" ] && printf 'Zeal engine speed-ups on top of that:  %+.1f%%\n' "$(calc "(${avg[2]} / ${avg[1]} - 1) * 100")"
  echo; echo "Every run:"; printf '  %s\n' "${lines[@]}"
  echo; echo "This PC:"; echo "  processor: $cpu | $(nproc) threads usable | governor $(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo unknown)"
  echo "  graphics: $gpu"; echo "  memory: $(awk '/MemTotal/ { printf "%.0f GB", $2 / 1048576 }' /proc/meminfo), $(awk '/MemAvailable/ { printf "%.1f GB free", $2 / 1048576 }' /proc/meminfo)"
  echo "  system: $(uname -sr) | $(wine --version 2>/dev/null) | gamescope $(gamescope --version 2>&1 | grep -o 'version [0-9.]*' | head -1) | session ${XDG_SESSION_TYPE:-unknown}, ${XDG_CURRENT_DESKTOP:-unknown}"; } | tee "$txt"
ok "Saved: $txt"
if [ $details = 1 ]; then cp "$txt" "$data/results.txt"; pack="$out/zeal-benchmark-$stamp.tar.gz"; tar -C "$data" -czf "$pack" . && printf '\n  \033[33mSEND THIS FILE: %s\033[0m\n  Results, this PC and what the game measured in every run. Plain text inside, no user name.\n' "$pack"; fi
