#!/bin/bash
# Zeal Benchmark for Linux (Wine + gamescope). Same demo, same measured stretch as the Windows tool.
#   linux/run-benchmark.sh <game folder> [runs=3] [seconds=60]
# WINEPREFIX is used as set in your environment. The game always draws through Vulkan on Linux, so
# the modes here are Vulkan with and without the Zeal engine speed-ups.
set -u
game=${1:?usage: run-benchmark.sh <game folder> [runs] [seconds]}; runs=${2:-3}; secs=${3:-60}; delay=20; res=${ZEALBENCH_RES:-1920x1080}
here=$(cd "$(dirname "$0")/.." && pwd); out="$here/results"; stamp=$(date +%Y%m%d-%H%M%S)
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
mkdir -p "$out" "$game/userraw/demos"; cp -p "$game/players/iw4x_config.cfg" "$out/settings-before-benchmark.cfg"; cp "$here/demo/zealbench.dm_13" "$game/userraw/demos/zealbench.dm_13"
restore() { cp -p "$out/settings-before-benchmark.cfg" "$game/players/iw4x_config.cfg"; }
trap restore EXIT
names=("Vulkan" "Vulkan + Zeal engine speed-ups"); extra=("+zeal_perf_off" ""); total=$((runs * 2)); per=$((12 + 15 + delay + secs + 8))
ok "Settings saved. $total runs, about $((total * per / 60 + 1)) minutes. Do not click into the game window."
step 3 "Running the benchmark"
declare -A sum cnt lo hi avg; n=0; lines=()
for ((r = 1; r <= runs; r++)); do for m in 0 1; do
  n=$((n + 1)); restore; rm -f "$game/userraw/zeal_profile.txt"
  ( cd "$game" && exec gamescope --backend "${ZEALBENCH_BACKEND:-wayland}" -W "${res%x*}" -H "${res#*x}" -w "${res%x*}" -h "${res#*x}" -r 1000 -- \
      wine iw4x.exe -nosteam +set intro 0 +set logfile 2 +set r_mode "$res" +set r_fullscreen 0 +set r_noborder 1 +set com_maxfps 0 +set r_vsync 0 +set zeal_stutter 0 \
      +zeal_bench_demo zealbench +zeal_profile_auto $delay "$secs" 0 ${extra[$m]} ) >"$out/last-run.log" 2>&1 &
  t=0; until [ -s "$game/userraw/zeal_profile.txt" ] || [ $t -ge $((per + 90)) ]; do
    printf '\r  Run %2d of %d  %-32s %3d s (about %d:%02d left)   ' $n $total "${names[$m]}" $t $((((total - n) * per + (per > t ? per - t : 0)) / 60)) $((((total - n) * per + (per > t ? per - t : 0)) % 60)); sleep 1; t=$((t + 1)); done
  sleep 1; fps=$(sed -n 's/.*: \([0-9.]*\) frames a second.*/\1/p' "$game/userraw/zeal_profile.txt" 2>/dev/null | head -1)
  lost=$(grep -a -c 'Focus lost' "$game/userraw/console_mp.log" 2>/dev/null); why=""; [ -n "$fps" ] || why="no result"; [ "${lost:-0}" -gt 0 ] && why="window lost focus"
  printf '\r%110s\r  Run %2d of %d  %-32s %s%s\n' "" $n $total "${names[$m]}" "${fps:+$fps fps}" "${why:+ (not counted: $why)}"
  lines+=("run $r, ${names[$m]}: ${fps:-none} fps${why:+ (not counted: $why)}")
  if [ -z "$why" ]; then sum[$m]=$(calc "${sum[$m]:-0} + $fps"); cnt[$m]=$((${cnt[$m]:-0} + 1))
    [ -z "${lo[$m]:-}" ] || [ "$(calc "$fps < ${lo[$m]}")" = 1 ] && lo[$m]=$fps; [ -z "${hi[$m]:-}" ] || [ "$(calc "$fps > ${hi[$m]}")" = 1 ] && hi[$m]=$fps; fi
  wineserver -k 2>/dev/null; sleep 2; pkill -TERM -x gamescope-wl 2>/dev/null; pkill -TERM -x gamescope 2>/dev/null; sleep 3
done; done
step 4 "Putting your settings back"; restore; ok "Settings restored."
step 5 "Results"
txt="$out/results-$stamp.txt"
{ echo "ZEAL BENCHMARK (Linux)  $(date '+%Y-%m-%d %H:%M')"; echo "$cpu | $gpu | $(uname -sr) | $(wine --version 2>/dev/null)"
  echo "$res in gamescope, no frame cap, vsync off, seconds $delay to $((delay + secs)) of the benchmark demo, $runs run(s) per mode"; echo
  for m in 0 1; do if [ "${cnt[$m]:-0}" -gt 0 ]; then avg[$m]=$(calc "${sum[$m]} / ${cnt[$m]}"); printf '%-32s average %8.1f fps   lowest %8.1f   highest %8.1f   runs %d\n' "${names[$m]}" "${avg[$m]}" "${lo[$m]}" "${hi[$m]}" "${cnt[$m]}"; else printf '%-32s no valid run\n' "${names[$m]}"; fi; done
  [ -n "${avg[0]:-}" ] && [ -n "${avg[1]:-}" ] && printf '\nZeal engine speed-ups over Vulkan: %+.1f%%\n' "$(calc "(${avg[1]} / ${avg[0]} - 1) * 100")"
  echo; echo "Every run:"; printf '  %s\n' "${lines[@]}"; } | tee "$txt"
ok "Saved: $txt"
