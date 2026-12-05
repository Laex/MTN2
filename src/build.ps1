# Build MTN2 via RAD Studio MSBuild
param(
    [ValidateSet('Debug', 'Release')]
    [string]$Config = 'Debug',
    [ValidateSet('Win32', 'Win64')]
    [string]$Platform = 'Win64',
    # Release version (e.g. 0.3.2 or v0.3.2, from the git tag; a development
    # build adds a build number: 0.3.2.57). Stamped into the
    # exe's version resource, which is what MTN2 reports and the updater compares.
    # Empty: keep the version written in MTN2.dproj.
    [string]$Version = '',
    # Development build: the version is tools\dev-version.ps1 (the last
    # release plus the commits since its tag). Ignored when -Version is given.
    [switch]$Dev,
    # A Debug build also builds and installs the samples\plugins demo plugins
    # (every one whose toolchain is found), so they are there for testing. A
    # Release build never does; -NoSamples skips them in a Debug build too.
    [switch]$NoSamples
)

$ErrorActionPreference = 'Stop'
if ($Dev -and -not $Version) {
    $Version = (& (Join-Path $PSScriptRoot 'tools\dev-version.ps1')) | Select-Object -Last 1
}
$Studio = 'C:\Program Files (x86)\Embarcadero\Studio\37.0'
$RsVars = Join-Path $Studio 'bin\rsvars.bat'
$Project = Join-Path $PSScriptRoot 'MTN2.dproj'
$Rc = Join-Path $PSScriptRoot 'MTN2.rc'

if (-not (Test-Path $RsVars)) {
    throw "rsvars.bat not found: $RsVars"
}

$ExeCandidates = @(
    [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\bin\win64\MTN2.exe')),
    [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "$Platform\$Config\MTN2.exe"))
)

$WasRunning = $false
$RunningProcs = @(Get-Process -Name 'MTN2' -ErrorAction SilentlyContinue | Where-Object {
    $_.Path -and ($ExeCandidates -contains [System.IO.Path]::GetFullPath($_.Path))
})
if ($RunningProcs.Count -gt 0) {
    $WasRunning = $true
    foreach ($Proc in $RunningProcs) {
        Write-Host "Stopping running MTN2.exe (PID $($Proc.Id))..."
        Stop-Process -Id $Proc.Id -Force
        $Proc.WaitForExit(5000) | Out-Null
    }
}

# MTN2.res: the icon (msbuild adds the version info); MTN2.dres: every embedded asset.
$BuildResources = Join-Path $PSScriptRoot 'tools\build-resources.ps1'
& $BuildResources -Rc $Rc -Out (Join-Path $PSScriptRoot 'MTN2.res')
& $BuildResources -Rc (Join-Path $PSScriptRoot 'MTN2Resource.rc') -Out (Join-Path $PSScriptRoot 'MTN2.dres')

$VerProps = ''
if ($Version) {
    if ($Version -notmatch '^v?(\d+)\.(\d+)\.(\d+)(?:\.(\d+))?$') {
        throw "Version must look like 1.2.3, v1.2.3 or 1.2.3.45, got '$Version'"
    }
    $Major, $Minor, $Patch = $Matches[1], $Matches[2], $Matches[3]
    # The 4th number is the build of a development build (0 for a release);
    # the version resource stores each number in 16 bits.
    $Build = if ($Matches[4]) { [int]$Matches[4] } else { 0 }
    if ($Build -gt 65535) {
        throw "Build number $Build does not fit the version resource (max 65535)"
    }
    $Plain = "$Major.$Minor.$Patch"
    if ($Build -gt 0) { $Plain = "$Plain.$Build" }
    # ';' separates properties on the msbuild command line -- escape it.
    $Keys = ("CompanyName=MTN2;FileDescription=MTN2;FileVersion=$Major.$Minor.$Patch.$Build;InternalName=MTN2;" +
        "LegalCopyright=;LegalTrademarks=;OriginalFilename=MTN2.exe;ProgramID=com.embarcadero.MTN2;" +
        "ProductName=Modern Terminal Navigator 2;ProductVersion=$Plain;Comments=v$Plain") -replace ';', '%3B'
    $VerProps = "/p:VerInfo_IncludeVerInfo=true /p:VerInfo_MajorVer=$Major /p:VerInfo_MinorVer=$Minor " +
        "/p:VerInfo_Release=$Patch /p:VerInfo_Build=$Build `"/p:VerInfo_Keys=$Keys`""
}

$Cmd = @"
call "$RsVars" && msbuild "$Project" /p:Config=$Config /p:Platform=$Platform $VerProps /t:Build /v:m
"@
cmd /c $Cmd
if ($LASTEXITCODE -ne 0) { throw "msbuild failed with $LASTEXITCODE" }

$Exe = $ExeCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $Exe) {
    throw "Output not found. Tried: $($ExeCandidates -join ', ')"
}

# TPluginLoader scans <ExeDir>\plugins\<id>\ on startup.
$PluginsOut = Join-Path (Split-Path $Exe -Parent) 'plugins'
$PluginsSrc = Join-Path $PSScriptRoot 'plugins'
$PluginDcu = Join-Path $PSScriptRoot 'dcu'
$CoreDir = (Join-Path $PSScriptRoot 'Core') + ';' + (Join-Path $PSScriptRoot 'Platform\Windows')
New-Item -ItemType Directory -Force -Path $PluginsOut | Out-Null
New-Item -ItemType Directory -Force -Path $PluginDcu | Out-Null
# Plugins are built with dcc64 directly (not msbuild): mirror MTN2.dproj's
# Release / Debug settings so the DLLs match the exe they ship with.
$PluginSwitches = if ($Config -eq 'Release') {
    '-DRELEASE -$O+ -$D- -$L- -$Y-'
} else {
    '-DDEBUG -$O- -$D+ -$L+ -$W+ -V'
}

Get-ChildItem -Path $PluginsSrc -Directory | ForEach-Object {
    $Name = $_.Name
    $Src = $_.FullName
    $Dest = Join-Path $PluginsOut $Name
    New-Item -ItemType Directory -Force -Path $Dest | Out-Null

    Get-ChildItem -Path $Src -Filter '*.dpr' -File -ErrorAction SilentlyContinue | ForEach-Object {
        $PluginCmd = @"
call "$RsVars" && dcc64 -B $PluginSwitches -U"$CoreDir;$Src;$Src\Windows" -N"$PluginDcu" -E"$Dest" -NSSystem;System.Win;Winapi;System.IOUtils "$($_.FullName)"
"@
        cmd /c $PluginCmd
        if ($LASTEXITCODE -ne 0) { throw "$Name compile failed: $LASTEXITCODE ($($_.Name))" }
        Write-Host "OK: compiled $($_.Name) -> $Dest"
    }

    # Screensaver modules (savers\*.dpr) go to <plugin>\savers.
    $SaversSrc = Join-Path $Src 'savers'
    if (Test-Path $SaversSrc) {
        $SaversDest = Join-Path $Dest 'savers'
        New-Item -ItemType Directory -Force -Path $SaversDest | Out-Null
        Get-ChildItem -Path $SaversSrc -Filter '*.dpr' -File | ForEach-Object {
            $SaverCmd = @"
call "$RsVars" && dcc64 -B $PluginSwitches -U"$CoreDir;$SaversSrc;$SaversSrc\sharks" -N"$PluginDcu" -E"$SaversDest" -NSSystem;System.Win;Winapi;System.IOUtils "$($_.FullName)"
"@
            cmd /c $SaverCmd
            if ($LASTEXITCODE -ne 0) { throw "$Name saver compile failed: $LASTEXITCODE ($($_.Name))" }
            Write-Host "OK: compiled $($_.Name) -> $SaversDest"
        }
    }

    if (Test-Path (Join-Path $Src 'Cargo.toml')) {
        if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
            $CargoBin = Join-Path $env:USERPROFILE '.cargo\bin'
            if (Test-Path (Join-Path $CargoBin 'cargo.exe')) { $env:PATH = "$CargoBin;$env:PATH" }
        }
        $Cargo = Get-Command cargo -ErrorAction SilentlyContinue
        if ($Cargo) {
            Push-Location $Src
            try {
                # Outside the source tree when a cache folder is configured
                # (tools\cache-dir.ps1), so a clean checkout does not rebuild it.
                $BuildCache = & (Join-Path $PSScriptRoot 'tools\cache-dir.ps1')
                $CargoTarget = if ($BuildCache) { Join-Path $BuildCache "cargo-target\$Name" } else { Join-Path $Src 'target' }
                $env:CARGO_TARGET_DIR = $CargoTarget
                rustup target add wasm32-unknown-unknown | Out-Null
                cargo build --target wasm32-unknown-unknown --release
                if ($LASTEXITCODE -ne 0) { throw "$Name cargo build failed: $LASTEXITCODE" }
                $RelWasm = Join-Path $CargoTarget 'wasm32-unknown-unknown\release'
                $Built = Get-ChildItem $RelWasm -Filter '*.wasm' -File -ErrorAction SilentlyContinue |
                    Where-Object { $_.Name -notlike '*.d.wasm' } |
                    Select-Object -First 1
                if ($Built) {
                    Copy-Item $Built.FullName (Join-Path $Src 'plugin.wasm') -Force
                }
                Write-Host "OK: built $Name plugin.wasm"
            } finally {
                Pop-Location
            }
        } elseif (-not (Test-Path (Join-Path $Src 'plugin.wasm'))) {
            Write-Host "WARN: cargo not found and $Name\plugin.wasm missing"
        }
    }

    Get-ChildItem -Path $Src -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in '.json', '.wat', '.wasm', '.md' } |
        ForEach-Object {
            Copy-Item $_.FullName (Join-Path $Dest $_.Name) -Force
        }
    # The plugin's language packs (resource\<locale>\strings.json, help\).
    $PluginRes = Join-Path $Src 'resource'
    if (Test-Path $PluginRes) { Copy-Item $PluginRes $Dest -Recurse -Force }
    Write-Host "OK: staged $Name -> $Dest"
}

# The PDF viewer plugin draws pages with PDFium (tools\fetch-pdfium.ps1).
$PdfiumDir = Join-Path $PSScriptRoot 'tools\pdfium'
if (-not (Test-Path (Join-Path $PdfiumDir 'pdfium.dll'))) {
    try { & (Join-Path $PSScriptRoot 'tools\fetch-pdfium.ps1') | Out-Null }
    catch { Write-Host "WARN: pdfium.dll download failed: $_" }
}
if (Test-Path (Join-Path $PdfiumDir 'pdfium.dll')) {
    $PdfDest = Join-Path $PluginsOut 'mtn.pdf'
    New-Item -ItemType Directory -Force -Path $PdfDest | Out-Null
    Copy-Item (Join-Path $PdfiumDir 'pdfium.dll') $PdfDest -Force
    foreach ($Lic in 'LICENSE', 'licenses') {
        if (Test-Path (Join-Path $PdfiumDir $Lic)) {
            Copy-Item (Join-Path $PdfiumDir $Lic) (Join-Path $PdfDest ('PDFIUM-' + $Lic)) -Recurse -Force
        }
    }
    Write-Host "OK: staged pdfium.dll"
} else {
    Write-Host "WARN: pdfium.dll not found; PDF pages are shown as text (run src/tools/fetch-pdfium.ps1)"
}

# Native 7z:// needs a replaceable x64 7z.dll (LGPL, gitignored; packaged by package-release.ps1).
$Dest7z = Join-Path $PluginsOut 'mtn.7z\7z.dll'
$7zCandidates = @($env:MTN2_7Z_DLL,
    'C:\Program Files\7-Zip\7z.dll',
    'C:\Program Files\Far Manager\Plugins\ArcLite\7z.dll')
$7zSrc = $7zCandidates | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if ($7zSrc) {
    Copy-Item $7zSrc $Dest7z -Force
    # The SFX module for "Make self-extracting archive" sits next to 7z.dll.
    $SfxSrc = Join-Path (Split-Path $7zSrc -Parent) '7z.sfx'
    if (Test-Path $SfxSrc) { Copy-Item $SfxSrc (Join-Path (Split-Path $Dest7z -Parent) '7z.sfx') -Force }
    Write-Host "OK: staged 7z.dll from $7zSrc"
} elseif (-not (Test-Path $Dest7z)) {
    Write-Host "WARN: 7z.dll not found; drop an x64 copy into $(Split-Path $Dest7z) for 7z:// to work"
}

# The network plugin speaks its protocols through libcurl (see tools\stage-curl.ps1).
# A Release build gets the official curl build (downloaded once); other builds may use what the machine has.
& (Join-Path $PSScriptRoot 'tools\stage-curl.ps1') -Dest (Join-Path $PluginsOut 'mtn.net') -Fetch:($Config -eq 'Release')

# The macro plugin runs Lua 5.5 through lua55.dll (see tools\stage-lua.ps1).
& (Join-Path $PSScriptRoot 'tools\stage-lua.ps1') -Dest (Join-Path $PluginsOut 'mtn.lua')

# MTN2 renders through Skia (FMX.Skia, GlobalUseSkia): the exe does not start
# without sk4d.dll next to it. The IDE deploys it; a command-line build must.
$SkiaArch = if ($Platform -eq 'Win64') { 'win64' } else { 'win32' }
$SkiaBin = if ($Platform -eq 'Win64') { 'bin64' } else { 'bin' }
$SkiaDll = @((Join-Path $Studio "Redist\$SkiaArch\sk4d.dll"), (Join-Path $Studio "$SkiaBin\sk4d.dll")) |
    Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $SkiaDll) { throw "sk4d.dll not found under $Studio (Redist\$SkiaArch or $SkiaBin)" }
Copy-Item $SkiaDll (Join-Path (Split-Path $Exe -Parent) 'sk4d.dll') -Force
Write-Host "OK: staged sk4d.dll from $SkiaDll"

$WasmtimeDll = $env:MTN2_WASMTIME_DLL
if (-not $WasmtimeDll) {
    $WasmtimeDll = Join-Path $PSScriptRoot 'tools\wasmtime\wasmtime.dll'
    if (-not (Test-Path $WasmtimeDll)) {
        try { & (Join-Path $PSScriptRoot 'tools\fetch-wasmtime.ps1') | Out-Null }
        catch { Write-Host "WARN: wasmtime.dll download failed: $_" }
    }
}
if ($WasmtimeDll -and (Test-Path $WasmtimeDll)) {
    Copy-Item $WasmtimeDll (Join-Path (Split-Path $Exe -Parent) 'wasmtime.dll') -Force
    Write-Host "OK: staged wasmtime.dll"
} else {
    Write-Host "WARN: wasmtime.dll not found; WASM plugins skipped (run src/tools/fetch-wasmtime.ps1)"
}

if ($Config -ne 'Release' -and -not $NoSamples) {
    try { & (Join-Path $PSScriptRoot '..\samples\build-samples.ps1') -Install }
    catch { Write-Host "WARN: samples build failed: $_" }
}

# The text files a package carries sit next to the exe: "Open changelog" after
# an update opens the CHANGELOG of the program folder (CHANGELOG.md or the
# translation CHANGELOG.<language>.md), so a build from a
# checkout must refresh it too.
foreach ($Doc in 'CHANGELOG.md', 'CHANGELOG.ru.md', 'THIRD-PARTY.md', 'LICENSE') {
    $DocSrc = Join-Path $PSScriptRoot "..\$Doc"
    if (Test-Path $DocSrc) { Copy-Item $DocSrc (Split-Path $Exe -Parent) -Force }
}

Write-Host "OK: $Exe"

if ($WasRunning) {
    Write-Host "Starting $Exe..."
    Start-Process -FilePath $Exe -WorkingDirectory (Split-Path $Exe -Parent) -WindowStyle Normal
}
