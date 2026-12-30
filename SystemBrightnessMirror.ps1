[CmdletBinding()]
param(
    [switch]$EnableLogging,
    [ValidateRange(1,100)]
    [int]$ExternalOnlyStartupFallbackPercent = 70,
    [ValidateRange(1,100)]
    [int]$StepPercent = 5,
    [switch]$AllowStartupZeroSync
)

$ErrorActionPreference = "Stop"

$mirrorRoot = $PSScriptRoot
$pidFile = Join-Path $mirrorRoot "SystemBrightnessMirror.pid"
$logPath = Join-Path $mirrorRoot "SystemBrightnessMirror.log"
$mutexName = "StudioDisplaySystemBrightnessMirror"
$coordinationRoot = Join-Path $env:LOCALAPPDATA "StudioDisplayTools\Shared"
$suppressionFile = Join-Path $coordinationRoot "BrightnessKeySuppression.txt"
$pollIntervalMilliseconds = 300
$rawInputGraceMilliseconds = 100
$recoveryIntervalMilliseconds = 2000
$brightnessEventSource = 'StudioDisplayInternalBrightness'

Add-Type -AssemblyName System.Management
$hidHelperPath = Join-Path $mirrorRoot "StudioDisplayHid.ps1"
. $hidHelperPath

function Write-Log {
    param([string]$Message)
    if (-not $EnableLogging) {
        return
    }

    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"
    Add-Content -LiteralPath $logPath -Value "$timestamp $Message"
}

function Sync-ManagedPidFile {
    try {
        $existingPid = $null
        if (Test-Path $pidFile) {
            $existingPid = Get-Content -LiteralPath $pidFile -ErrorAction SilentlyContinue | Select-Object -First 1
        }

        if ([string]$existingPid -ne [string]$PID) {
            Set-Content -LiteralPath $pidFile -Value $PID -Encoding ascii -ErrorAction Stop
            Write-Log "System brightness mirror refreshed managed pid file with PID=$PID."
        }
    }
    catch {
        Write-Log "System brightness mirror could not refresh managed pid file: $($_.Exception.Message)"
    }
}

function Get-InternalBrightnessMonitor {
    $monitor = Get-WmiObject -Namespace root\wmi -Class WmiMonitorBrightness |
        Where-Object { $_.Active -eq $true } |
        Select-Object -First 1

    if (-not $monitor) {
        throw "No active internal brightness source was returned by WMI."
    }

    return $monitor
}

function Set-StudioBrightnessToPercent {
    param([int]$Percent)

    if ($Percent -lt 0) { $Percent = 0 }
    if ($Percent -gt 100) { $Percent = 100 }

    Set-StudioDisplayBrightnessPercent -Percent $Percent
}

function Sync-StudioBrightness {
    param(
        [Parameter(Mandatory = $true)]
        [int]$Percent,
        [string]$Reason = "brightness sync",
        [int]$InternalDelta = 0
    )

    try {
        if ($InternalDelta -ne 0) {
            # Give the Raw Input worker first chance to pair this press with its WMI event.
            Start-Sleep -Milliseconds $rawInputGraceMilliseconds
            $hdrBrightness = Get-StudioDisplayHdrSdrBrightness
            # A Raw Input key may have published suppression while the HDR query ran.
            if (Test-DirectBrightnessStep -Delta $InternalDelta) {
                return $true
            }
            $current = if ($null -ne $hdrBrightness) {
                [int]$hdrBrightness.Percent
            } else {
                Get-StudioDisplayBrightnessPercent
            }
            $target = [Math]::Max(0, [Math]::Min(100, $current + [Math]::Sign($InternalDelta) * $StepPercent))
            if ($target -ne $current) {
                if ($null -ne $hdrBrightness) {
                    Set-StudioDisplayHdrSdrBrightness -Percent $target
                    Write-Log "HDR SDR content brightness changed from $current% to $target% during $Reason (internal change: $InternalDelta)."
                } else {
                    Set-StudioBrightnessToPercent -Percent $target
                    Write-Log "Studio Display hardware brightness changed from $current% to $target% during $Reason (internal change: $InternalDelta)."
                }
            }
            return $true
        }

        Set-StudioBrightnessToPercent -Percent $Percent
        Write-Log "Studio Display brightness synced to $Percent% during $Reason."
        return $true
    }
    catch {
        Write-Log "Studio Display sync failed during $Reason at $Percent%: $($_.Exception.Message)"
        return $false
    }
}

function Get-SuppressedDirection {
    if (-not (Test-Path $suppressionFile)) {
        return $null
    }

    try {
        $content = Get-Content -LiteralPath $suppressionFile | Select-Object -First 1
        if (-not $content) {
            return $null
        }

        $parts = $content -split '\|', 2
        if ($parts.Count -ne 2) {
            return $null
        }

        $timestamp = [DateTime]::Parse($parts[0], $null, [System.Globalization.DateTimeStyles]::RoundtripKind)
        if (([DateTime]::UtcNow - $timestamp).TotalMilliseconds -gt 1200) {
            return $null
        }

        return $parts[1]
    }
    catch {
        return $null
    }
}

function Test-DirectBrightnessStep {
    param([int]$Delta)

    $suppressedDirection = Get-SuppressedDirection
    return ($Delta -gt 0 -and $suppressedDirection -eq "up") -or
        ($Delta -lt 0 -and $suppressedDirection -eq "down")
}

$createdNew = $false
$mutex = New-Object System.Threading.Mutex($true, $mutexName, [ref]$createdNew)
if (-not $createdNew) {
    Write-Log "Another system brightness mirror instance is already running; exiting this duplicate instance."
    exit 2
}

Set-Content -LiteralPath $pidFile -Value $PID -Encoding ascii

$registeredBrightnessEvents = $false
try {
    $initialPercent = [int](Get-InternalBrightnessMonitor).CurrentBrightness
    $lastInternalPercent = $initialPercent
    $startupSyncPercent = $initialPercent
    $lastRecoveryAttempt = [DateTime]::UtcNow
    $lastPidRefresh = [DateTime]::UtcNow
    $studioDisplayAvailable = $false
    Write-Log "Initial internal brightness is $initialPercent%."

    if ($initialPercent -eq 0 -and -not $AllowStartupZeroSync) {
        $currentStudioPercent = $null
        try {
            $currentStudioPercent = Get-StudioDisplayBrightnessPercent
        }
        catch {
            Write-Log "Could not read Studio Display brightness before startup zero guard: $($_.Exception.Message)"
        }

        if ($null -ne $currentStudioPercent -and $currentStudioPercent -gt 0) {
            $startupSyncPercent = [int]$currentStudioPercent
            Write-Log "Startup internal brightness is 0%, likely because the internal panel is off. Preserving current Studio Display brightness at $startupSyncPercent%."
        }
        else {
            $startupSyncPercent = $ExternalOnlyStartupFallbackPercent
            Write-Log "Startup internal brightness is 0% and Studio Display brightness is not readable/nonzero. Using safe external startup fallback $startupSyncPercent% instead of syncing 0%."
        }
    }

    if (Sync-StudioBrightness -Percent $startupSyncPercent -Reason "initial startup sync") {
        $studioDisplayAvailable = $true
    } else {
        Write-Log "Studio Display is not ready yet. The mirror will keep retrying until the display reconnects."
    }

    try {
        Register-WmiEvent -Namespace root\wmi -Class WmiMonitorBrightnessEvent -SourceIdentifier $brightnessEventSource | Out-Null
        $registeredBrightnessEvents = $true
        Write-Log "Subscribed to Windows brightness events for $StepPercent percentage-point steps."
    }
    catch {
        Write-Log "Windows brightness event subscription failed; falling back to polling: $($_.Exception.Message)"
    }

    Write-Log "System brightness mirror started."
    while ($true) {
        try {
            $levels = @(if ($registeredBrightnessEvents) {
                Wait-Event -SourceIdentifier $brightnessEventSource -Timeout 1 | Out-Null
                # Preserve individual changes when several presses were queued together.
                $events = @(Get-Event -SourceIdentifier $brightnessEventSource -ErrorAction SilentlyContinue |
                    Sort-Object EventIdentifier)
                if ($events.Count -gt 0) {
                    try {
                        $activeMonitor = Get-InternalBrightnessMonitor
                        foreach ($queued in $events) {
                            $eventData = $queued.SourceEventArgs.NewEvent
                            if ($eventData.Active -and $eventData.InstanceName -eq $activeMonitor.InstanceName) {
                                [int]$eventData.Brightness
                            }
                        }
                    }
                    finally {
                        foreach ($queued in $events) {
                            Remove-Event -EventIdentifier $queued.EventIdentifier -ErrorAction SilentlyContinue
                        }
                    }
                }
            } else {
                [int](Get-InternalBrightnessMonitor).CurrentBrightness
            })
        }
        catch {
            Write-Log "Unable to read internal brightness from WMI: $($_.Exception.Message)"
            Start-Sleep -Milliseconds $pollIntervalMilliseconds
            continue
        }

        $sawBrightnessChange = $false
        foreach ($currentPercent in $levels) {
            $delta = $currentPercent - $lastInternalPercent
            if ($delta -eq 0) { continue }
            $sawBrightnessChange = $true
            $lastInternalPercent = $currentPercent
            if (Test-DirectBrightnessStep -Delta $delta) {
                Write-Log "Internal brightness event $currentPercent% ignored because a direct key step already handled this direction."
                continue
            }

            Write-Log "Internal brightness event: $currentPercent%."
            $lastRecoveryAttempt = [DateTime]::UtcNow
            $studioDisplayAvailable = Sync-StudioBrightness -Percent $lastInternalPercent -Reason "internal brightness change" -InternalDelta $delta
        }

        if (-not $sawBrightnessChange -and -not $studioDisplayAvailable -and
            ([DateTime]::UtcNow - $lastRecoveryAttempt).TotalMilliseconds -ge $recoveryIntervalMilliseconds) {
            $lastRecoveryAttempt = [DateTime]::UtcNow
            $studioDisplayAvailable = Sync-StudioBrightness -Percent $lastInternalPercent -Reason "recovery retry"
            if ($studioDisplayAvailable) {
                Write-Log "Studio Display brightness sync recovered after reconnect."
            }
        }

        if (([DateTime]::UtcNow - $lastPidRefresh).TotalSeconds -ge 5) {
            $lastPidRefresh = [DateTime]::UtcNow
            Sync-ManagedPidFile
        }

        if (-not $registeredBrightnessEvents) {
            Start-Sleep -Milliseconds $pollIntervalMilliseconds
        }
    }
}
finally {
    if ($registeredBrightnessEvents) {
        Unregister-Event -SourceIdentifier $brightnessEventSource -ErrorAction SilentlyContinue
    }
    if (Test-Path $pidFile) {
        Remove-Item -LiteralPath $pidFile -Force
    }

    if ($mutex) {
        $mutex.ReleaseMutex() | Out-Null
        $mutex.Dispose()
    }
}
