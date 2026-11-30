# Measure the figures of the "Performance" section of README*.md.
#
#   ./src/build.ps1 -Config Release          # the program that is measured
#   ./src/tools/measure.ps1                  # core timings and the window
#   ./src/tools/measure.ps1 -SkipGui         # core timings only
#   ./src/tools/measure.ps1 -Root D:\Temp\mtn2-bench
#
# -Root is where the test data (about 1.4 GB) is created and removed again
# (-Keep leaves it for the next run); put it on the drive to be measured.
# Core timings: src\tools\bench\Bench.dpr, built here with release switches.
# Window figures: bin\win64\MTN2.exe with a settings folder of its own
# (MTN2_CONFIG_DIR), so the user's settings are neither read nor written.
# MTN2 hands a second start over to the running copy, so close it first.
param(
    [string]$Root = (Join-Path ([IO.Path]::GetTempPath()) 'mtn2-bench'),
    [int]$Runs = 10,
    [switch]$SkipGui,
    [switch]$Keep
)
$ErrorActionPreference = 'Stop'
$Src = Split-Path $PSScriptRoot -Parent
$RsVars = 'C:\Program Files (x86)\Embarcadero\Studio\37.0\bin\rsvars.bat'
$Exe = Join-Path $Src '..\bin\win64\MTN2.exe'
$Out = Join-Path $PSScriptRoot 'bench\dcu'
$Bench = Join-Path $Out 'Bench.exe'

if (-not $SkipGui) {
    if (-not (Test-Path $Exe)) { throw "$Exe not found; run src\build.ps1 -Config Release first" }
    if (Get-Process MTN2 -ErrorAction SilentlyContinue) { throw 'Close MTN2 first (or use -SkipGui)' }
}

New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Units = (Join-Path $Src 'Core') + ';' + (Join-Path $Src 'Platform\Windows')
$Compile = "call `"$RsVars`" >nul && dcc64 -B -Q -DRELEASE -`$O+ -`$D- -`$L- -`$Y- -U`"$Units`" " +
    "-N`"$Out`" -E`"$Out`" -NSSystem;System.Win;Winapi;System.IOUtils `"$(Join-Path $PSScriptRoot 'bench\Bench.dpr')`""
cmd /c $Compile
if ($LASTEXITCODE -ne 0) { throw 'Bench did not compile' }

$Results = [ordered]@{}
function Invoke-Bench([string]$Scenario) {
    $Lines = & $Bench $Scenario $Root
    if ($LASTEXITCODE -ne 0) { throw "Bench $Scenario failed" }
    foreach ($Line in $Lines) {
        $Name, $Value = $Line -split '=', 2
        $Results[$Name] = [double]::Parse($Value, [Globalization.CultureInfo]::InvariantCulture)
    }
}

$Marker = Join-Path $Root 'complete.txt'
if (-not (Test-Path $Marker)) {
    if (Test-Path $Root) { throw "$Root exists but holds no complete test data; remove it or pick another -Root" }
    New-Item -ItemType Directory -Force -Path $Root | Out-Null
    Write-Host "Creating test data in $Root ..."
    Invoke-Bench 'gen'
    Set-Content $Marker 'ok'
}

foreach ($Scenario in 'list10k', 'list100k', 'zip', 'findname', 'findtext', 'bigfile') {
    Write-Host "Measuring $Scenario ..."
    Invoke-Bench $Scenario
}

if (-not $SkipGui) {
    Add-Type @'
using System; using System.Runtime.InteropServices;
public static class BenchWindow {
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
  [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
  [DllImport("gdi32.dll")] static extern uint GetPixel(IntPtr dc, int x, int y);
  // True once the left panel shows the blue background of the default theme.
  public static bool PanelsDrawn(IntPtr h) {
    RECT r; if (!GetWindowRect(h, out r)) return false;
    IntPtr dc = GetDC(IntPtr.Zero);
    uint c = GetPixel(dc, r.L + (r.R - r.L) / 4, r.T + (r.B - r.T) / 2);
    ReleaseDC(IntPtr.Zero, dc);
    uint red = c & 0xFF, green = (c >> 8) & 0xFF, blue = (c >> 16) & 0xFF;
    return red < 40 && green < 40 && blue > 120;
  }
  struct RECT { public int L, T, R, B; }
  // The visible top-level window of the process that is large enough to be the main one.
  public static IntPtr Main(uint pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows(delegate(IntPtr h, IntPtr l) {
      uint p; GetWindowThreadProcessId(h, out p); RECT r;
      if (p == pid && IsWindowVisible(h) && GetWindowRect(h, out r) && r.R - r.L > 200 && r.B - r.T > 200) {
        found = h; return false; }
      return true; }, IntPtr.Zero);
    return found;
  }
  public static void Close(IntPtr h) { PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero); }
}
'@
    [void][BenchWindow]::SetProcessDPIAware()
    $Config = Join-Path $Root 'config'
    $Saved = Join-Path $Root 'config-saved'
    Remove-Item $Config, $Saved -Recurse -Force -ErrorAction SilentlyContinue
    $Empty = Join-Path $Root 'empty'
    New-Item -ItemType Directory -Force -Path $Config, $Empty | Out-Null
    $OldConfig = $env:MTN2_CONFIG_DIR
    $env:MTN2_CONFIG_DIR = $Config

    # Every start reads the same settings and session.
    function Start-Mtn([string]$Folder) {
        if (Test-Path $Saved) {
            Remove-Item $Config -Recurse -Force
            Copy-Item $Saved $Config -Recurse
        }
        $Watch = [Diagnostics.Stopwatch]::StartNew()
        $Process = Start-Process $Exe -ArgumentList "`"$Folder`"" -WorkingDirectory $Empty -PassThru
        while (($Window = [BenchWindow]::Main($Process.Id)) -eq [IntPtr]::Zero) {
            if ($Process.HasExited -or $Watch.Elapsed.TotalSeconds -gt 60) { throw 'MTN2 showed no window' }
            Start-Sleep -Milliseconds 5
        }
        $WindowMs = $Watch.Elapsed.TotalMilliseconds
        while (-not [BenchWindow]::PanelsDrawn($Window)) {
            if ($Process.HasExited -or $Watch.Elapsed.TotalSeconds -gt 60) {
                $Process.Kill()
                throw 'The panels did not appear (is the window covered?)'
            }
            Start-Sleep -Milliseconds 5
        }
        [pscustomobject]@{ Process = $Process; Window = $Window; WindowMs = $WindowMs
            PanelsMs = $Watch.Elapsed.TotalMilliseconds }
    }
    function Stop-Mtn($Started) {
        [BenchWindow]::Close($Started.Window)
        if (-not $Started.Process.WaitForExit(10000)) {
            $Started.Process.Kill()
            $Started.Process.WaitForExit()
            Write-Host 'WARN: MTN2 did not close by itself and was ended'
        }
    }
    function Get-PrivateMB([int]$Id) {
        (Get-CimInstance Win32_PerfRawData_PerfProc_Process -Filter "IDProcess=$Id").WorkingSetPrivate / 1MB
    }
    function Get-Median($Values) {
        $Sorted = @($Values | Sort-Object)
        ($Sorted[[math]::Floor(($Sorted.Count - 1) / 2)] + $Sorted[[math]::Ceiling(($Sorted.Count - 1) / 2)]) / 2
    }

    try {
        Write-Host "Measuring the window ($Runs starts) ..."
        # The first start writes the settings and fills the file cache.
        $S = Start-Mtn $Empty; Start-Sleep 5; Stop-Mtn $S
        Copy-Item $Config $Saved -Recurse
        $Times = foreach ($I in 1..$Runs) {
            $S = Start-Mtn $Empty
            $S
            Start-Sleep 2
            Stop-Mtn $S
        }
        $Results['window_shown_ms'] = Get-Median $Times.WindowMs
        $Results['window_panels_ms'] = Get-Median $Times.PanelsMs

        Write-Host 'Measuring memory and idle CPU time ...'
        $S = Start-Mtn $Empty
        Start-Sleep 15
        $Results['window_memory_mb'] = Get-PrivateMB $S.Process.Id
        $S.Process.Refresh()
        $Before = $S.Process.TotalProcessorTime
        Start-Sleep 60
        $S.Process.Refresh()
        # Share of one logical processor.
        $Results['window_idle_cpu_percent'] = ($S.Process.TotalProcessorTime - $Before).TotalSeconds / 60 * 100
        Stop-Mtn $S

        $S = Start-Mtn (Join-Path $Root 'list100k')
        Start-Sleep 15
        $Results['window_memory_100k_mb'] = Get-PrivateMB $S.Process.Id
        Stop-Mtn $S
    }
    finally {
        $env:MTN2_CONFIG_DIR = $OldConfig
    }
}

$Results.GetEnumerator() | ForEach-Object { '{0,-26} {1,12:0.###}' -f $_.Key, $_.Value }

if (-not $Keep) { Remove-Item $Root -Recurse -Force }
