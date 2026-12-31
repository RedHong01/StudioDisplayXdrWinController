[CmdletBinding()]
param(
    [string]$Reason = "scheduled hot-plug HDR repair",
    [switch]$ValidateOnly
)

# Started by the elevated scheduled task when the tray finds 5K60, HDR or the brightness missing. It checks whether
# a repair can help now, runs Repair-StudioDisplayIntegrated.ps1 if so and records the result. -ValidateOnly only
# reads the state.
# Exit codes: 0 everything works, 1 error, 2 no 5K60, 3 no HDR, 5 brightness is not readable, 6 something is missing
# (-ValidateOnly), 7 the display has to be connected again or Windows restarted first, 8 put off because the displays
# changed, Windows gave no clear answer or another repair is running.

$scriptRoot = $PSScriptRoot
$reportsRoot = Join-Path $scriptRoot "reports"
$repairScript = Join-Path $scriptRoot "Repair-StudioDisplayIntegrated.ps1"
$logPath = Join-Path $reportsRoot ("StudioDisplayAutoIntegratedRepair-{0}.log" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
$launcherLog = Join-Path $reportsRoot "StudioDisplayAutoRepairTask.log"
$taskStartedAt = Get-Date

. (Join-Path $scriptRoot "StudioDisplayProcess.ps1")
. (Join-Path $scriptRoot "StudioDisplayHid.ps1")
. (Join-Path $scriptRoot "StudioDisplayRepairStatus.ps1")
. (Join-Path $scriptRoot "StudioDisplaySettings.ps1")
$ErrorActionPreference = "Continue" # StudioDisplayHid.ps1 sets it to Stop.
New-Item -ItemType Directory -Force -Path $reportsRoot -ErrorAction SilentlyContinue | Out-Null

function Write-AutoRepairLog {
    param([string]$Message)

    Add-StudioDisplayLogLine -Path $launcherLog -Line ("{0} {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"), $Message)
}

function New-AutoRepairOutcome {
    param([int]$ExitCode, [string]$Reason, [string]$Detail = "")

    [pscustomobject]@{ ExitCode = $ExitCode; Reason = $Reason; Detail = $Detail }
}

# Reads the state of the display. Windows and the brightness interface can need a moment, so a missing answer is
# asked for again. -UntilReady also waits for the state itself to become good.
function Get-AutoRepairState {
    param([int]$TimeoutSeconds, [switch]$UntilReady)

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($true) {
        $state = Get-StudioDisplayRuntimeState
        $answered = $state.ModeKnown -and $state.HdrKnown -and $state.BrightnessOk
        if ((Test-AutoRepairReady -State $state) -or ($answered -and -not $UntilReady) -or (Get-Date) -ge $deadline) { return $state }
        Start-Sleep -Milliseconds 500
    }
}

function Test-AutoRepairVideoReady {
    param([Parameter(Mandatory = $true)][object]$State)

    return [bool]($State.Current5K -and $State.FiveK60Enumerated)
}

# HDR that the user has switched off is not missing. The task cannot be told so by the tray that starts it, therefore it
# reads the settings itself.
function Test-AutoRepairHdrOff { return [bool](Get-StudioDisplaySettings -Root $scriptRoot).HdrOffByUser }

function Test-AutoRepairReady {
    param([Parameter(Mandatory = $true)][object]$State)

    return [bool]($State.Ready -or ($State.ExternalOnly -and $State.BrightnessOk -and (Test-AutoRepairVideoReady -State $State) -and (Test-AutoRepairHdrOff)))
}

# Returns why no repair should run now, or nothing if one should.
function Get-AutoRepairObstacle {
    param([Parameter(Mandatory = $true)][object]$State, [AllowNull()][object]$Hold, [AllowNull()][object]$Request)

    $videoReady = Test-AutoRepairVideoReady -State $State
    if (-not $State.ExternalOnly) { return New-AutoRepairOutcome 8 "LayoutChanged" $State.Detail }
    if (Test-AutoRepairReady -State $State) { return New-AutoRepairOutcome 0 "AlreadyReady" }
    # The rebuild for HDR needs the XDR as the only external display, even if the other one is dark. 5K60 does not.
    if ($videoReady -and $State.HdrUnsupported -and -not $State.Connection.CanSwitch -and -not (Test-AutoRepairHdrOff)) { return New-AutoRepairOutcome 8 "LayoutChanged" $State.Detail }
    if (Get-StudioDisplayInterruptedRepair -Root $scriptRoot) { return New-AutoRepairOutcome 7 "InterruptedRepair" }

    # After code 3010, only the 5K60 path can be repaired and HDR switched on where Windows supports it.
    if ($Hold -and $videoReady -and -not ($State.HdrSupported -and -not $State.HdrActive)) { return New-AutoRepairOutcome 7 "RestartRequired" }

    # Only a rebuild of the display link has ever brought HDR support back, and it runs once per request.
    if ($videoReady -and $State.HdrUnsupported -and $State.BrightnessOk -and -not $Request) { return New-AutoRepairOutcome 3 "Hdr" }
}

function Save-AutoRepairKnownGoodState {
    param([Parameter(Mandatory = $true)][object]$State, [string]$RepairLog = "", [string]$Step = "")

    try {
        $path = Join-Path $scriptRoot "StudioDisplayKnownGoodState.json"
        if (-not $RepairLog) {
            # No repair was needed this time. Keep what the last successful one did.
            $last = Read-StudioDisplayStateFile -Path $path
            $RepairLog = [string]$last.RepairLog
            $Step = [string]$last.Step
        }
        Write-StudioDisplayStateFile -Path $path -State ([ordered]@{
            Version = 2
            UpdatedAt = (Get-Date).ToString("o")
            Reason = $Reason
            RepairLog = $RepairLog
            Step = $Step
            Monitor = (Get-StudioDisplayMonitorIdentity -Connection $State.Connection).InstanceId
            BrightnessPercent = $State.BrightnessPercent
            ValidationDetail = $State.Detail
        })
    }
    catch { Write-AutoRepairLog "The good state could not be recorded: $($_.Exception.Message)" }
}

function Save-AutoRepairFailureState {
    param([Parameter(Mandatory = $true)][object]$State, [Parameter(Mandatory = $true)][object]$Outcome)

    try {
        $log = if ([IO.File]::Exists($logPath)) { [IO.File]::ReadAllText($logPath) }
        Write-StudioDisplayStateFile -Path (Join-Path $scriptRoot "StudioDisplayLastFailureState.json") -State ([ordered]@{
            Version = 2
            UpdatedAt = (Get-Date).ToString("o")
            Reason = $Reason
            ExitCode = $Outcome.ExitCode
            Classification = $Outcome.Reason
            Detail = $Outcome.Detail
            RepairLog = $logPath
            Current5K = $State.Current5K
            FiveK60Enumerated = $State.FiveK60Enumerated
            HdrSupported = $State.HdrSupported
            HdrActive = $State.HdrActive
            BrightnessOk = $State.BrightnessOk
            BrightnessPercent = $State.BrightnessPercent
            AppleUsbRebootRequired = Test-StudioDisplayRestartEvidence -Text $log
            ValidationDetail = $State.Detail
        })
    }
    catch { Write-AutoRepairLog "The failure could not be recorded: $($_.Exception.Message)" }
}

# Runs the repair and returns its exit code.
function Invoke-AutoRepairWorker {
    param([Parameter(Mandatory = $true)][string[]]$Arguments)

    if (-not [IO.File]::Exists($repairScript)) { throw "$repairScript is missing." }
    & (Resolve-StudioDisplayPowerShellExe) -NoProfile -ExecutionPolicy Bypass -File $repairScript @Arguments | Out-Null
    return $LASTEXITCODE
}

# Returns the result of the repair from its record, which it leaves unfinished if it was ended from outside.
function Get-AutoRepairWorkerOutcome {
    param([int]$ExitCode)

    $run = Get-StudioDisplayRepairRun -Root $scriptRoot
    if ($run.LogPath -eq $logPath -and $run.State -eq "Finished") {
        return New-AutoRepairOutcome $run.ExitCode $run.Reason $run.Detail
    }
    if ($ExitCode -eq 8) { return New-AutoRepairOutcome 8 "Busy" }
    return New-AutoRepairOutcome 1 "Stopped" "The repair ended with exit code $ExitCode."
}

function Save-AutoRepairRun {
    param([Parameter(Mandatory = $true)][object]$Outcome, [switch]$New)

    try {
        Set-StudioDisplayRepairRun -Root $scriptRoot -New:$New -Change @{
            State = "Finished"; LogPath = $logPath; ExitCode = $Outcome.ExitCode; Reason = $Outcome.Reason; Detail = $Outcome.Detail
        }
    }
    catch { Write-AutoRepairLog "The repair record could not be written: $($_.Exception.Message)" }
}

function Invoke-AutoRepair {
    param([DateTime]$TaskStartedAt = (Get-Date))

    if (Test-StudioDisplayMutexHeld -Name "StudioDisplayXdrTargetRefresh") { return New-AutoRepairOutcome 8 "Busy" }

    $state = Get-AutoRepairState -TimeoutSeconds 5
    Write-AutoRepairLog "Before the repair: $($state.Detail)"
    $hold = Get-StudioDisplayRestartHold -Root $scriptRoot
    $request = Get-StudioDisplayNativeHdrRequest -Root $scriptRoot
    $outcome = Get-AutoRepairObstacle -State $state -Hold $hold -Request $request
    if ($outcome) {
        if ($outcome.Reason -eq "AlreadyReady") { Save-AutoRepairKnownGoodState -State $state }
        # The record of the interrupted repair is what keeps the next one waiting.
        if ($outcome.Reason -ne "InterruptedRepair") { Save-AutoRepairRun -Outcome $outcome -New }
        return $outcome
    }

    $hdrOff = Test-AutoRepairHdrOff
    $arguments = @("-Apply", "-RequireConfirmedXdr", "-RestartAppleUsb4Router", "-AutomaticProgress", "-LogPath", $logPath, "-TaskStartedAt", $TaskStartedAt.ToString("o"))
    # The scheduled task ends after 15 minutes. The rebuild for HDR therefore gets a run of its own after the one that
    # brings back 5K60.
    $native = $request -and -not $hdrOff -and (Test-AutoRepairVideoReady -State $state)
    if ($native) { $arguments += "-RecoverXdrNativeHdr" }
    if ($hdrOff) { $arguments += "-SkipHdr" }
    Write-AutoRepairLog "Starting the repair$(if ($native) { " with a rebuild of the display link for HDR, requested by: $($request.Reason)" })."
    $exitCode = Invoke-AutoRepairWorker -Arguments $arguments
    $outcome = Get-AutoRepairWorkerOutcome -ExitCode $exitCode
    if ($outcome.Reason -eq "Busy") { return $outcome }

    # Windows and the display can still settle after a repair that succeeded.
    $succeeded = $outcome.ExitCode -eq 0
    $state = Get-AutoRepairState -TimeoutSeconds $(if ($succeeded) { 20 } else { 2 }) -UntilReady:$succeeded
    Write-AutoRepairLog "After the repair, which returned $($outcome.ExitCode) ($($outcome.Reason)): $($state.Detail)"
    if (Test-AutoRepairReady -State $state) {
        $outcome = New-AutoRepairOutcome 0 "Ready"
        Save-AutoRepairKnownGoodState -State $state -RepairLog $logPath -Step (Get-StudioDisplayRepairRun -Root $scriptRoot).Step
    }
    elseif ($succeeded) { $outcome = Get-StudioDisplayRepairOutcome -State $state -SkipHdr:$hdrOff }

    # While Windows waits for its restart, the failure that showed it must stay on record.
    if ($outcome.ExitCode -notin 0, 8 -and -not $hold) { Save-AutoRepairFailureState -State $state -Outcome $outcome }
    Save-AutoRepairRun -Outcome $outcome
    return $outcome
}

if ($ValidateOnly) {
    # Outside of a try, an error skips only its own statement, and the loop that waits for an answer would never end.
    try {
        $state = Get-AutoRepairState -TimeoutSeconds 5
        $ready = Test-AutoRepairReady -State $state
    }
    catch {
        Write-AutoRepairLog "The check without repair has failed: $($_.Exception.Message)"
        exit 1
    }
    if ($ready) { Save-AutoRepairKnownGoodState -State $state }
    $exitCode = if ($ready) { 0 } else { 6 }
    Write-AutoRepairLog "Check without repair finished with exit code $exitCode. Reason=$Reason $($state.Detail)"
    exit $exitCode
}

Write-AutoRepairLog "Automatic repair started. Reason=$Reason Log=$logPath"
Initialize-StudioDisplayRepairStatus -LogPath $logPath -Mode Automatic
Set-StudioDisplayRepairStatus -Status Running -Percent 2 -Stage "检查自动修复条件" -Description "核对当前外屏路径，并检查 5K60、HDR 和亮度是否已经可用。" -StageId check
try { $outcome = Invoke-AutoRepair -TaskStartedAt $taskStartedAt }
catch { $outcome = New-AutoRepairOutcome 1 "Error" $_.Exception.Message }

Initialize-StudioDisplayRepairStatus -LogPath $logPath -Mode Automatic -ResumeExisting
$text = Get-StudioDisplayRepairOutcomeText -Outcome $outcome
Set-StudioDisplayRepairStatus -Status $text.Status -Percent 0 -Stage $text.Stage -Description $text.Description
Write-AutoRepairLog "Automatic repair finished with exit code $($outcome.ExitCode) ($($outcome.Reason)). $($outcome.Detail)"
Remove-StudioDisplayOldReport -Root $scriptRoot
exit $outcome.ExitCode
