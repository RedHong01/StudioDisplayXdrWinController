[CmdletBinding()]
param([switch]$OpenPanel)

# Starts the tray unless it runs already. -OpenPanel is for the entry in the Start menu: the tray then opens the panel, and
# so does one that has been running.

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "StudioDisplayProcess.ps1")
if ($OpenPanel) {
    . (Join-Path $PSScriptRoot "StudioDisplayState.ps1")
    . (Join-Path $PSScriptRoot "StudioDisplayShell.ps1")
}

$appName = "Studio Display XDR Win Controller"
$managerPath = Join-Path $env:LOCALAPPDATA "StudioDisplayTools\StudioDisplayManager\StudioDisplayManager.ps1"
$managerMutexName = "StudioDisplayManager"

if (-not (Test-Path -LiteralPath $managerPath)) {
    throw "$appName is not installed. Run Install-StudioDisplayManager.ps1 first."
}

if (Test-StudioDisplayMutexHeld -Name $managerMutexName) {
    if ($OpenPanel) { Write-StudioDisplayPanelRequest -Root (Split-Path -Parent $managerPath) }
    Write-Host "$appName is already running."
    exit 0
}

Restore-StudioDisplayPriority # A scheduled task may have started this script.
$tray = Start-StudioDisplayScript -Path $managerPath -Sta
$deadline = (Get-Date).AddSeconds(20)
while (-not (Test-StudioDisplayMutexHeld -Name $managerMutexName)) {
    if ($tray.HasExited) { throw "$appName stopped during startup with exit code $($tray.ExitCode)." }
    if ((Get-Date) -ge $deadline) { throw "$appName did not start within 20 seconds." }
    Start-Sleep -Milliseconds 250
}
if ($OpenPanel) { Write-StudioDisplayPanelRequest -Root (Split-Path -Parent $managerPath) }
Write-Host "$appName started."
