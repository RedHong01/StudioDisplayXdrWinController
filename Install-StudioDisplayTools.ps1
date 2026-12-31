[CmdletBinding()]
param(
    [switch]$SkipManager,
    [switch]$SkipBrightnessUtility,
    [switch]$SkipBrightnessKeyBridge,
    [switch]$SkipAutoStart,
    [switch]$SkipStartNow
)

$ErrorActionPreference = "Stop"

if ($SkipBrightnessUtility) {
    Write-Host "-SkipBrightnessUtility is kept for compatibility; the upstream studio-brightness auto-start utility is no longer installed by default."
}
if ($SkipBrightnessKeyBridge) {
    Write-Host "-SkipBrightnessKeyBridge is kept for compatibility; the brightness-key bridge now runs only as a controller worker."
}

if ($SkipManager) {
    Write-Warning "Skipped the integrated controller. No standalone brightness, HDR, or hot-plug automation will be installed."
}
else {
    & (Join-Path $PSScriptRoot "Install-StudioDisplayManager.ps1") -SkipAutoStart:$SkipAutoStart -SkipStartNow:$SkipStartNow
}

Write-Host "Studio Display XDR Win Controller installation finished."
