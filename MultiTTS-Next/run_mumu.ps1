param(
    [switch]$SkipInstall,
    [switch]$RunUnitTests,
    [string]$Device = '127.0.0.1:16384',
    [string]$GradlePath,
    [string]$AdbPath = $env:MULTITTS_ADB_PATH
)

$ErrorActionPreference = "Continue"
$Root = Split-Path -Parent $PSScriptRoot
$LogPath = Join-Path $PSScriptRoot "build_out.log"
$Sdk = $env:ANDROID_HOME
if (-not $Sdk) { $Sdk = $env:ANDROID_SDK_ROOT }
if (-not $Sdk) {
    $SdkCandidates = @(Join-Path $Root '.android-sdk')
    if ($env:LOCALAPPDATA) { $SdkCandidates += Join-Path $env:LOCALAPPDATA 'Android/Sdk' }
    $Sdk = $SdkCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Container } | Select-Object -First 1
}
if ($Sdk) {
    $env:ANDROID_HOME = $Sdk
    $env:ANDROID_SDK_ROOT = $Sdk
}
if (-not $env:ANDROID_USER_HOME -and (Test-Path -LiteralPath "$Root/.android-home" -PathType Container)) {
    $env:ANDROID_USER_HOME = Join-Path $Root '.android-home'
}
if (-not $env:GRADLE_USER_HOME -and (Test-Path -LiteralPath "$Root/.gradle-home" -PathType Container)) {
    $env:GRADLE_USER_HOME = Join-Path $Root '.gradle-home'
}

if (-not $GradlePath) {
    $LocalGradle = Join-Path $Root '.gradle-dist/gradle-8.11.1/bin/gradle.bat'
    if (Test-Path -LiteralPath $LocalGradle -PathType Leaf) {
        $GradlePath = $LocalGradle
    } else {
        $GradlePath = (Get-Command gradle.bat -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    }
}
if (-not $GradlePath) { throw 'Gradle 8.11.1 was not found. Set -GradlePath or add Gradle to PATH.' }
$Gradle = (Resolve-Path -LiteralPath $GradlePath -ErrorAction Stop).Path

if (-not $SkipInstall) {
    if (-not $AdbPath -and $Sdk) {
        $SdkAdb = Join-Path $Sdk 'platform-tools/adb.exe'
        if (Test-Path -LiteralPath $SdkAdb -PathType Leaf) { $AdbPath = $SdkAdb }
    }
    if (-not $AdbPath) {
        $AdbPath = (Get-Command adb.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source
    }
    if (-not $AdbPath) { throw 'ADB was not found. Set -AdbPath or install Android SDK Platform-Tools.' }
    $Adb = (Resolve-Path -LiteralPath $AdbPath -ErrorAction Stop).Path
}

function Write-Log([string]$msg) {
    $ts = (Get-Date).ToString("HH:mm:ss")
    Add-Content -Path $LogPath -Value "[$ts] $msg" -Encoding utf8
}

Set-Content -Path $LogPath -Value "=== MultiTTS-Next Build Started ===" -Encoding utf8

Push-Location $PSScriptRoot
try {
    Write-Log ">>> Building MultiTTS-Next Debug APK..."
    $Tasks = @(':app:assembleDebug')
    if ($RunUnitTests) { $Tasks += ':core:model:test', ':app:testDebugUnitTest' }
    & $Gradle @Tasks --no-daemon --console=plain 2>&1 | ForEach-Object {
        Add-Content -Path $LogPath -Value "$_" -Encoding utf8
    }
    if ($LASTEXITCODE -ne 0) {
        Write-Log "BUILD_FAILED exit=$LASTEXITCODE"
        exit 1
    }

    $Apk = "$PSScriptRoot\app\build\outputs\apk\debug\app-debug.apk"
    if (-not (Test-Path -LiteralPath $Apk -PathType Leaf)) {
        Write-Log "APK_MISSING $Apk"
        exit 1
    }
    if ($SkipInstall) {
        Write-Log ">>> APK ready at $Apk"
        exit 0
    }
    if ($Device -match ':') {
        Write-Log ">>> Connecting MuMu ADB ($Device)..."
        & $Adb connect $Device 2>&1 | ForEach-Object { Add-Content -Path $LogPath -Value "$_" -Encoding utf8 }
    }
    Write-Log ">>> Installing $Apk ..."
    & $Adb -s $Device install -r $Apk 2>&1 | ForEach-Object { Add-Content -Path $LogPath -Value "$_" -Encoding utf8 }
    if ($LASTEXITCODE -ne 0) {
        Write-Log "INSTALL_FAILED exit=$LASTEXITCODE"
        exit 1
    }
    Write-Log ">>> Launching com.multitts.next/.MainActivity ..."
    & $Adb -s $Device shell am start -W -n com.multitts.next/.MainActivity 2>&1 | ForEach-Object { Add-Content -Path $LogPath -Value "$_" -Encoding utf8 }
    if ($LASTEXITCODE -ne 0) {
        Write-Log "LAUNCH_FAILED exit=$LASTEXITCODE"
        exit 1
    }
    Write-Log ">>> Done!"
} finally {
    Pop-Location
}
