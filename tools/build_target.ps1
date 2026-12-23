param(
    [Parameter(Mandatory=$true)][ValidateSet('windows','android')][string]$Target,
    [switch]$Full,
    [switch]$FastFull,
    [switch]$FastDev,
    [switch]$NoPackage,
    [int]$Threads = 0,
    [switch]$Arm64Only,
    [switch]$RepairCache,
    [switch]$SkipCI,
    [switch]$ForceCI,
    [switch]$NoProgressWindow
)

$ErrorActionPreference = 'Stop'
$RepoRoot = Split-Path -Parent $PSScriptRoot
Set-Location $RepoRoot
. (Join-Path $PSScriptRoot 'build_common.ps1')

# Keep desktop/IDE responsive while compiling (preserve Idle if caller launched in ultra-low-CPU mode)
try {
    $curProc = [System.Diagnostics.Process]::GetCurrentProcess()
    if ($curProc.PriorityClass -ne [System.Diagnostics.ProcessPriorityClass]::Idle) {
        $curProc.PriorityClass = [System.Diagnostics.ProcessPriorityClass]::BelowNormal
    }
} catch {}

if ($FastDev) {
    $NoPackage = $true
    $SkipCI = $true
    if ($Target -eq 'android') { $Arm64Only = $true }
}

if ($Threads -le 0) {
    try {
        $cs = Get-CimInstance Win32_ComputerSystem
        $logical = [int]$cs.NumberOfLogicalProcessors
        $ramGb = [double]$cs.TotalPhysicalMemory / 1GB
        $Threads = $logical - 2
        # Cap auto-threads on <=20 GB machines so parallel clang++/cl.exe workers do not OOM during giant .cpp compilation
        if ($Target -eq 'android' -and $ramGb -le 20 -and $Threads -gt 6) { $Threads = 6 }
        elseif ($Target -eq 'windows' -and $ramGb -le 20 -and $Threads -gt 8) { $Threads = 8 }
    } catch { $Threads = if ($Target -eq 'android') { 6 } else { 8 } }
    if ($Threads -lt 4) { $Threads = 4 }
}

$LogDir = Join-Path $RepoRoot 'export\release'
if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }

# Read current version tag
$ver = 'v4.1.2'
$mmPath = Join-Path $RepoRoot 'source\states\MainMenuState.hx'
if (Test-Path $mmPath) {
    $mmTxt = Get-Content $mmPath -Raw
    if ($mmTxt -match "ulisegasVersion\s*:\s*String\s*=\s*['""]([^'""]+)['""]") {
        $ver = $matches[1].Trim()
    }
}

$StateFile  = Join-Path $LogDir "build_state_${Target}.json"
$WinLog     = Join-Path $LogDir 'build_windows_local.log'
$AndLog     = Join-Path $LogDir 'build_android_local.log'
$StartedUtc = [DateTime]::UtcNow.ToString('o')
$ExpectedSec = if ($Target -eq 'windows') { 110 } elseif ($FastFull) { 35 } else { 200 }

if ($Target -eq 'windows' -and (Test-Path $WinLog)) { Remove-Item $WinLog -Force -ErrorAction SilentlyContinue }
if ($Target -eq 'android' -and (Test-Path $AndLog)) { Remove-Item $AndLog -Force -ErrorAction SilentlyContinue }

function Update-BuildState([string]$Status, [string]$Phase, [string]$Detail, [string]$Err = '') {
    $obj = @{
        mode            = $Target
        version         = $ver
        status          = $Status
        phase           = $Phase
        detail          = $Detail
        error           = $Err
        startedUtc      = $StartedUtc
        expectedSeconds = $ExpectedSec
        winLog          = $WinLog
        winPkgLog       = ''
        andLiteLog      = $AndLog
        andFullLog      = ''
    }
    $json = $obj | ConvertTo-Json -Compress
    [System.IO.File]::WriteAllText($StateFile, $json, [System.Text.UTF8Encoding]::new($false))
}

function Load-LimeAndroidEnv() {
    $limeCfg = Join-Path $env:USERPROFILE '.lime\config.xml'
    if (Test-Path $limeCfg) {
        $xmlText = Get-Content $limeCfg -Raw
        if (-not $env:JAVA_HOME -and ($xmlText -match 'JAVA_HOME"\s+value="([^"]+)"')) {
            $env:JAVA_HOME = $Matches[1]
        }
        if (-not $env:ANDROID_HOME -and ($xmlText -match 'ANDROID_SDK"\s+value="([^"]+)"')) {
            $env:ANDROID_HOME = $Matches[1]
            $env:ANDROID_SDK_ROOT = $Matches[1]
        }
    }
}

if ($RepairCache -and -not $FastFull) {
    Update-BuildState 'running' "build_$Target" 'Scanning .hxcpp_cache for 0-byte objects...'
    Repair-HxcppZeroByteCache $Target | Out-Null
}

Update-BuildState 'running' "build_$Target" "Preparing $Target build ($Threads threads)..."

if (-not $NoProgressWindow) {
    Start-UnifiedBuildUi -ToolsDir $PSScriptRoot -LogDir $LogDir -ParentPid $PID
}

$activeLogFile = if ($Target -eq 'windows') { $WinLog } else { $AndLog }
$currentPhase = "build_$Target"
$lastAttempts = 1

try {
    if (-not $SkipCI -and -not $FastFull -and (-not $NoPackage -or $ForceCI)) {
        $ciScript = Join-Path $PSScriptRoot 'run_ci.ps1'
        $ciLog = Join-Path $LogDir "ci_prebuild_$Target.log"
        if (Test-Path $ciScript) {
            $currentPhase = 'ci'
            Update-BuildState 'running' 'ci' 'Running parallel pre-build CI (smart cache + type-checks)...'
            $ciArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $ciScript)
            if ($ForceCI) { $ciArgs += '-Force' }
            $prevCiEAP = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            & powershell.exe @ciArgs 2>&1 | Tee-Object -FilePath $ciLog
            $ciRc = $LASTEXITCODE
            $ErrorActionPreference = $prevCiEAP
            if ($ciRc -ne 0) {
                $activeLogFile = $ciLog
                throw "Pre-build CI failed (exit $ciRc). Full combined report saved to $ciLog"
            }
        }
    }

    $env:HXCPP_COMPILE_THREADS = "$Threads"
    $env:HXCPP_CACHE_MB = '16384'
    $env:HXCPP_NO_DEBUG_LINK = '1'
    $env:GRADLE_OPTS = '-Dorg.gradle.daemon=true -Xmx4g'
    # Prevent legacy Boehm GC (Neko 2.3.x) parallel-marker SuspendThread/ACCESS_VIOLATION crashes on Windows
    if (-not $env:GC_MARKERS) { $env:GC_MARKERS = '1' }
    if (-not $env:GC_INITIAL_HEAP_SIZE) { $env:GC_INITIAL_HEAP_SIZE = '67108864' }

    if ($Target -eq 'windows') {
        $flags = @('run', 'lime', 'build', 'windows', '-release', "-DHXCPP_COMPILE_THREADS=$Threads", '-DFULL_ASSETS')
        if ($NoPackage) { $flags += '-Dno_package' }
        if ($FastDev) { $flags += '-Dfast_dev' }
        if (Get-Process -Name 'UliEngine' -ErrorAction SilentlyContinue) {
            Stop-Process -Name 'UliEngine' -Force -ErrorAction SilentlyContinue
            Start-Sleep -Milliseconds 300
        }
        if (-not $env:HAXELIB_PATH -and -not (Test-Path (Join-Path $env:USERPROFILE '.haxelib')) -and (Test-Path 'C:\HaxeToolkit\haxe\lib')) { $env:HAXELIB_PATH = 'C:\HaxeToolkit\haxe\lib' }

        $currentPhase = 'build_windows'
        $activeLogFile = $WinLog
        $winBuildStart = Get-Date
        Update-BuildState 'running' 'build_windows' "Compiling Windows $ver ($Threads threads)..."
        $monWin = Invoke-MonitoredBuildProcess -FilePath 'haxelib' -Arguments $flags -LogFile $WinLog -WorkingDirectory $RepoRoot -ForTarget 'windows' -MaxAttempts 3 -StallTimeoutSec 180 -ZeroCpuStallSec 90 -OnStatus {
            param($att, $maxAtt, $kind, $msg)
            $script:lastAttempts = $att
            if ($kind -in @('stalled', 'retrying')) {
                Update-BuildState 'running' 'build_windows' $msg
            } elseif ($att -gt 1) {
                Update-BuildState 'running' 'build_windows' "Compiling Windows $ver (Attempt $att/$maxAtt)..."
            }
        }
        $rc = $monWin.exitCode
        $lastAttempts = $monWin.attempts
        $usedLinkRecovery = $false
        if ($rc -ne 0) {
            # Link recovery: ONLY if Haxe actually regenerated Build.xml during THIS build run (never link stale objs from an earlier build!)
            $objDir = Join-Path $RepoRoot 'export\release\windows\obj'
            $buildXmlPath = Join-Path $objDir 'Build.xml'
            $binExe = Join-Path $RepoRoot 'export\release\windows\bin\UliEngine.exe'
            $buildXmlFresh = (Test-Path $buildXmlPath) -and ((Get-Item $buildXmlPath).LastWriteTime -ge $winBuildStart)
            if ($buildXmlFresh -and -not (Select-String -Path $WinLog -Pattern '^\s*ERROR\s' -Quiet -ErrorAction SilentlyContinue)) {
                for ($lk = 1; $lk -le 3 -and $rc -ne 0; $lk++) {
                    Update-BuildState 'running' 'build_windows' "Link recovery $lk/3 (final link only)..."
                    $outName = if ($lk -eq 1) { 'ApplicationMain' } else { "ApplicationMain_r$lk" }
                    $mainExe = Join-Path $objDir "$outName.exe"
                    Remove-Item $mainExe -Force -ErrorAction SilentlyContinue
                    Push-Location $objDir
                    try {
                        $linkOut = & haxelib run hxcpp Build.xml -Dwindows -DHXCPP_M64 -Dno_console "-DHXCPP_COMPILE_THREADS=$Threads" "-DHAXE_OUTPUT_FILE=$outName" 2>&1
                        $linkOut | Select-Object -Last 3 | Add-Content -Path $WinLog
                    } finally { Pop-Location }
                    if (Test-Path $mainExe) {
                        Copy-Item $mainExe $binExe -Force
                        $usedLinkRecovery = $true
                        $rc = 0
                    } else { Start-Sleep -Seconds 5 }
                }
            }
        }
        if ($rc -ne 0) { throw "Windows build failed with exit $rc. See $WinLog" }

        $currentPhase = 'post_windows'
        $binIco = Join-Path $RepoRoot 'export\release\windows\bin\icon.ico'
        $binExe = Join-Path $RepoRoot 'export\release\windows\bin\UliEngine.exe'
        $objMainExe = Join-Path $RepoRoot 'export\release\windows\obj\ApplicationMain.exe'
        $icoSanitized = $false
        if (Test-Path $binIco) {
            $sanOut = (& python -c "import tools.package_build as pb; print('1' if pb.sanitize_windows_ico(pb.BIN_DIR / 'icon.ico') else '0')" 2>$null | Select-Object -Last 1)
            if ($sanOut -and $sanOut.Trim() -eq '1') { $icoSanitized = $true }
        }
        if ($usedLinkRecovery -or $icoSanitized -or (Test-Path $binIco)) {
            if ($icoSanitized -and -not $usedLinkRecovery -and (Test-Path $objMainExe)) {
                Copy-Item $objMainExe $binExe -Force
            }
            $limePath = (& haxelib path lime 2>$null | Select-Object -First 1)
            if ($limePath) {
                $rvi = Join-Path (Split-Path ($limePath.TrimEnd('\','/')) -Parent) 'templates\bin\ReplaceVistaIcon.exe'
                if ((Test-Path $rvi) -and (Test-Path $binIco) -and (Test-Path $binExe)) {
                    Update-BuildState 'running' 'post_windows' 'Embedding app icon (ReplaceVistaIcon)...'
                    & $rvi $binExe $binIco '1' | Out-Null
                }
            }
        }
        Update-BuildState 'running' 'post_windows' 'Applying 32 MB PE stack reserve...'
        & python -c "import tools.package_build as pb; pb.patch_exe_stack(pb.BIN_DIR / 'UliEngine.exe')" 2>&1 | Out-Host
        if (Test-Path 'tools\__pycache__') { Remove-Item -Recurse -Force 'tools\__pycache__' }

        Clear-BuildErrorReport -LogDir $LogDir -Target $Target
        Update-BuildState 'done' 'done' 'Windows build ready: export\release\windows\bin\UliEngine.exe'
    } else {
        Remove-Item Env:ULI_ANDROID_ARM64_ONLY -ErrorAction SilentlyContinue
        $andBinDir = Join-Path $RepoRoot 'export\release\android\bin'
        $andAssets = Join-Path $andBinDir 'app\src\main\assets'
        $andApks   = Join-Path $andBinDir 'app\build\outputs\apk'
        $jniSrc    = Join-Path $andBinDir 'app\src\main\jniLibs'
        $so64      = Join-Path $jniSrc 'arm64-v8a\libApplicationMain.so'
        $so32      = Join-Path $jniSrc 'armeabi-v7a\libApplicationMain.so'
        $wantEd    = 'FULL'
        $edStamp   = Join-Path $andAssets '.uli_edition'
        $prevEd    = if (Test-Path $edStamp) { (Get-Content $edStamp -Raw).Trim() } else { '' }

        if ($FastFull -and (Test-Path $so64) -and (Test-Path $so32)) {
            # Zero-C++-rebuild Android FULL assembly reusing already-compiled LITE jniLibs (~25s!)
            Update-BuildState 'running' 'build_android' 'Fast FULL Android assembly (reusing compiled jniLibs)...'
            $jniBak = Join-Path $RepoRoot 'export\release\android\_jniLibs_bak'
            if (Test-Path $jniBak) { Remove-Item -Recurse -Force $jniBak }
            Copy-Item -Recurse -Force $jniSrc $jniBak
            if ($prevEd -ne 'FULL' -and (Test-Path $andAssets)) { Remove-Item $andAssets -Recurse -Force }
            if (Test-Path $andApks) { Remove-Item $andApks -Recurse -Force }

            $prevEAP = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            & haxelib run lime update android -release -DFULL_ASSETS 2>&1 | Tee-Object -FilePath $AndLog
            $rc = $LASTEXITCODE
            $ErrorActionPreference = $prevEAP
            if (Test-Path $jniSrc) { Remove-Item -Recurse -Force $jniSrc }
            Copy-Item -Recurse -Force $jniBak $jniSrc
            Remove-Item -Recurse -Force $jniBak
            if ($rc -ne 0) { throw "lime update android FULL failed ($rc)" }
            if (Test-Path $andAssets) { Set-Content -Path $edStamp -Value 'FULL' -NoNewline }

            Update-BuildState 'running' 'opt_assets_android' 'Optimizing Android assets for 32-bit APK compatibility...'
            & python tools/optimize_android_assets.py 2>&1 | Out-Host
            if ($LASTEXITCODE -ne 0) { throw "Android asset optimization failed ($LASTEXITCODE)" }

            Load-LimeAndroidEnv
            Update-BuildState 'running' 'gradle_android' 'Assembling FULL APK via Gradle daemon...'
            $prevEAP2 = $ErrorActionPreference
            $ErrorActionPreference = 'Continue'
            Push-Location $andBinDir
            & .\gradlew.bat assembleDebug --build-cache "--max-workers=$Threads" 2>&1 | Tee-Object -FilePath $AndLog -Append
            $rc = $LASTEXITCODE
            Pop-Location
            $ErrorActionPreference = $prevEAP2
            if ($rc -ne 0) { throw "Android FULL gradle assembly failed ($rc). See $AndLog" }
        } else {
            # Only wipe assets/ when switching between LITE and FULL so Gradle caches UP-TO-DATE assets on incremental builds!
            if ($prevEd -ne $wantEd -and (Test-Path $andAssets)) { Remove-Item $andAssets -Recurse -Force }
            if (Test-Path $andApks) { Remove-Item $andApks -Recurse -Force }

            $flags = @('run', 'lime', 'build', 'android', '-release', "-DHXCPP_COMPILE_THREADS=$Threads", '-DFULL_ASSETS')
            if ($Arm64Only) { $flags += '-Dandroid_arm64_only' }
            if ($FastDev) { $flags += '-Dfast_dev' }
            if (-not $env:HAXELIB_PATH -and -not (Test-Path (Join-Path $env:USERPROFILE '.haxelib')) -and (Test-Path 'C:\HaxeToolkit\haxe\lib')) { $env:HAXELIB_PATH = 'C:\HaxeToolkit\haxe\lib' }

            $preBuildUtc = [DateTime]::UtcNow
            $currentPhase = 'build_android'
            $activeLogFile = $AndLog
            Update-BuildState 'running' 'build_android' "Compiling Android $ver (armv7 + arm64, $Threads threads)..."
            $monAnd = Invoke-MonitoredBuildProcess -FilePath 'haxelib' -Arguments $flags -LogFile $AndLog -WorkingDirectory $RepoRoot -ForTarget 'android' -MaxAttempts 3 -StallTimeoutSec 180 -ZeroCpuStallSec 90 -OnStatus {
                param($att, $maxAtt, $kind, $msg)
                $script:lastAttempts = $att
                if ($kind -in @('stalled', 'retrying')) {
                    Update-BuildState 'running' 'build_android' $msg
                } elseif ($att -gt 1) {
                    Update-BuildState 'running' 'build_android' "Compiling Android $ver (Attempt $att/$maxAtt)..."
                }
            }
            $rc = $monAnd.exitCode
            $lastAttempts = $monAnd.attempts
            if ($rc -ne 0) {
                $so64Fresh = (Test-Path $so64) -and ((Get-Item $so64).LastWriteTimeUtc -ge $preBuildUtc)
                $so32Fresh = $Arm64Only -or ((Test-Path $so32) -and ((Get-Item $so32).LastWriteTimeUtc -ge $preBuildUtc))
                if ($so64Fresh -and $so32Fresh -and (Test-Path (Join-Path $andBinDir 'gradlew.bat'))) {
                    Update-BuildState 'running' 'gradle_android' 'Assembling Android APK via gradlew.bat...'
                    Load-LimeAndroidEnv
                    $prevEAP2 = $ErrorActionPreference
                    $ErrorActionPreference = 'Continue'
                    Push-Location $andBinDir
                    & .\gradlew.bat assembleDebug --build-cache "--max-workers=$Threads" 2>&1 | Tee-Object -FilePath $AndLog -Append
                    $rc = $LASTEXITCODE
                    Pop-Location
                    $ErrorActionPreference = $prevEAP2
                }
                if ($rc -ne 0) { throw "Android build failed with exit $rc (fresh .so: 64=$so64Fresh, 32=$so32Fresh). See $AndLog" }
            }
            if (Test-Path $andAssets) { Set-Content -Path $edStamp -Value $wantEd -NoNewline }

            Update-BuildState 'running' 'opt_assets_android' 'Optimizing Android assets for 32-bit APK compatibility...'
            $optOut = & python tools/optimize_android_assets.py 2>&1
            $optOut | Out-Host
            if ($LASTEXITCODE -ne 0) { throw "Android asset optimization failed ($LASTEXITCODE)" }
            if (($optOut -join "`n") -match 'updated=([1-9]\d*)' -and (Test-Path (Join-Path $andBinDir 'gradlew.bat'))) {
                Update-BuildState 'running' 'gradle_android' 'Repacking APK with optimized assets...'
                Load-LimeAndroidEnv
                $prevEAP3 = $ErrorActionPreference
                $ErrorActionPreference = 'Continue'
                Push-Location $andBinDir
                & .\gradlew.bat assembleDebug --build-cache "--max-workers=$Threads" 2>&1 | Tee-Object -FilePath $AndLog -Append
                $rc = $LASTEXITCODE
                Pop-Location
                $ErrorActionPreference = $prevEAP3
                if ($rc -ne 0) { throw "Android gradle repack failed ($rc). See $AndLog" }
            }
        }

        $rawApk = Join-Path $andBinDir 'app\build\outputs\apk\debug\UliEngine-debug.apk'
        if (-not (Test-Path $rawApk)) {
            $found = Get-ChildItem $andBinDir -Recurse -Filter '*.apk' | Select-Object -First 1
            if ($found) { $rawApk = $found.FullName }
        }
        if (-not (Test-Path $rawApk)) { throw 'Android APK output not found!' }

        $outApk = Join-Path $RepoRoot "export\release\android\UliEngine.apk"
        Copy-Item $rawApk $outApk -Force

        Update-BuildState 'running' 'optimize_apk' "Optimizing & aligning UliEngine.apk..."
        & python tools/optimize_apk.py $outApk 2>&1 | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "APK optimization failed ($LASTEXITCODE)" }

        Clear-BuildErrorReport -LogDir $LogDir -Target $Target
        Update-BuildState 'done' 'done' "Android APK ready: $outApk"
    }
}
catch {
    $errMsg = "$_"
    $rep = Write-BuildErrorReport -LogDir $LogDir -Target $Target -Phase $currentPhase -Summary $errMsg -LogPath $activeLogFile -ExitCode 1 -Attempts $lastAttempts
    Write-Host "[BUILD ERROR REPORT] Saved easy-to-read summary -> $rep"
    Update-BuildState 'failed' 'failed' 'Build failed.' "$errMsg (Report: build_error_latest.txt)"
    throw
}
