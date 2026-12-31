[CmdletBinding()]
param(
    [string]$TaskName = "Studio Display XDR Win Controller Auto Repair",
    [string]$AppName = "Studio Display XDR Win Controller",
    [string]$InstallRoot = $PSScriptRoot,
    [string]$UserSid, # of the user who wants the task
    [switch]$Quiet
)

$ErrorActionPreference = "Stop"

. (Join-Path $PSScriptRoot "StudioDisplayProcess.ps1")

$autoRepairPath = Join-Path $InstallRoot "Invoke-StudioDisplayAutoRepair.ps1"
$reportsRoot = Join-Path $InstallRoot "reports"
$logPath = Join-Path $reportsRoot "StudioDisplayAutoRepairTaskRegistration.log"

# Tasks of earlier versions. They keep administrator rights for a script that no longer exists.
$legacyTaskNames = @("StudioDisplayHotPlugHdrRecovery")

New-Item -ItemType Directory -Force -Path $reportsRoot -ErrorAction SilentlyContinue | Out-Null

function Write-RegistrationLog {
    param([string]$Message)

    $line = "{0} {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"), $Message
    Add-Content -LiteralPath $logPath -Value $line -Encoding utf8 -ErrorAction SilentlyContinue
    if (-not $Quiet) {
        Write-Host $line
    }
}

Write-RegistrationLog "Auto repair task registration started. TaskName=$TaskName InstallRoot=$InstallRoot Elevated=$(Test-IsAdministrator)"

if (-not (Test-Path -LiteralPath $autoRepairPath)) {
    Write-RegistrationLog "Auto repair launcher is missing: $autoRepairPath"
    exit 1
}

if (-not (Test-IsAdministrator)) {
    Write-RegistrationLog "Registration requires administrator token. Launch this script through UAC or an elevated PowerShell window."
    exit 5
}

# Whoever has no administrator rights can give Windows the password of somebody else. The task would then belong to that
# account, and the user could neither see nor start it.
if ($UserSid -and $UserSid -ne [Security.Principal.WindowsIdentity]::GetCurrent().User.Value) {
    Write-RegistrationLog "The permission was given by another account, so the task was not registered."
    exit 6
}

foreach ($legacyTaskName in $legacyTaskNames) {
    if (Get-ScheduledTask -TaskPath '\' -TaskName $legacyTaskName -ErrorAction SilentlyContinue) {
        Unregister-ScheduledTask -TaskPath '\' -TaskName $legacyTaskName -Confirm:$false
        Write-RegistrationLog "Removed the task of an earlier version: $legacyTaskName"
    }
}

$existingTask = Get-ScheduledTask -TaskPath '\' -TaskName $TaskName -ErrorAction SilentlyContinue
if (Test-StudioDisplayRepairTask -Task $existingTask -ScriptPath $autoRepairPath) {
    Write-RegistrationLog "Existing repair task verified."
    exit 0
}

$action = New-ScheduledTaskAction -Execute (Resolve-StudioDisplayPowerShellExe) -WorkingDirectory $InstallRoot `
    -Argument "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$autoRepairPath`""
$principal = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 15) `
    -Priority 4 `
    -MultipleInstances IgnoreNew

Register-ScheduledTask `
    -TaskName $TaskName `
    -Action $action `
    -Principal $principal `
    -Settings $settings `
    -Description "$AppName on-demand elevated repair for Thunderbolt hot-plug 5K/HDR/brightness recovery." `
    -Force | Out-Null

Write-RegistrationLog "Auto repair task registered successfully."

exit 0
