# Zeal Benchmark

A repeatable frame-rate benchmark for the [Zeal](https://zeal.family) client (IW4x, competitive sniping).

It plays the same recorded match in each renderer mode and counts the frames drawn over the same 60 seconds of it. Nothing is estimated and nobody has to play: every run sees the same scene.

## Run it (Windows)

1. Install Zeal and start it once, then close it.
2. Download this repository (Code > Download ZIP) and unzip it.
3. Close other programs.
4. Double-click `run-benchmark.bat`.

It finds the game by itself, or asks for the folder that holds `iw4x.exe`. Then it shows five steps:

```
STEP 1 of 5  Finding the game
STEP 2 of 5  Getting ready
STEP 3 of 5  Running the benchmark
  Run  2 of 12  Vulkan (stock DXVK)   [########------------] measuring   about 21:40 left
STEP 4 of 5  Putting your settings back
STEP 5 of 5  Results
```

The game opens and closes by itself fourteen times: twelve measured runs, then two short profiling runs. That takes about 26 minutes. Do not click on anything while it runs: a run where the game window loses focus is thrown out and marked as not counted.

At the end you get a results page in your browser, the same results as text in the `results` folder, and a copy on your clipboard to paste anywhere.

A shorter pass (one run per mode, 30 seconds each, about 9 minutes): double-click `run-benchmark-quick.bat`.

Other options: `-Game "C:\path\to\game"`, `-Runs 5`, `-Seconds 60`, `-Resolution 2560x1440`, `-NoDetails`.

## Send your results

Slow and old PCs are the ones Zeal most wants numbers from. When the benchmark ends it opens the `results` folder with one file selected:

```
zeal-benchmark-<date>-<time>.zip
```

Send that file to whoever asked you to run this, or attach it to an issue here. It is a few hundred kilobytes of plain text, and you can open it and read all of it first. Inside:

- `results.txt`: the frame rates, and your PC: processor, graphics card and driver, memory, Windows build, laptop or desktop, power plan, battery state.
- One folder per run with `profile.txt` (what the game measured: frame rate, 1% low, how busy each of its threads was, what each part of the client cost per frame, and the graphics settings in use), `client-log.txt` (the Zeal client's own log lines, among them which overlays or other programs are loaded into the game, because those cost frames) and DXVK's log.
- Two profiling runs that show which functions the time went to.

Not inside: your Windows account name (it is replaced by `~` wherever it would appear), your player name, any key or password, any list of your files or of the programs running on your PC.

`-NoDetails` skips the profiling runs and makes no zip.

## What it compares

| mode | what it is |
|---|---|
| Direct3D 9 | the game's own renderer path |
| Vulkan (stock DXVK) | the game drawn through DXVK 3.1.1 (the official build, unmodified) with DXVK's default settings, Zeal engine speed-ups off |
| Vulkan + Cordite settings | the same, with the DXVK settings the Cordite client uses (one frame of latency, no latency sleep), Zeal engine speed-ups off |
| Vulkan as Zeal ships it | what Zeal's Vulkan option ships: DXVK, those settings and Zeal's own engine patches |

The last three rows separate what DXVK gives, what its settings add and what the Zeal patches add on top. The patches include a faster copy routine for each frame's geometry, mouse reports read in one call a frame, and sound and microphone state polled 125 times a second instead of every frame.

## How it measures

- The demo in `demo/zealbench.dm_13` is a recorded match on Rust (160 seconds).
- Each run starts the game with no frame cap and vsync off, in a 1920x1080 borderless window, and plays that demo.
- The client's built-in counter (`zeal_profile_auto`) counts frames from second 20 to second 80 of the demo and writes the average frames a second, the main thread's time per frame and how the frame times spread.
- Modes alternate run by run, so anything that drifts over time (heat, background work) hits every mode equally.
- Your settings file is saved first and put back at the end, also if you close the window halfway.

## Reading the numbers honestly

- The headline is the average. The 1% low is the frame rate that 99 of every 100 frames beat, taken from a count of frame times in 0.05 ms steps (needs Zeal 1.39.47 or newer; older clients show n/a).
- The game cannot draw a frame in under 1 millisecond, so 1000 fps is its ceiling. A PC near that figure is at the limit, not at its own.
- Run-to-run variation of 5% or so is normal. Trust a difference that shows up in every run, not one that shows up in the average only. Use `-Runs 5` or more for a figure you want to quote.
- One small map with bots is a light scene. Numbers in a full match on a large map will be lower.
- With no frame cap this is mostly a processor test on fast graphics cards.

## Reference result (Linux)

Ryzen 9 9950X3D, RTX 5090 (driver 620.85.02), Linux 7.3.7, Wine 11.23, gamescope, Zeal 1.39.45.0, 2026-12-12. Desktop and browser were open (system load 3 to 4).

| mode | run 1 | run 2 | run 3 | run 4 | average |
|---|---|---|---|---|---|
| Vulkan + Zeal engine speed-ups | 858.0 | 880.5 | 973.7 | 876.0 | 897 fps |
| Vulkan | 795.7 | 776.6 | 803.4 | 861.6 | 809 fps |
| Wine's own Direct3D 9 | 13.8 | 11.3 | | | 12.6 fps |

These figures are from before 1.39.47, when Linux had only part of the engine speed-ups. From 1.39.47 Linux gets all of them. Windows reference numbers are welcome, most of all from slow PCs: see "Send your results".

## Linux

```
WINEPREFIX=/path/to/prefix linux/run-benchmark.sh /path/to/game [runs] [seconds]
```

Needs Wine and gamescope. The game always draws through Vulkan on Linux, so it runs the three Vulkan modes. It writes `results/zeal-benchmark-<date>-<time>.tar.gz` to send (`ZEALBENCH_NODETAILS=1` skips that).

## Requirements

Zeal 1.39.47 or newer for the full details (older clients still give average frame rates). The benchmark uses the client's `zeal_bench_demo` and `zeal_profile_auto` commands, which stock IW4x does not have. Windows PowerShell 5.1, which every Windows 10 and 11 has. Vulkan mode needs a graphics card with Vulkan 1.3; without one the tool says so and reports Direct3D 9 only.
