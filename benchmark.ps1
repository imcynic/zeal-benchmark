# Zeal Benchmark. Plays the same recorded match in each renderer mode and counts frames over the
# same stretch of it every time. Start it with run-benchmark.bat. Windows PowerShell 5.1 or newer.
param(
  [string]$Game = "",            # folder that holds iw4x.exe (found automatically when empty)
  [int]$Runs = 3,                # runs per mode
  [int]$Seconds = 60,            # measured seconds per run
  [int]$Delay = 20,              # seconds of the demo skipped before measuring
  [string]$Resolution = "1920x1080",
  [switch]$Quick,                # 1 run per mode, 30 measured seconds
  [switch]$Yes,                  # do not wait for Enter before starting
  [switch]$NoDetails,            # skip the two extra profiling runs and the details file
  [string]$Exe = "iw4x.exe"
)
$ErrorActionPreference = "Stop"
if ($Quick) { $Runs = 1; $Seconds = 30 }
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
$Steps = 5
$OnWindows = ($env:OS -eq "Windows_NT")

function Step($n, $text) { Write-Host ""; Write-Host ("STEP {0} of {1}  {2}" -f $n, $Steps, $text) -ForegroundColor Cyan }
function Ok($text) { Write-Host ("  OK   " + $text) -ForegroundColor Green }
function Note($text) { Write-Host ("       " + $text) -ForegroundColor Gray }
function Warn($text) { Write-Host ("  !!   " + $text) -ForegroundColor Yellow }
function Bar($done, $total, $width) {
  $fill = 0
  if ($total -gt 0) { $fill = [int][math]::Floor($width * [math]::Min(1.0, $done / $total)) }
  return ("[" + ("#" * $fill) + ("-" * ($width - $fill)) + "]")
}
function Clock($seconds) { $s = [int][math]::Max(0, $seconds); return ("{0}:{1:00}" -f [int][math]::Floor($s / 60), ($s % 60)) }
function IsGame($dir) { return ($dir -and (Test-Path (Join-Path $dir $Exe))) }

function FindGame {
  if ($Game) { return $Game }
  # 1. a game that is running right now
  try {
    $p = Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($Exe)) -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($p -and $p.Path) { return (Split-Path -Parent $p.Path) }
  } catch { }
  if ($OnWindows) {
    # 2. the shortcuts the installer made
    try {
      $shell = New-Object -ComObject WScript.Shell
      $places = @([Environment]::GetFolderPath("Desktop"), [Environment]::GetFolderPath("CommonDesktopDirectory"),
                  [Environment]::GetFolderPath("Programs"), [Environment]::GetFolderPath("CommonPrograms"))
      foreach ($place in $places) {
        if (-not $place -or -not (Test-Path $place)) { continue }
        foreach ($lnk in (Get-ChildItem $place -Filter *.lnk -Recurse -ErrorAction SilentlyContinue)) {
          $sc = $shell.CreateShortcut($lnk.FullName)
          foreach ($dir in @($sc.WorkingDirectory, (Split-Path -Parent ([string]$sc.TargetPath)))) {
            if ((IsGame $dir) -and (Test-Path (Join-Path $dir "zeal-launcher.exe"))) { return $dir }
          }
        }
      }
    } catch { }
    # 3. ask
    try {
      Add-Type -AssemblyName System.Windows.Forms
      $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
      $dialog.Description = "Pick the game folder (the one that holds iw4x.exe)"
      if ($dialog.ShowDialog() -eq "OK") { return $dialog.SelectedPath }
    } catch { }
  }
  return (Read-Host "  Folder that holds $Exe")
}

function SystemInfo {
  $info = [ordered]@{ CPU = "?"; GPU = "?"; RAM = "?"; OS = "?" }
  if ($OnWindows) {
    try { $info.CPU = ((Get-CimInstance Win32_Processor | Select-Object -First 1).Name).Trim() } catch { }
    try { $info.GPU = ((Get-CimInstance Win32_VideoController | ForEach-Object { "{0} (driver {1})" -f $_.Name, $_.DriverVersion }) -join "; ") } catch { }
    try { $info.RAM = ("{0:N0} GB" -f ((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)) } catch { }
    try { $o = Get-CimInstance Win32_OperatingSystem; $info.OS = ("{0} (build {1})" -f $o.Caption, $o.BuildNumber) } catch { }
  } else { $info.OS = "not Windows (test run)" }
  return $info
}

# Everything about the PC that decides a frame rate, as text for the details file. No account
# names, no file lists, no program names.
function SystemDetails {
  $out = @()
  if (-not $OnWindows) { return @("not Windows (test run)") }
  try { foreach ($c in @(Get-CimInstance Win32_Processor)) { $out += ("processor: {0} | {1} cores, {2} threads | {3} MHz rated, {4} MHz now" -f $c.Name.Trim(), $c.NumberOfCores, $c.NumberOfLogicalProcessors, $c.MaxClockSpeed, $c.CurrentClockSpeed) } } catch { }
  try { foreach ($v in @(Get-CimInstance Win32_VideoController)) { $out += ("graphics: {0} | driver {1} ({2:yyyy-MM-dd}) | {3:N1} GB reported | {4}x{5} at {6} Hz" -f $v.Name, $v.DriverVersion, $v.DriverDate, ($v.AdapterRAM / 1GB), $v.CurrentHorizontalResolution, $v.CurrentVerticalResolution, $v.CurrentRefreshRate) } } catch { }
  try { $sticks = @(Get-CimInstance Win32_PhysicalMemory); $out += ("memory: {0:N0} GB in {1} stick(s), {2} MHz" -f (($sticks | Measure-Object Capacity -Sum).Sum / 1GB), $sticks.Count, (($sticks | Select-Object -First 1).ConfiguredClockSpeed)) } catch { }
  try { $o = Get-CimInstance Win32_OperatingSystem; $out += ("system: {0} build {1} | {2:N1} GB memory free | up {3:N0} h" -f $o.Caption, $o.BuildNumber, ($o.FreePhysicalMemory / 1MB), ((Get-Date) - $o.LastBootUpTime).TotalHours) } catch { }
  try { $cs = Get-CimInstance Win32_ComputerSystem; $kind = "desktop"; if ($cs.PCSystemType -eq 2) { $kind = "laptop" }; $out += ("computer: {0} {1} ({2})" -f $cs.Manufacturer, $cs.Model, $kind) } catch { }
  try { $b = @(Get-CimInstance Win32_Battery); if ($b.Count -gt 0) { $state = "on battery"; if ($b[0].BatteryStatus -ne 1) { $state = "plugged in" }; $out += ("battery: {0}, {1}%" -f $state, $b[0].EstimatedChargeRemaining) } } catch { }
  try { $plan = (powercfg /getactivescheme) -replace '.*\((.*)\).*', '$1'; $out += ("power plan: " + $plan) } catch { }
  try { $load = (Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average; $out += ("processor load before the benchmark: {0:N0}%" -f $load) } catch { }
  try { $d = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='{0}'" -f $Game.Substring(0, 2)); $out += ("game drive: {0:N0} GB free of {1:N0} GB" -f ($d.FreeSpace / 1GB), ($d.Size / 1GB)) } catch { }
  try { $gm = Get-ItemProperty "HKCU:\Software\Microsoft\GameBar" -ErrorAction SilentlyContinue; if ($gm) { $out += ("Windows game mode: " + $gm.AutoGameModeEnabled + " (1 or empty = on)") } } catch { }
  try { if (Test-Path "$env:SystemRoot\System32\vulkan-1.dll") { $out += ("Vulkan loader: " + (Get-Item "$env:SystemRoot\System32\vulkan-1.dll").VersionInfo.ProductVersion) } else { $out += "Vulkan loader: not installed" } } catch { }
  return $out
}
# Text from the game goes into the details file without the Windows account name in it.
function Scrub($text) {
  $t = [string]$text
  if ($Game -and $Game.Length -gt 3) { $t = $t.Replace($Game, "<game>") }
  foreach ($secret in @($env:USERPROFILE, $env:USERNAME)) { if ($secret -and $secret.Length -gt 2) { $t = $t.Replace($secret, "~") } }
  return $t
}
# What one run left behind: the whole profile file, the client's own log lines, DXVK's log.
function KeepRun($dir, $label) {
  if ($NoDetails) { return }
  try {
    $to = Join-Path $dir $label; New-Item -ItemType Directory -Force $to | Out-Null
    $profile = Join-Path $Game "userraw\zeal_profile.txt"
    if (Test-Path $profile) { Set-Content -Path (Join-Path $to "profile.txt") -Value (Scrub (Get-Content $profile -Raw)) -Encoding ASCII }
    $log = Join-Path $Game "userraw\console_mp.log"
    if (Test-Path $log) {
      $keepLines = @(Select-String -Path $log -Pattern '\[ZEAL\]|ERROR|Error:|failed' | ForEach-Object { Scrub $_.Line } | Where-Object { $_ -notmatch 'password|token|guid|xuid|\] bg |texture|Animated camo|Menus:' } | Select-Object -First 300)
      Set-Content -Path (Join-Path $to "client-log.txt") -Value $keepLines -Encoding ASCII
    }
    foreach ($dx in @(Get-ChildItem $Game -Filter "*_d3d9.log" -ErrorAction SilentlyContinue)) { Set-Content -Path (Join-Path $to $dx.Name) -Value (Scrub (Get-Content $dx.FullName -Raw)) -Encoding ASCII }
  } catch { }
}

function SetRenderer($keep, $cfg, $dxvk) {
  # The renderer choice is read from the saved settings when the game starts.
  $text = @(Get-Content $keep | Where-Object { $_ -notmatch '^seta zeal_dxvk ' })
  $text += ('seta zeal_dxvk "{0}"' -f $dxvk)
  Set-Content -Path $cfg -Value $text -Encoding ASCII
}

Write-Host ""
Write-Host "  ZEAL BENCHMARK" -ForegroundColor Yellow
Write-Host "  The same recorded match, played in each renderer mode, frames counted over the same $Seconds seconds."

# ---------------------------------------------------------------- 1
Step 1 "Finding the game"
$Game = FindGame
if (-not (IsGame $Game)) { Warn "$Exe was not found in '$Game'."; Note "Run it again and pick the folder that holds $Exe, or: run-benchmark.bat -Game ""C:\path\to\game"""; exit 1 }
$Game = (Resolve-Path $Game).Path
$cfg = Join-Path $Game "players\iw4x_config.cfg"
if (-not (Test-Path $cfg)) { Warn "The game has never been started from this folder."; Note "Start Zeal once, close it, then run the benchmark again."; exit 1 }
$running = Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($Exe)) -ErrorAction SilentlyContinue
if ($running) { Warn "The game is running. Close it, then run the benchmark again."; exit 1 }
Ok $Game
$version = "?"
try { $launcher = Join-Path $Game "zeal-launcher.exe"; if (Test-Path $launcher) { $version = (Get-Item $launcher).VersionInfo.FileVersion } } catch { }
$sys = SystemInfo
$details = SystemDetails
Note ("Zeal {0}   {1}   {2}" -f $version, $sys.CPU, $sys.GPU)

# ---------------------------------------------------------------- 2
Step 2 "Getting ready"
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$outDir = Join-Path $Here "results"; New-Item -ItemType Directory -Force $outDir | Out-Null
$keep = Join-Path $outDir "settings-before-benchmark.cfg"
$dataDir = Join-Path $outDir "details-$stamp"
if (-not $NoDetails) { New-Item -ItemType Directory -Force $dataDir | Out-Null; Get-ChildItem $Game -Filter "*_d3d9.log" -ErrorAction SilentlyContinue | Remove-Item -ErrorAction SilentlyContinue }
Copy-Item $cfg $keep -Force
$demos = Join-Path $Game "userraw\demos"; New-Item -ItemType Directory -Force $demos | Out-Null
Copy-Item (Join-Path $Here "demo\zealbench.dm_13") (Join-Path $demos "zealbench.dm_13") -Force
Ok "Your settings are saved and are put back at the end. The benchmark demo is in place."

$modes = @(
  [pscustomobject]@{ Key = "d3d9";    Name = "Direct3D 9";                Dxvk = 0; Extra = "";                                  Vulkan = $false },
  [pscustomobject]@{ Key = "vulkan";  Name = "Vulkan (stock DXVK)";       Dxvk = 1; Extra = "+zeal_perf_off +zeal_dxvk_vanilla"; Vulkan = $true },
  [pscustomobject]@{ Key = "cordite"; Name = "Vulkan + Cordite settings"; Dxvk = 1; Extra = "+zeal_perf_off";                    Vulkan = $true },
  [pscustomobject]@{ Key = "zeal";    Name = "Vulkan as Zeal ships it";   Dxvk = 1; Extra = "";                                  Vulkan = $true })
$perRun = 12 + 15 + $Delay + $Seconds + 8
# Two more runs at the end look at where the time goes (they are not in the averages): the
# game's main thread, then its busiest other thread, sampled for 30 seconds each.
$probes = @()
if (-not $NoDetails) {
  $probes = @([pscustomobject]@{ Label = "where the main thread's time goes"; Arg = 1 }, [pscustomobject]@{ Label = "where the busiest other thread's time goes"; Arg = 2 })
}
$total = $Runs * $modes.Count
$probeTime = $probes.Count * (12 + 15 + $Delay + 30 + 8)
Note ("{0} modes x {1} runs = {2} runs, plus {3} profiling runs, about {4} minutes." -f $modes.Count, $Runs, $total, $probes.Count, [int][math]::Ceiling(($total * $perRun + $probeTime) / 60))
Write-Host ""
Write-Host "  The game opens and closes by itself $($total + $probes.Count) times. Close other programs first." -ForegroundColor White
Write-Host "  Do not click on anything while it runs: a run that loses the game window is thrown out." -ForegroundColor White
if (-not $Yes) { Read-Host "  Press Enter to start" | Out-Null }

# ---------------------------------------------------------------- 3
Step 3 "Running the benchmark"
$rows = New-Object System.Collections.ArrayList
$began = Get-Date
$index = 0
$noVulkan = $false
try {
  for ($run = 1; $run -le $Runs; $run++) {
    foreach ($m in $modes) {
      $index++
      # A PC whose graphics card cannot do Vulkan 1.3 draws every mode with Direct3D 9. The two
      # middle modes would only repeat the first one, so they are left out from then on. The last
      # mode still says something: Direct3D 9 with the engine speed-ups.
      if ($noVulkan -and ($m.Key -eq "vulkan" -or $m.Key -eq "cordite")) {
        Write-Host ("  Run {0,2} of {1}  {2,-27} skipped (no Vulkan on this PC)" -f $index, $total, $m.Name) -ForegroundColor DarkGray
        continue
      }
      SetRenderer $keep $cfg $m.Dxvk
      $result = Join-Path $Game "userraw\zeal_profile.txt"; Remove-Item $result -ErrorAction SilentlyContinue
      $log = Join-Path $Game "userraw\console_mp.log"
      $gameArgs = "-nosteam +set intro 0 +set logfile 2 +set r_mode $Resolution +set r_fullscreen 0 +set r_noborder 1 +set com_maxfps 0 +set r_vsync 0 +set zeal_stutter 0 +zeal_bench_demo zealbench +zeal_profile_auto $Delay $Seconds 0 $($m.Extra)"
      $p = Start-Process (Join-Path $Game $Exe) -ArgumentList $gameArgs -WorkingDirectory $Game -PassThru
      $startAt = Get-Date; $limit = $startAt.AddSeconds($perRun + 90)
      while (-not (Test-Path $result) -and (Get-Date) -lt $limit -and -not $p.HasExited) {
        $t = ((Get-Date) - $startAt).TotalSeconds
        $phase = "starting the game"
        if ($t -gt 12) { $phase = "loading the match" }
        if ($t -gt (27 + $Delay)) { $phase = "measuring" }
        $left = ($total - $index) * $perRun + [math]::Max(0, $perRun - $t)
        $line = ("  Run {0,2} of {1}  {2,-27} {3} {4,-18} about {5} left   " -f $index, $total, $m.Name, (Bar ([math]::Min($t, $perRun - 1)) $perRun 20), $phase, (Clock $left))
        Write-Host ("`r" + $line) -NoNewline
        Start-Sleep -Milliseconds 500
      }
      Start-Sleep -Seconds 2
      $fps = $null; $mainMs = $null; $workMs = $null; $low = $null; $why = ""
      if (Test-Path $result) {
        $text = (Get-Content $result -Raw)
        if ($text -match '([0-9.]+) frames a second, main thread ([0-9.]+) ms') { $fps = [double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture); $mainMs = [double]::Parse($Matches[2], [Globalization.CultureInfo]::InvariantCulture) }
        if ($text -match '([0-9.]+) ms a frame without the wait') { $workMs = [double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture) }
        if ($text -match '\(([0-9.]+) fps, the "1% low"\)') { $low = [double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture) }
      } else { $why = "the game gave no result" }
      KeepRun $dataDir ("run{0}-{1}" -f $run, $m.Key)
      $says = ""; $lost = 0
      if (Test-Path $log) {
        $hit = Select-String -Path $log -Pattern '\[ZEAL\] Renderer: (.*)' | Select-Object -Last 1
        if ($hit) { $says = $hit.Matches[0].Groups[1].Value.Trim() }
        $lost = @(Select-String -Path $log -Pattern 'Focus lost').Count
      }
      $rowKey = $m.Key; $rowName = $m.Name
      if ($low -ne $null -and $fps -ne $null -and $low -gt $fps) { $low = $null }   # frames over 100 ms are off the counter's scale
      if (-not $why -and $lost -gt 0) { $why = "the game window lost focus" }
      if (-not $why -and $OnWindows -and $says) {
        $isVulkan = $says.StartsWith("DXVK")
        if ($m.Vulkan -and -not $isVulkan) {
          $noVulkan = $true
          if ($m.Key -eq "zeal" -and $says -match 'speed-ups on') { $rowKey = "d3d9fast"; $rowName = "Direct3D 9 + engine speed-ups" }
          else { $why = "Vulkan did not start: " + $says }
        }
        if (-not $m.Vulkan -and $isVulkan) { $why = "Direct3D 9 was asked for but the game drew with: " + $says }
      }
      $valid = ($fps -ne $null -and -not $why)
      [void]$rows.Add([pscustomobject]@{ Run = $run; Key = $rowKey; Mode = $rowName; Fps = $fps; MainMs = $mainMs; WorkMs = $workMs; Low = $low; Valid = $valid; Why = $why; Says = $says })
      $shown = "no result"; if ($fps -ne $null) { $shown = ("{0,7:N1} fps" -f $fps) }
      $tail = ""; if ($why) { $tail = "  (not counted: $why)" }
      $colour = "Green"; if (-not $valid) { $colour = "Yellow" }
      Write-Host ("`r" + (" " * 118) + "`r") -NoNewline
      Write-Host ("  Run {0,2} of {1}  {2,-27} {3}{4}" -f $index, $total, $m.Name, $shown, $tail) -ForegroundColor $colour
      if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch { } }
      Start-Sleep -Seconds 4
    }
  }
  # The profiling runs, in the mode the game would normally use on this PC: Vulkan as Zeal ships
  # it when that worked above, Direct3D 9 when it did not.
  $probeMode = $modes | Where-Object { $_.Key -eq "zeal" }
  if (-not @($rows | Where-Object { ($_.Key -eq "zeal" -or $_.Key -eq "d3d9fast") -and $_.Valid }).Count) { $probeMode = $modes | Where-Object { $_.Key -eq "d3d9" } }
  $pi = 0
  foreach ($probe in $probes) {
    $pi++
    SetRenderer $keep $cfg $probeMode.Dxvk
    $result = Join-Path $Game "userraw\zeal_profile.txt"; Remove-Item $result -ErrorAction SilentlyContinue
    $gameArgs = "-nosteam +set intro 0 +set logfile 2 +set r_mode $Resolution +set r_fullscreen 0 +set r_noborder 1 +set com_maxfps 0 +set r_vsync 0 +set zeal_stutter 0 +zeal_bench_demo zealbench +zeal_profile_auto $Delay 30 $($probe.Arg) $($probeMode.Extra)"
    $p = Start-Process (Join-Path $Game $Exe) -ArgumentList $gameArgs -WorkingDirectory $Game -PassThru
    $startAt = Get-Date; $probeRun = 12 + 15 + $Delay + 30 + 8; $limit = $startAt.AddSeconds($probeRun + 90)
    while (-not (Test-Path $result) -and (Get-Date) -lt $limit -and -not $p.HasExited) {
      $t = ((Get-Date) - $startAt).TotalSeconds
      Write-Host ("`r" + ("  Profiling {0} of {1}  {2,-36} {3} about {4} left   " -f $pi, $probes.Count, $probe.Label, (Bar ([math]::Min($t, $probeRun - 1)) $probeRun 20), (Clock (($probes.Count - $pi) * $probeRun + [math]::Max(0, $probeRun - $t))))) -NoNewline
      Start-Sleep -Milliseconds 500
    }
    Start-Sleep -Seconds 2
    $got = "no result"; if (Test-Path $result) { $got = "saved" }
    KeepRun $dataDir ("profile{0}-{1}" -f $pi, $probeMode.Key)
    Write-Host ("`r" + (" " * 118) + "`r") -NoNewline
    Write-Host ("  Profiling {0} of {1}  {2,-36} {3}" -f $pi, $probes.Count, $probe.Label, $got) -ForegroundColor Green
    if (-not $p.HasExited) { try { Stop-Process -Id $p.Id -Force } catch { } }
    Start-Sleep -Seconds 4
  }
}
finally {
  # -------------------------------------------------------------- 4
  Step 4 "Putting your settings back"
  Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($Exe)) -ErrorAction SilentlyContinue | ForEach-Object { try { Stop-Process -Id $_.Id -Force } catch { } }
  Start-Sleep -Seconds 1
  Copy-Item $keep $cfg -Force
  Ok "Settings restored."
}

# ---------------------------------------------------------------- 5
Step 5 "Results"
$summary = @()
if (@($rows | Where-Object { $_.Key -eq "d3d9fast" }).Count -gt 0) {
  $modes = @($modes | Where-Object { $_.Key -eq "d3d9" }) + @([pscustomobject]@{ Key = "d3d9fast"; Name = "Direct3D 9 + engine speed-ups"; Dxvk = 1; Extra = ""; Vulkan = $false }) + @($modes | Where-Object { $_.Key -ne "d3d9" })
}
foreach ($m in $modes) {
  $good = @($rows | Where-Object { $_.Key -eq $m.Key -and $_.Valid })
  $s = [pscustomobject]@{ Key = $m.Key; Mode = $m.Name; Count = $good.Count; Avg = $null; Min = $null; Max = $null; MainMs = $null; Low = $null }
  if ($good.Count -gt 0) {
    $stat = $good | Measure-Object -Property Fps -Average -Minimum -Maximum
    $s.Avg = $stat.Average; $s.Min = $stat.Minimum; $s.Max = $stat.Maximum
    $s.MainMs = ($good | Measure-Object -Property MainMs -Average).Average
    $lows = @($good | Where-Object { $_.Low -ne $null })
    if ($lows.Count -gt 0) { $s.Low = ($lows | Measure-Object -Property Low -Average).Average }
  }
  $summary += $s
}
$best = ($summary | Where-Object { $_.Avg -ne $null } | Measure-Object -Property Avg -Maximum).Maximum
function Gain($a, $b) { if ($a -eq $null -or $b -eq $null -or $b -le 0) { return $null }; return (($a / $b) - 1) * 100 }
function Pct($v) { if ($v -eq $null) { return "n/a" }; return ("{0:+0.0;-0.0}%" -f $v) }
$d3d = ($summary | Where-Object { $_.Key -eq "d3d9" }).Avg; $vk = ($summary | Where-Object { $_.Key -eq "vulkan" }).Avg; $zl = ($summary | Where-Object { $_.Key -eq "zeal" }).Avg
$cd = ($summary | Where-Object { $_.Key -eq "cordite" }).Avg
$gVulkan = Gain $vk $d3d; $gCordite = Gain $cd $vk; $gSpeed = Gain $zl $cd; $gTotal = Gain $zl $d3d
$gPlain = Gain (($summary | Where-Object { $_.Key -eq "d3d9fast" }).Avg) $d3d

$lines = @()
$lines += "ZEAL BENCHMARK  $(Get-Date -Format 'yyyy-MM-dd HH:mm')"
$lines += "Zeal $version | $($sys.CPU) | $($sys.GPU) | $($sys.RAM) | $($sys.OS)"
$lines += "$Resolution windowed, no frame cap, vsync off, seconds $Delay to $($Delay + $Seconds) of the benchmark demo, $Runs run(s) per mode"
$lines += ""
$lines += ("{0,-32} {1,10} {2,10} {3,10} {4,10} {5,6}" -f "mode", "average", "lowest", "highest", "1% low", "runs")
foreach ($s in $summary) {
  $lowText = "n/a"; if ($s.Low -ne $null) { $lowText = ("{0:N1}" -f $s.Low) }
  if ($s.Avg -ne $null) { $lines += ("{0,-32} {1,10:N1} {2,10:N1} {3,10:N1} {4,10} {5,6}" -f $s.Mode, $s.Avg, $s.Min, $s.Max, $lowText, $s.Count) }
  else { $lines += ("{0,-32} {1,10}" -f $s.Mode, "no valid run") }
}
$lines += ""
$lines += "Stock DXVK over Direct3D 9:              $(Pct $gVulkan)"
$lines += "Cordite settings over stock DXVK:        $(Pct $gCordite)"
$lines += "Zeal engine speed-ups on top of that:    $(Pct $gSpeed)"
$lines += "Zeal's Vulkan option over Direct3D 9:    $(Pct $gTotal)"
if ($gPlain -ne $null) { $lines += "No Vulkan on this PC. Engine speed-ups on Direct3D 9: $(Pct $gPlain)" }
$bad = @($rows | Where-Object { -not $_.Valid })
if ($bad.Count -gt 0) { $lines += ""; $lines += "Not counted:"; foreach ($b in $bad) { $lines += ("  run {0}, {1}: {2}" -f $b.Run, $b.Mode, $b.Why) } }
$lines += ""
$lines += "Every run:"
foreach ($r in $rows) {
  $f = "no result"
  if ($r.Fps -ne $null) {
    $f = ("{0:N1} fps, main thread {1:N3} ms a frame" -f $r.Fps, $r.MainMs)
    if ($r.WorkMs -ne $null) { $f += (", {0:N3} ms without the wait" -f $r.WorkMs) }
    if ($r.Low -ne $null) { $f += (", 1% low {0:N1} fps" -f $r.Low) }
  }
  $lines += ("  run {0}, {1}: {2}" -f $r.Run, $r.Mode, $f)
}
$lines += ""
$lines += "This PC:"
foreach ($d in $details) { $lines += ("  " + $d) }

Write-Host ""
foreach ($s in $summary) {
  $lowText = ""; if ($s.Low -ne $null) { $lowText = ("  1% low {0:N0}" -f $s.Low) }
  if ($s.Avg -ne $null) { Write-Host ("  {0,-32} {1,8:N1} fps  {2}{3}" -f $s.Mode, $s.Avg, (Bar $s.Avg $best 30), $lowText) -ForegroundColor White }
  else { Write-Host ("  {0,-32} no valid run" -f $s.Mode) -ForegroundColor Yellow }
}
Write-Host ""
Write-Host ("  Stock DXVK over Direct3D 9:            " + (Pct $gVulkan))
Write-Host ("  Cordite settings over stock DXVK:      " + (Pct $gCordite))
Write-Host ("  Zeal engine speed-ups on top of that:  " + (Pct $gSpeed))
Write-Host ("  Zeal's Vulkan option over Direct3D 9:  " + (Pct $gTotal)) -ForegroundColor Green
if ($gPlain -ne $null) { Write-Host ("  No Vulkan on this PC. Engine speed-ups on Direct3D 9: " + (Pct $gPlain)) -ForegroundColor Green }
if ($bad.Count -gt 0) { Warn ("{0} run(s) were not counted; see the results file." -f $bad.Count) }

$txt = Join-Path $outDir "results-$stamp.txt"
Set-Content -Path $txt -Value $lines -Encoding ASCII
function Esc($t) { return ([string]$t).Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;") }
$barRows = ""
foreach ($s in $summary) {
  if ($s.Avg -ne $null) {
    $w = [int](100 * $s.Avg / $best)
    $barRows += "<tr><th>$(Esc $s.Mode)</th><td class='bar'><div style='width:$w%'></div></td><td class='n'>$('{0:N1}' -f $s.Avg) fps</td><td class='r'>$('{0:N1}' -f $s.Min) to $('{0:N1}' -f $s.Max), $($s.Count) run(s)</td></tr>"
  } else { $barRows += "<tr><th>$(Esc $s.Mode)</th><td colspan='3'>no valid run</td></tr>" }
}
$html = @"
<!doctype html><html lang="en"><head><meta charset="utf-8"><title>Zeal Benchmark</title><style>
body{margin:0;background:#141517;color:#e8e6e1;font:16px/1.5 system-ui,"Segoe UI",sans-serif}main{max-width:900px;margin:0 auto;padding:40px 24px}
h1{color:#e4b765;letter-spacing:.12em;text-transform:uppercase;font-size:30px;margin:0 0 4px}p.sys{color:#a9a69e;margin:0 0 28px}
table{width:100%;border-collapse:collapse}th{text-align:left;font-weight:500;padding:10px 14px 10px 0;white-space:nowrap}td{padding:10px 0}
td.bar{width:45%}td.bar div{height:22px;background:#e4b765;border-radius:3px}td.n{padding-left:14px;font-weight:700;white-space:nowrap}td.r{padding-left:14px;color:#a9a69e;font-size:14px}
.gains{margin:28px 0;display:grid;grid-template-columns:repeat(auto-fit,minmax(200px,1fr));gap:14px}.gains div{background:#1c1d20;border:1px solid #2a2c30;border-radius:8px;padding:14px}
.gains b{display:block;font-size:26px;color:#e4b765}pre{background:#1c1d20;border:1px solid #2a2c30;border-radius:8px;padding:14px;overflow:auto;font-size:13px;color:#cfccc4}
</style></head><body><main><h1>Zeal Benchmark</h1>
<p class="sys">Zeal $(Esc $version) &middot; $(Esc $sys.CPU) &middot; $(Esc $sys.GPU) &middot; $(Esc $sys.RAM) &middot; $(Esc $sys.OS)</p>
<table>$barRows</table>
<div class="gains"><div><b>$(Pct $gVulkan)</b>Stock DXVK over Direct3D 9</div><div><b>$(Pct $gCordite)</b>Cordite settings over stock DXVK</div><div><b>$(Pct $gSpeed)</b>Zeal engine speed-ups on top of that</div><div><b>$(Pct $gTotal)</b>Zeal's Vulkan option over Direct3D 9</div></div>
<pre>$(Esc ($lines -join "`n"))</pre></main></body></html>
"@
$page = Join-Path $outDir "results-$stamp.html"
Set-Content -Path $page -Value $html -Encoding UTF8
Ok "Saved: $txt"
Ok "Saved: $page"
# One file to send: the results, this PC's details and what every run wrote.
$zip = $null
if (-not $NoDetails) {
  try {
    Copy-Item $txt (Join-Path $dataDir "results.txt") -Force
    $zip = Join-Path $outDir "zeal-benchmark-$stamp.zip"
    # Written entry by entry with forward slashes, so it unpacks the same on every system.
    Add-Type -AssemblyName System.IO.Compression; Add-Type -AssemblyName System.IO.Compression.FileSystem
    if (Test-Path $zip) { Remove-Item $zip -Force }
    $archive = [System.IO.Compression.ZipFile]::Open($zip, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
      $root = (Resolve-Path $dataDir).Path.TrimEnd('\', '/')
      foreach ($f in @(Get-ChildItem $dataDir -Recurse -File)) {
        $name = $f.FullName.Substring($root.Length + 1).Replace('\', '/')
        [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $f.FullName, $name)
      }
    } finally { $archive.Dispose() }
    Write-Host ""
    Write-Host "  SEND THIS FILE: $zip" -ForegroundColor Yellow
    Note "It holds the results, this PC's hardware and settings, and what the game measured in every run."
    Note "No account name, password or list of your files is in it. It is plain text inside: look if you like."
  } catch { Warn "The details file could not be made: $($_.Exception.Message)" }
}
if ($OnWindows) {
  try { Set-Clipboard -Value ($lines -join "`r`n"); Note "The results are also on your clipboard: paste them anywhere to share." } catch { }
  try { Start-Process $page } catch { }
  if ($zip -and (Test-Path $zip)) { try { Start-Process explorer.exe -ArgumentList ("/select,`"{0}`"" -f $zip) } catch { } }
}
