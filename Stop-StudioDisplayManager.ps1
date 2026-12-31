[CmdletBinding()]
param()

# Stops the tray and its workers. Exits with 1 when something is still running afterwards.

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "StudioDisplayProcess.ps1")

$appName = "Studio Display XDR Win Controller"
$toolsRoot = Join-Path $env:LOCALAPPDATA "StudioDisplayTools"
$installRoot = Join-Path $toolsRoot "StudioDisplayManager"

# The tray comes first, because it starts missing workers again.
$components = @("StudioDisplayManager") + @($StudioDisplayWorkers.Keys)
$pidFiles = @($components | ForEach-Object { Join-Path $installRoot "$_.pid" }) + @(
    (Join-Path $installRoot "StudioDisplayPassiveHotplugObserver.pid"),
    (Join-Path $toolsRoot "SystemBrightnessMirror\SystemBrightnessMirrorTray.pid"),
    (Join-Path $toolsRoot "SystemBrightnessMirror\StudioDisplayManager.pid"),
    (Join-Path $toolsRoot "SystemBrightnessMirror\SystemBrightnessMirror.pid"),
    (Join-Path $toolsRoot "BrightnessKeyBridge\BrightnessKeyBridge.pid")
)
$scriptPaths = @($components | ForEach-Object { Join-Path $installRoot "$_.ps1" }) + @(
    (Join-Path $installRoot "Watch-StudioDisplayHotplugAutomation.ps1"),
    (Join-Path $toolsRoot "SystemBrightnessMirror\StudioDisplayManager.ps1"),
    (Join-Path $toolsRoot "SystemBrightnessMirror\SystemBrightnessMirror.ps1"),
    (Join-Path $toolsRoot "SystemBrightnessMirror\BrightnessKeyBridge.ps1"),
    (Join-Path $toolsRoot "BrightnessKeyBridge\BrightnessKeyBridge.ps1")
)

function Test-ControllerRunning {
    $mutexes = @("StudioDisplayManager") + @($StudioDisplayWorkers.Values | ForEach-Object { $_.Mutex })
    return [bool]($mutexes | Where-Object { Test-StudioDisplayMutexHeld -Name $_ })
}

# Returns whether anything was found.
function Stop-ControllerProcesses {
    $found = $false
    foreach ($pidFile in $pidFiles) {
        $process = Get-StudioDisplayPidFileProcess -Path $pidFile
        if ($process) {
            $found = $true
            if (-not (Stop-StudioDisplayProcess -Process $process)) { continue }
        }
        Remove-Item -LiteralPath $pidFile -Force -ErrorAction SilentlyContinue
    }

    # Workers without a pid file.
    try {
        foreach ($process in @(Get-StudioDisplayScriptProcess -Path $scriptPaths)) {
            $found = $true
            Stop-StudioDisplayProcess -Process $process | Out-Null
        }
    }
    catch {
        Write-Warning "$appName could not look for workers without a pid file: $($_.Exception.Message)"
    }
    return $found
}

$wasRunning = Test-ControllerRunning
if (Stop-ControllerProcesses) { $wasRunning = $true }

if ((Test-ControllerRunning) -and -not (Test-IsAdministrator)) {
    Write-Host "$appName runs with administrator rights. Windows asks for approval to stop it."
    try { (Start-StudioDisplayScript -Path $PSCommandPath -Elevated).WaitForExit() }
    catch { Write-Warning "$appName was not stopped: $($_.Exception.Message)" }
}

if (Test-ControllerRunning) {
    Write-Warning "$appName is still running. Stopping it needs administrator rights."
    exit 1
}

# While only the XDR is lit, the brightness mirror may keep the dark built-in panel off its own level.
$hidHelper = Join-Path $installRoot "StudioDisplayHid.ps1"
if (Test-Path -LiteralPath $hidHelper) {
    try {
        . $hidHelper
        if (Get-Command Restore-InternalPanelBrightness -ErrorAction SilentlyContinue) {
            Restore-InternalPanelBrightness | Out-Null
        }
    }
    catch {
        Write-Warning "$appName could not put the built-in panel back to its own brightness: $($_.Exception.Message)"
    }
}

if ($wasRunning) { Write-Host "$appName stopped." }
else { Write-Host "$appName is not running." }
exit 0
