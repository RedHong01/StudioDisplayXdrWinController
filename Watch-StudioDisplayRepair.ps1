[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][int]$RepairProcessId,
    [Parameter(Mandatory = $true)][string]$RepairStartedAt,
    [Parameter(Mandatory = $true)][string]$LogPath,
    [string]$TaskStartedAt,
    [switch]$Launch,
    [switch]$WriteBack
)

# Watches over a repair that no longer gets on. The tray has no right to end such a repair, and ending it alone would
# leave the monitor without its settings. The repair starts this script itself, with -Launch: that process only starts
# the real one and ends, so that the guard does not belong to the programs of the repair, which end together with it.
#
# The guard waits for the mutex of the repair. If the repair does not react, it ends the repair, holds the mutex before
# anybody else can take it, has a process of its own (-WriteBack) write back what the repair has changed, completes the
# record and lets the mutex go. If the repair ends by itself, the guard ends at once. A process with administrator
# rights that only keeps the mutex open would make the tray believe that the repair still runs.
# Exit codes: 0; with -WriteBack 0 if nothing is left to be written back, 1 if something is.

$scriptRoot = $PSScriptRoot
. (Join-Path $scriptRoot "StudioDisplayProcess.ps1")
. (Join-Path $scriptRoot "StudioDisplayRepairStatus.ps1")
. (Join-Path $scriptRoot "StudioDisplayXdrFallbackMonitor.ps1")
$ErrorActionPreference = "Continue"
$backupDirectory = Join-Path $scriptRoot "backups\XdrFallbackMonitor"

# How many seconds the guard waits until it ends the repair, or the process that writes back.
$patience = @{
    Asked = 90    # the user has asked the repair to end, and it has not begun to write back
    Writing = 180 # it has begun to write back
    Silent = 840  # neither its log nor its progress has moved. The panel offers to end it after four minutes.
    Task = 660    # the scheduled task has begun. Windows ends that after 15 minutes, and then nothing is written back.
}

function Write-GuardLog {
    param([string]$Message)

    Add-StudioDisplayLogLine -Path $LogPath -Line ("{0} Guard: {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"), $Message) -MaximumBytes ([long]::MaxValue)
}

function ConvertTo-GuardTime {
    param([string]$Text)

    $time = [DateTime]::Parse($Text, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
    if ($time.Kind -eq "Utc") { $time.ToLocalTime() } else { $time }
}

# --- when it is time

function New-GuardWatch {
    $now = Get-Date
    @{
        LookedAt = $now
        HeardAt = $now; Heard = "" # the last time that the repair has written something
        AskedAt = $null; WritingAt = $null
        TaskAt = if ($TaskStartedAt) { ConvertTo-GuardTime $TaskStartedAt }
    }
}

# Returns why the repair has to be ended now, or nothing. The guard looks every second, so a long gap means that the PC
# has slept. Everything is counted from the beginning again then.
function Get-GuardVerdict {
    param([Parameter(Mandatory = $true)][hashtable]$Watch, [object]$Request, [object]$Progress, [object]$Run, [long]$LogLength)

    $now = Get-Date
    if ([Math]::Abs(($now - $Watch.LookedAt).TotalSeconds) -gt 30) {
        foreach ($name in "HeardAt", "AskedAt", "WritingAt", "TaskAt") { if ($Watch[$name]) { $Watch[$name] = $now } }
    }
    $Watch.LookedAt = $now

    $heard = "$LogLength $($Progress.UpdatedAt)"
    if ($heard -ne $Watch.Heard) { $Watch.Heard = $heard; $Watch.HeardAt = $now }
    if (-not $Request) { $Watch.AskedAt = $null } elseif (-not $Watch.AskedAt) { $Watch.AskedAt = $now }
    # A repair that failed goes on with other things after it has written back, and the progress may still show that stage.
    $writing = $Progress.StageId -eq "undo" -and ($Request -or $Run.RestorePending)
    if (-not $writing) { $Watch.WritingAt = $null } elseif (-not $Watch.WritingAt) { $Watch.WritingAt = $now }

    if ($writing) {
        if (($now - $Watch.WritingAt).TotalSeconds -ge $patience.Writing) { return "It has been writing back for $($patience.Writing) seconds." }
        return
    }
    if ($Watch.AskedAt -and ($now - $Watch.AskedAt).TotalSeconds -ge $patience.Asked) { return "It was asked to end $($patience.Asked) seconds ago and does not react." }
    if ($Watch.TaskAt -and ($now - $Watch.TaskAt).TotalSeconds -ge $patience.Task) { return "The scheduled task has little time left." }
    if (($now - $Watch.HeardAt).TotalSeconds -ge $patience.Silent) { return "It has not written anything for $($patience.Silent) seconds." }
}

# --- the repair and its mutex

# Returns the process that began at this time, if it still runs. Windows gives the id of an ended process to another one,
# but not while somebody holds its handle.
function Get-GuardedProcess {
    try {
        $process = [Diagnostics.Process]::GetProcessById($RepairProcessId)
        $null = $process.Handle
        if ([Math]::Abs(($process.StartTime - (ConvertTo-GuardTime $RepairStartedAt)).TotalSeconds) -lt 2) { return $process }
    }
    catch { Write-Verbose "The repair has ended already: $($_.Exception.Message)" }
}

# The scheduled task runs the repair from another script. That one would take the end of the repair for its result and go
# on, so both have to end. Returns the outer one of the two.
function Get-GuardedRoot {
    param([Parameter(Mandatory = $true)][Diagnostics.Process]$Repair)

    if (-not $TaskStartedAt) { return $Repair }
    try {
        $own = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $($Repair.Id)" -OperationTimeoutSec 20 -ErrorAction Stop
        $outer = Get-CimInstance -ClassName Win32_Process -Filter "ProcessId = $($own.ParentProcessId)" -OperationTimeoutSec 20 -ErrorAction Stop
        if ($outer.CommandLine -match 'Invoke-StudioDisplayAutoRepair\.ps1') {
            $process = [Diagnostics.Process]::GetProcessById([int]$outer.ProcessId)
            $null = $process.Handle
            if ($process.StartTime -le $Repair.StartTime) { return $process }
        }
        Write-GuardLog "The script of the scheduled task was not found."
    }
    catch { Write-GuardLog "The script of the scheduled task was not found: $($_.Exception.Message)" }
    return $Repair
}

# Another thread stands in line for the mutex all the time. Windows gives a mutex to whoever has waited longest, so it gets
# it in the moment when the repair ends, however that happens. If it were free for a moment, the tray could call the
# repair stopped and begin the next one. The thread sets Taken then, and lets the mutex go when Finished is set.
function Start-GuardLine {
    param([Parameter(Mandatory = $true)][Threading.Mutex]$Mutex)

    $line = @{ Taken = [Threading.ManualResetEvent]::new($false); Finished = [Threading.ManualResetEvent]::new($false); Shell = [PowerShell]::Create() }
    $null = $line.Shell.AddScript({
        param($Mutex, $Taken, $Finished)
        try { $null = $Mutex.WaitOne() }
        catch [Threading.AbandonedMutexException] {} # The repair was ended while it held it.
        $null = $Taken.Set()
        $null = $Finished.WaitOne()
        $Mutex.ReleaseMutex()
    }).AddArgument($Mutex).AddArgument($line.Taken).AddArgument($line.Finished)
    $line.Result = $line.Shell.BeginInvoke()
    return $line
}

# Tells whether the repair has left its record without a result.
function Test-GuardedRecordOpen {
    $run = Get-StudioDisplayRepairRun -Root $scriptRoot
    return $run.LogPath -eq $LogPath -and $run.State -eq "Running"
}

# --- after the end of the repair

# Returns the backup that this repair has written, if its settings are still not written back.
function Get-GuardedBackup {
    param([object]$Run)

    if (-not $Run.StartedAt) { return }
    $since = [DateTimeOffset](ConvertTo-GuardTime $Run.StartedAt)
    Get-StudioDisplayPendingFallbackBackup -BackupDirectory $backupDirectory |
        Where-Object { [DateTimeOffset]::Parse($_.Record.CreatedAt, [Globalization.CultureInfo]::InvariantCulture) -ge $since } | Select-Object -Last 1
}

# Lets Windows find the display again, makes it the only lit one and writes its settings back. Returns whether nothing is
# left to be written back.
function Restore-GuardedDisplay {
    $log = { param($message) Write-GuardLog $message }
    $run = Get-StudioDisplayRepairRun -Root $scriptRoot
    $backup = Get-GuardedBackup -Run $run
    $restored = -not $backup

    $null = Invoke-StudioDisplayXdrCyclePnp -Action scan-devices -Log $log
    if ($backup) {
        $scope = Get-StudioDisplayBackupScope -Record $backup.Record
        try { $null = Wait-StudioDisplayXdrCycleTopology -Scope $scope -RestoreExternal -TimeoutSeconds 30 }
        catch { Write-GuardLog "The display is not back. $($_.Exception.Message)" }
        $restored = Restore-StudioDisplayPendingFallbackMonitors -BackupDirectory $backupDirectory -Scope $scope -Log $log
    }
    else {
        # Nothing names the display, but there is nothing to write into it either.
        for ($second = 0; $second -lt 30; $second++) {
            $connection = Get-StudioDisplayConnectionSnapshot
            if ($connection.ExternalOnly -or ($connection.StudioAvailable -and -not $connection.CanSwitch)) { break }
            if ($connection.StudioTargetKey) { $null = Set-StudioDisplayExternalOnlyByTarget -ExpectedKey $connection.StudioTargetKey }
            Start-Sleep -Seconds 1
        }
    }

    try {
        # A panel that is lit has the level that belongs to it.
        if ($run.PanelBefore -and (Get-StudioDisplayConnectionSnapshot).ExternalOnly) {
            $panel = Restore-StudioDisplayPanelLevel -Before $run.PanelBefore
            if ($panel) { Write-GuardLog "The dark built-in panel went to $($panel.From)% during the repair and is back at $($panel.To)%." }
        }
    }
    catch { Write-GuardLog "The level of the built-in panel could not be put back: $($_.Exception.Message)" }
    return $restored
}

# Has another process do that, because Windows may leave its questions about devices unanswered, as it may have done
# with the repair. Returns whether it has succeeded in time.
function Invoke-GuardWriteBack {
    $process = Start-StudioDisplayScript -Path $PSCommandPath -Arguments @(
        "-WriteBack", "-RepairProcessId", $RepairProcessId, "-RepairStartedAt", $RepairStartedAt, "-LogPath", "`"$LogPath`"")
    $null = $process.Handle # Windows PowerShell reports an exit code only if the handle was opened in time.
    $seconds = 0.0
    $lookedAt = Get-Date
    while (-not $process.WaitForExit(1000)) {
        $now = Get-Date
        $step = ($now - $lookedAt).TotalSeconds
        $lookedAt = $now
        $seconds = if ([Math]::Abs($step) -gt 30) { 0.0 } else { $seconds + $step } # The PC has slept.
        if ($seconds -ge $patience.Writing) {
            Write-GuardLog "Writing back takes too long and is ended."
            $null = Stop-StudioDisplayProcessTree -Process $process
            return $false
        }
    }
    return $process.ExitCode -eq 0
}

# Does what the repair would have done at its end. The guard holds the mutex.
function Complete-GuardedRepair {
    param([string]$Why)

    $run = Get-StudioDisplayRepairRun -Root $scriptRoot
    $progress = Read-StudioDisplayStateFile -Path ([IO.Path]::ChangeExtension($LogPath, ".progress.json"))
    Write-GuardLog "$(if ($Why) { 'The repair was ended.' } else { 'The repair has ended without a result.' }) Now what it has changed is put back."
    Initialize-StudioDisplayRepairStatus -LogPath $LogPath -Mode $(if ($progress.Mode -eq "Automatic") { "Automatic" } else { "Manual" }) -ResumeExisting
    Set-StudioDisplayRepairStatus -Status Running -Percent 0 -Stage "恢复原监视器配置" -Description "修复没有反应，已经停下。正在写回修复前保存的显示设置。" -StageId undo

    # A repair that has changed nothing leaves nothing to put back.
    $restored = -not $run.Disruptive -or (Invoke-GuardWriteBack)
    $asked = [bool](Get-StudioDisplayRepairStop -Root $scriptRoot -LogPath $LogPath)
    $backup = Get-GuardedBackup -Run $run
    $outcome = [pscustomobject]@{
        ExitCode = if ($asked) { 8 } else { 1 }
        Reason = if (-not $restored) { "RestoreIncomplete" } elseif ($asked) { "Cancelled" } else { "Stopped" }
        Detail = if (-not $restored) { [string]$backup.Path } elseif ($Why) { $Why } else { "The repair ended without a result." }
    }
    try {
        Set-StudioDisplayRepairRun -Root $scriptRoot -Change @{
            State = "Finished"; LogPath = $LogPath; ExitCode = $outcome.ExitCode; Reason = $outcome.Reason; Detail = $outcome.Detail
            RestorePending = -not $restored -and [bool]$backup
        }
    }
    catch { Write-GuardLog "The repair record could not be completed: $($_.Exception.Message)" }
    $text = Get-StudioDisplayRepairOutcomeText -Outcome $outcome
    Set-StudioDisplayRepairStatus -Status $text.Status -Percent 0 -Stage $text.Stage -Description $text.Description
    Write-GuardLog "Finished with exit code $($outcome.ExitCode) ($($outcome.Reason)). $($outcome.Detail)"
}

# --- the three ways to run

if ($Launch) {
    $null = Start-StudioDisplayScript -Path $PSCommandPath -Arguments @(
        "-RepairProcessId", $RepairProcessId, "-RepairStartedAt", $RepairStartedAt, "-LogPath", "`"$LogPath`""
        if ($TaskStartedAt) { "-TaskStartedAt", $TaskStartedAt }
    )
    exit 0
}

if ($WriteBack) {
    . (Join-Path $scriptRoot "StudioDisplayHid.ps1")
    . (Join-Path $scriptRoot "StudioDisplayXdrLinkCycle.ps1")
    $ErrorActionPreference = "Continue" # StudioDisplayHid.ps1 sets it to Stop.
    if (Restore-GuardedDisplay) { exit 0 }
    exit 1
}

$repair = Get-GuardedProcess
$mutex = $null
try { if ($repair) { $mutex = [Threading.Mutex]::OpenExisting("StudioDisplayXdrTargetRefresh") } }
catch { Write-Verbose "The repair has let its mutex go: $($_.Exception.Message)" }
if (-not $mutex) {
    # A quick repair can end before this script is ready. To take its mutex then would look like another repair.
    if (-not (Test-GuardedRecordOpen)) { exit 0 }
    $mutex = [Threading.Mutex]::new($false, "StudioDisplayXdrTargetRefresh")
}
$why = ""
$line = Start-GuardLine -Mutex $mutex
try {
    $root = if ($repair) { Get-GuardedRoot -Repair $repair }
    $watch = New-GuardWatch
    $progressPath = [IO.Path]::ChangeExtension($LogPath, ".progress.json")
    while (-not $line.Taken.WaitOne(1000)) {
        if (-not $repair -or $repair.HasExited) {
            # An ended process has let its mutex go. If the guard does not get it now, the next repair has it already.
            $null = $line.Taken.WaitOne(1000)
            break
        }
        $log = [IO.FileInfo]$LogPath
        $verdict = Get-GuardVerdict -Watch $watch -Request (Get-StudioDisplayRepairStop -Root $scriptRoot -LogPath $LogPath) `
            -Progress (Read-StudioDisplayStateFile -Path $progressPath) -Run (Get-StudioDisplayRepairRun -Root $scriptRoot) -LogLength $(if ($log.Exists) { $log.Length } else { 0 })
        if (-not $verdict) { continue }
        if (-not $why) { Write-GuardLog "The repair is ended with everything it has started. $verdict" }
        $why = $verdict
        $null = Stop-StudioDisplayProcessTree -Process $root
        if ($line.Taken.WaitOne(10000)) { break }
        # A process that waits inside Windows ends only when Windows answers it.
        Write-GuardLog "The repair does not end yet."
        $watch = New-GuardWatch
    }

    if ($line.Taken.WaitOne(0) -and (Test-GuardedRecordOpen)) { Complete-GuardedRepair -Why $why }
}
finally {
    $null = $line.Finished.Set()
    if ($line.Taken.WaitOne(0)) { $null = $line.Result.AsyncWaitHandle.WaitOne(5000) }
    $mutex.Dispose()
}
exit 0
