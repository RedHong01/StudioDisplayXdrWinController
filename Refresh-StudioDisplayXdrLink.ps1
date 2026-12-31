[CmdletBinding()]
param(
    [switch]$Elevate,
    [switch]$RestartFallbackMonitor,
    [switch]$RestartAppleUsb4Router,
    [switch]$Force,
    [int]$SettleSeconds = 5,
    [string]$LogPath
)

# Makes Windows detect the XDR again and restores its 5K mode. The steps are a scan for devices, a restart of the
# monitor device if Windows uses the generic identity (-RestartFallbackMonitor) and a restart of the display's USB4
# router (-RestartAppleUsb4Router). They end as soon as Windows lists 5K60, unless -Force asks for all of them.
# Exit codes: 0 Windows lists 5K60, 1 the run with administrator rights could not start, 2 5K60 is still missing,
# 3 administrator rights are missing.

$scriptRoot = $PSScriptRoot
. (Join-Path $scriptRoot "StudioDisplayProcess.ps1")
. (Join-Path $scriptRoot "StudioDisplayState.ps1")
. (Join-Path $scriptRoot "StudioDisplayHid.ps1")
. (Join-Path $scriptRoot "StudioDisplayXdrLinkCycle.ps1")
$ErrorActionPreference = "Continue" # StudioDisplayHid.ps1 sets it to Stop.

if (-not $LogPath) {
    $reportsRoot = Join-Path $scriptRoot "reports"
    New-Item -ItemType Directory -Force -Path $reportsRoot -ErrorAction SilentlyContinue | Out-Null
    $LogPath = Join-Path $reportsRoot ("StudioDisplayXdrLinkRefresh-{0}.log" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
}

function Write-RefreshLog {
    param([string]$Message)

    $line = "{0} {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"), $Message
    Write-Host $line
    Add-StudioDisplayLogLine -Path $LogPath -Line $line -MaximumBytes ([long]::MaxValue)
}

function Get-RefreshConnection {
    try { return Get-StudioDisplayConnectionSnapshot }
    catch { Write-RefreshLog "Windows gave no display layout: $($_.Exception.Message)" }
}

# Logs the video mode and returns whether Windows lists 5K60 for the XDR.
function Test-RefreshVideoMode {
    param([string]$When)

    $mode = Get-StudioDisplayModeState -Connection (Get-RefreshConnection)
    Write-RefreshLog "State ${When}: $($mode.Summary)."
    return $mode.Has5K60Enumerated
}

function Invoke-LinkRefreshStep {
    $log = { param($Message) Write-RefreshLog $Message }

    $null = Invoke-StudioDisplayXdrCyclePnp -Action scan-devices -Log $log
    Start-Sleep -Seconds $SettleSeconds
    if ((Test-RefreshVideoMode -When "after the device scan") -and -not $Force) { return }

    if ($RestartFallbackMonitor) {
        $identity = Get-StudioDisplayMonitorIdentity -Connection (Get-RefreshConnection)
        if ($identity.IsFallback) {
            $null = Invoke-StudioDisplayXdrCyclePnp -Action restart-device -InstanceId $identity.InstanceId -Log $log
            Start-Sleep -Seconds $SettleSeconds
            $null = Invoke-StudioDisplayXdrCyclePnp -Action scan-devices -Log $log
            Start-Sleep -Seconds $SettleSeconds
            if ((Test-RefreshVideoMode -When "after the monitor restart") -and -not $Force) { return }
        }
        else { Write-RefreshLog "The monitor device needs no restart: $($identity.Summary)." }
    }

    if ($RestartAppleUsb4Router) {
        try { $router = Get-StudioDisplayXdrRouter }
        catch {
            Write-RefreshLog $_.Exception.Message
            return
        }
        Write-RefreshLog "Restarting the display's USB4 router. Its picture, sound and camera drop out for some seconds."
        $null = Invoke-StudioDisplayXdrCyclePnp -Action restart-device -InstanceId $router.InstanceId -Log $log
        Start-Sleep -Seconds ([Math]::Max($SettleSeconds + 5, 10))
        $null = Invoke-StudioDisplayXdrCyclePnp -Action scan-devices -Log $log
        Start-Sleep -Seconds $SettleSeconds
        $deadline = (Get-Date).AddSeconds(30)
        while (-not (Get-RefreshConnection).StudioAvailable -and (Get-Date) -lt $deadline) { Start-Sleep -Seconds 1 }
        $null = Test-RefreshVideoMode -When "after the router restart"
    }
}

function Restore-RefreshVideoMode {
    # Without the XDR, the repair would have only the built-in panel to work on.
    if (-not (Get-RefreshConnection).StudioAvailable) {
        Write-RefreshLog "Windows shows no XDR, so its 5K mode cannot be restored now."
        return
    }

    Write-RefreshLog "Restoring the XDR-only desktop and the 5K mode."
    $output = @(& (Resolve-StudioDisplayPowerShellExe) -NoProfile -ExecutionPolicy Bypass `
            -File (Join-Path $scriptRoot "Repair-StudioDisplayExternalMode.ps1") `
            -Topology External -AppleDisplayProfile StudioDisplayXDR `
            -ExpectedWidth 5120 -ExpectedHeight 2880 -ExpectedRefreshRate 60 -RefreshRate 60 `
            -SkipSafetyMode -RequireExternalOnly -PreserveActiveHdr 2>&1)
    $exitCode = $LASTEXITCODE
    foreach ($line in $output) { Write-RefreshLog "Mode repair: $line" }
    Write-RefreshLog "Mode repair exit code: $exitCode"
}

$isAdministrator = Test-IsAdministrator
Write-RefreshLog "Studio Display XDR link refresh started. Elevated=$isAdministrator Force=$Force"

if ($Elevate -and -not $isAdministrator) {
    $arguments = @(
        "-LogPath", "`"$LogPath`"", "-SettleSeconds", $SettleSeconds
        if ($RestartFallbackMonitor) { "-RestartFallbackMonitor" }
        if ($RestartAppleUsb4Router) { "-RestartAppleUsb4Router" }
        if ($Force) { "-Force" }
    )
    try {
        $process = Start-StudioDisplayScript -Path $PSCommandPath -Arguments $arguments -Elevated -ErrorAction Stop
        $null = $process.Handle # Windows PowerShell reports an exit code only if the handle was opened in time.
        $process.WaitForExit()
    }
    catch {
        Write-RefreshLog "The refresh could not start with administrator rights: $($_.Exception.Message)"
        exit 1
    }
    Write-RefreshLog "The refresh with administrator rights returned $($process.ExitCode)."
    exit $process.ExitCode
}

if (-not (Test-RefreshVideoMode -When "at the start") -or $Force) {
    if (-not $isAdministrator) {
        Write-RefreshLog "Restarting devices needs administrator rights. Run this script again with -Elevate."
        exit 3
    }
    Invoke-LinkRefreshStep
}
Restore-RefreshVideoMode

if (Test-RefreshVideoMode -When "at the end") { exit 0 }
Write-RefreshLog "Windows still does not list 5120x2880@60 for the XDR. Connect it directly to a Thunderbolt or USB4 port, or disconnect it from power for a moment."
exit 2
