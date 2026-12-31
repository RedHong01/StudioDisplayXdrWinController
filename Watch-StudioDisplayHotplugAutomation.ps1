[CmdletBinding()]
param(
    [string]$InstallRoot = (Join-Path $env:LOCALAPPDATA "StudioDisplayTools\StudioDisplayManager"),
    [int]$DurationMinutes = 20,
    [int]$PollSeconds = 3,
    [switch]$ExitAfterTaskCompletes,
    [switch]$ReplaceExisting,
    [string]$RunLabel = "passive hot-plug observer"
)

# Records what an automatic repair does after a reconnect, a resume or a display change. It only reads: it starts
# no repair and changes no display state. With -ExitAfterTaskCompletes it ends as soon as nothing has happened for
# $quietSeconds; -DurationMinutes is the upper limit.

. (Join-Path $PSScriptRoot "StudioDisplayProcess.ps1")
. (Join-Path $PSScriptRoot "StudioDisplayState.ps1")
. (Join-Path $PSScriptRoot "StudioDisplayHid.ps1")
$ErrorActionPreference = "Continue" # One failed write must not end the watch.

$taskName = "Studio Display XDR Win Controller Auto Repair"
# The tray repeats a failed repair about 90 seconds after its end, so the observer has to wait longer than that.
$quietSeconds = 120
$silentRepairSeconds = 90

$reportsRoot = Join-Path $InstallRoot "reports"
$sharedLog = Join-Path $InstallRoot "SystemBrightnessMirror.log"
$pidPath = Join-Path $InstallRoot "StudioDisplayPassiveHotplugObserver.pid"
$reportName = "StudioDisplayPassiveHotplugObserver-{0:yyyyMMdd-HHmmss}" -f (Get-Date)
$jsonlPath = Join-Path $reportsRoot "$reportName.jsonl"
$summaryPath = Join-Path $reportsRoot "$reportName.summary.json"

# What the lines of the repair logs and of the shared log tell. The first match counts.
$stagePatterns = [ordered]@{
    ScheduledTaskStarted = 'Automatic repair started\.'
    RepairSkipped = 'Automatic repair finished with exit code 8|Integrated repair finished with exit code 8'
    NativeHdrRecovery = 'Native recovery before:'
    BootCampStyleIdentityRefresh = 'Running Boot Camp-style monitor driver'
    ExternalOnlyTopologyRepair = 'Running external-only topology repair'
    XdrLinkRefresh = 'Running Studio Display XDR link refresh'
    FallbackMonitorRestart = 'Fallback monitor preparation:'
    AppleUsb4RouterRestart = "Restarting the display's USB4 router"
    FiveK60ModeTableRecovered = 'Windows lists 5K60\. Restoring'
    AppleUsbHidInterfaceRepair = 'Running Apple USB/HID interface repair|Studio Display Apple USB interface repair started'
    HdrStateRepair = 'Running HDR state repair'
    BrightnessRestore = 'Brightness services started again|The tray starts the brightness services again'
    CompleteCode0 = 'Automatic repair finished with exit code 0|Integrated repair finished with exit code 0'
    CompleteWithFailure = 'Automatic repair finished with exit code [1-9]|Integrated repair finished with exit code [1-9]'
}
$issuePatterns = [ordered]@{
    HdrPacketBlockedBeforeSend = 'HDR state request was not sent because Windows reports HighDynamicRangeSupported=False'
    NativeHdrRecoveryStopped = 'Native HDR repair interrupted:|Native XDR recovery deferred:'
    Desktop5KButModeTableDegraded = 'current mode 5120x2880@\d+Hz, 5K at no Hz'
    HdrCapabilityGateClosed = 'HDR supported=False'
    WcgIsNotHdr = 'mode=WCG'
    AppleUsbMi08Mi09FailedStart = 'MI_0[89]\b.*problem=CM_PROB_FAILED_START'
    AppleUsbRestartRequiresReboot = 'APPLE_USB_REBOOT_REQUIRED=True|System reboot is needed to complete configuration operations|exitCode=3010'
    AppleUsbReferenceModeStillFailedAfterRestart = 'Apple USB interface repair finished with unresolved failed interfaces'
}

# Only one observer writes reports at a time.
function Initialize-ObserverSingleton {
    $existing = Get-StudioDisplayPidFileProcess -Path $pidPath
    if ($existing -and -not $ReplaceExisting) {
        Write-Host ("[{0:HH:mm:ss}] observer Passive hot-plug observer already running as PID {1}; use -ReplaceExisting for a fresh test chain." -f (Get-Date), $existing.Id)
        exit 9
    }
    if (-not $ReplaceExisting) { return }

    foreach ($process in @($existing) + @(Get-StudioDisplayScriptProcess -Path $PSCommandPath) | Where-Object { $_ } | Sort-Object Id -Unique) {
        if (-not (Stop-StudioDisplayProcess -Process $process)) {
            Write-Host ("[{0:HH:mm:ss}] observer Existing passive observer PID {1} could not be replaced." -f (Get-Date), $process.Id)
            exit 9
        }
        Write-Host ("[{0:HH:mm:ss}] observer Replaced existing passive observer PID {1}." -f (Get-Date), $process.Id)
    }
}

function New-ObserverState {
    param([Parameter(Mandatory = $true)][DateTime]$Now)

    @{
        StartedAt = $Now
        ActiveAt = $Now     # last time that a repair ran or wrote, the display changed or the tray decided anew
        ProgressAt = $Now   # last line of a repair, its start or the last report of its silence
        OverlapAt = [DateTime]::MinValue
        OverlapCount = 0
        Stage = "observer-started"
        Decision = $null
        IssueCounts = [ordered]@{}
        StageIssues = New-Object System.Collections.Generic.HashSet[string]
        SawRepairRunning = $false
        Snapshot = [ordered]@{}
        Offsets = @{}       # how far each log has been read, in bytes
    }
}

function Write-ObserverEvent {
    param(
        [Parameter(Mandatory = $true)][string]$Kind,
        [string]$Message,
        [object]$Data
    )

    $now = Get-Date
    $line = [ordered]@{
        Timestamp = $now.ToString("o")
        Kind = $Kind
        Stage = $state.Stage
        Message = $Message
        Data = $Data
    } | ConvertTo-Json -Depth 8 -Compress
    # Add-Content loses this line and often many after it when a virus scanner reads the report at the same time.
    try { [IO.File]::AppendAllText($jsonlPath, "$line`r`n", [Text.Encoding]::UTF8) }
    catch { Write-Host "The report lacks one $Kind line. $($_.Exception.Message)" }
    if ($Kind -ne "snapshot") { Write-Host ("[{0:HH:mm:ss}] {1} {2}" -f $now, $Kind, $Message) }
}

# The logs that repairs write: one of the scheduled launcher, and a new one for every repair and link refresh.
function Get-RepairLog {
    foreach ($log in ([IO.DirectoryInfo]$reportsRoot).GetFiles("StudioDisplay*.log")) {
        if ($log.Name -match '^StudioDisplay(AutoRepairTask\.|AutoIntegratedRepair-|IntegratedRepair-|XdrLinkRefresh-)') { $log }
    }
}

# Returns the lines that a log has gained since the last call. A line without its end waits for the next call.
function Read-NewLogLine {
    param([Parameter(Mandatory = $true)][string]$Path)

    # The full sharing lets others write, rename and delete the log meanwhile.
    try { $stream = [IO.File]::Open($Path, "Open", "Read", "ReadWrite, Delete") }
    catch { return }
    try {
        $start = [long]$state.Offsets[$Path]
        if ($stream.Length -lt $start) { $start = 0 } # A new log took the place of the old one.
        $bytes = New-Object byte[] ($stream.Length - $start)
        $stream.Position = $start
        $read = $stream.Read($bytes, 0, $bytes.Length)
    }
    finally { $stream.Dispose() }

    $length = if ($read) { [Array]::LastIndexOf($bytes, [byte]10, $read - 1) + 1 } else { 0 }
    $state.Offsets[$Path] = $start + $length
    $text = [Text.Encoding]::UTF8.GetString($bytes, 0, $length)
    # Repairs write UTF-8, the tray the code page of the system.
    if ($text.Contains([string][char]0xFFFD)) { $text = [Text.Encoding]::Default.GetString($bytes, 0, $length) }
    $text.TrimStart([char]0xFEFF) -split "\r?\n" | Where-Object { $_.Trim() }
}

# Counts an issue. A log line that shows it is reported once in each stage; the log itself has all of them.
function Add-Issue {
    param([Parameter(Mandatory = $true)][string]$Issue, [string]$Line, [string]$Source)

    $state.IssueCounts[$Issue]++
    if ($Line -and $state.StageIssues.Add($Issue)) {
        Write-ObserverEvent -Kind "issue" -Message $Issue -Data @{ Source = $Source; Line = $Line }
    }
}

function Register-LogLine {
    param(
        [Parameter(Mandatory = $true)][string]$Line,
        [Parameter(Mandatory = $true)][string]$Source
    )

    # The tray also writes a decision again when only the state of the display has changed.
    if ($Line -match 'Pipeline decision for .+?: stage=(\w+) action=(\w+)') {
        $decision = "$($Matches[1]) $($Matches[2])"
        if ($decision -ne $state.Decision) {
            $state.Decision = $decision
            Write-ObserverEvent -Kind "decision" -Message $decision -Data @{ Source = $Source; Line = $Line }
        }
        return
    }

    foreach ($stage in $stagePatterns.Keys) {
        if ($Line -notmatch $stagePatterns[$stage]) { continue }
        if ($stage -ne $state.Stage) {
            $state.Stage = $stage
            $state.StageIssues.Clear()
            Write-ObserverEvent -Kind "stage" -Message $Line
        }
        break
    }
    foreach ($issue in $issuePatterns.Keys) {
        if ($Line -notmatch $issuePatterns[$issue]) { continue }
        Add-Issue -Issue $issue -Line $Line -Source $Source
        break
    }
}

function Get-TaskState {
    try {
        $service = New-Object -ComObject Schedule.Service
        $service.Connect()
        $task = $service.GetFolder("\").GetTask($taskName)
        [ordered]@{
            Found = $true
            State = ("Unknown", "Disabled", "Queued", "Ready", "Running")[$task.State]
            LastRunTime = $task.LastRunTime.ToString("s")
            LastTaskResult = $task.LastTaskResult
        }
    }
    catch {
        [ordered]@{ Found = $false; State = "Unknown"; QueryError = $_.Exception.Message }
    }
}

function Get-AppleUsbSnapshot {
    try { $problems = [StudioDisplayObserverNative]::GetDeviceProblems("VID_05AC&PID_1116") }
    catch { return [ordered]@{ QueryOk = $false; QueryError = $_.Exception.InnerException.Message } }

    [ordered]@{
        QueryOk = $true
        DeviceCount = $problems.Count
        Failed = @($problems.Keys | Where-Object { $problems[$_] } | Sort-Object |
            ForEach-Object { [ordered]@{ InstanceId = $_; ConfigManagerErrorCode = $problems[$_] } })
    }
}

# Both counts are 32-bit milliseconds that wrap around. The current one is negative after 24.9 days without a restart.
function Get-IdleSeconds {
    param([int]$TickCount, [uint32]$LastInput)

    [Math]::Round((([long]$TickCount - $LastInput) -band 0xFFFFFFFFL) / 1000, 1)
}

function Get-UserActivityState {
    $idle = Get-IdleSeconds -TickCount ([Environment]::TickCount) -LastInput ([StudioDisplayObserverNative]::GetLastInputTick())
    $foreground = [StudioDisplayObserverNative]::GetForegroundProcessId()
    [ordered]@{
        IdleSeconds = $idle
        # Without the else, ConvertTo-Json would write {} instead of null.
        ForegroundProcess = if ($foreground) { (Get-Process -Id $foreground -ErrorAction SilentlyContinue).ProcessName } else { $null }
        UserActiveLikely = $idle -lt 5
    }
}

function Get-ObserverSnapshot {
    $task = Get-TaskState
    $connection = Get-StudioDisplayConnectionSnapshot
    [ordered]@{
        # Asking for the mutex holds it for a moment, so it is left alone while the task answers the question.
        RepairRunning = $task.State -eq "Running" -or (Test-StudioDisplayMutexHeld -Name "StudioDisplayXdrTargetRefresh")
        Task = $task
        Controller = [ordered]@{
            Manager = Test-StudioDisplayMutexHeld -Name "StudioDisplayManager"
            SystemBrightnessMirror = Test-StudioDisplayWorker -Name "SystemBrightnessMirror"
            BrightnessKeyBridge = Test-StudioDisplayWorker -Name "BrightnessKeyBridge"
        }
        Connection = [ordered]@{
            Known = $connection.Known
            Topology = $connection.Signature
            MonitorDevicePath = $connection.StudioMonitorDevicePath
            UsbPresent = $connection.UsbPresent
        }
        Resolution = Get-StudioDisplayModeState -Connection $connection
        # The brightness keys set the SDR white level, so it says nothing about a repair.
        Hdr = Get-StudioDisplayColorState -Connection $connection | Select-Object -Property * -ExcludeProperty SdrWhiteNits
        AppleUsb = Get-AppleUsbSnapshot
    }
}

function Write-Snapshot {
    param([Parameter(Mandatory = $true)][string]$Message)

    $state.Snapshot.User = Get-UserActivityState
    Write-ObserverEvent -Kind "snapshot" -Message $Message -Data $state.Snapshot
}

function Add-SnapshotIssue {
    $hdr = $state.Snapshot.Hdr
    $modeTableDegraded = $state.Snapshot.Resolution.HasCurrent5K -and -not $state.Snapshot.Resolution.Has5K60Enumerated
    if ($modeTableDegraded) { Add-Issue "Desktop5KButModeTableDegraded" }
    if ($hdr.WcgActive -and -not $hdr.HdrActive) { Add-Issue "WcgIsNotHdr" }
    if ($hdr.HdrUnsupported) { Add-Issue "HdrCapabilityGateClosed" }
    # These two interfaces may fail without harm as long as 5K60 and HDR work.
    if (($state.Snapshot.AppleUsb.Failed.InstanceId -match 'MI_0[89]') -and ($modeTableDegraded -or ($hdr.Known -and -not $hdr.HdrActive))) {
        Add-Issue "AppleUsbMi08Mi09FailedStart"
    }
}

# One look at the logs and at the PC. Writes down what is new.
function Update-ObserverState {
    param([Parameter(Mandatory = $true)][DateTime]$Now)

    # The tray and its workers write to the shared log all the time. Of its lines only a new decision prolongs the
    # watch: a repair can follow it, and the tray starts no second observer.
    $decision = $state.Decision
    foreach ($line in Read-NewLogLine -Path $sharedLog) { Register-LogLine -Line $line -Source "SystemBrightnessMirror.log" }
    if ($state.Decision -ne $decision) { $state.ActiveAt = $Now }

    foreach ($log in Get-RepairLog) {
        if ($log.Length -eq $state.Offsets[$log.FullName]) { continue }
        foreach ($line in Read-NewLogLine -Path $log.FullName) {
            $state.ActiveAt = $Now
            $state.ProgressAt = $Now
            Register-LogLine -Line $line -Source $log.Name
        }
    }

    $before = $state.Snapshot
    $snapshot = Get-ObserverSnapshot
    $changed = @($snapshot.Keys | Where-Object {
        (ConvertTo-Json $snapshot[$_] -Depth 4 -Compress) -ne (ConvertTo-Json $before[$_] -Depth 4 -Compress)
    })
    $state.Snapshot = $snapshot
    if ($changed) {
        $state.ActiveAt = $Now
        Write-Snapshot -Message $(if ($before.Count) { "changed: $($changed -join ', ')" } else { "first" })
        Add-SnapshotIssue
    }

    if ($snapshot.RepairRunning) {
        $state.ActiveAt = $Now
        $state.SawRepairRunning = $true
        if (-not $before.RepairRunning) { $state.ProgressAt = $Now }
        if (($Now - $state.ProgressAt).TotalSeconds -ge $silentRepairSeconds) {
            $state.ProgressAt = $Now
            Write-ObserverEvent -Kind "stall" -Message "The repair is still running but has written nothing for $silentRepairSeconds seconds."
        }
        if ($state.Stage -match 'Topology|Refresh|Router|Hdr|AppleUsb|BootCamp' -and ($Now - $state.OverlapAt).TotalSeconds -ge 15) {
            $user = Get-UserActivityState
            if ($user.UserActiveLikely) {
                $state.OverlapAt = $Now
                $state.OverlapCount++
                Write-ObserverEvent -Kind "user-overlap" -Message "User input overlapped a sensitive display repair stage. This is correlation only, not proof of cause." -Data $user
            }
        }
    }
}

# Returns why the watch ends, or nothing while it goes on.
function Invoke-ObserverPass {
    param([Parameter(Mandatory = $true)][DateTime]$Now)

    try { Update-ObserverState -Now $Now }
    catch {
        $state.ActiveAt = $Now # Nobody knows whether a repair is running.
        Write-ObserverEvent -Kind "error" -Message $_.Exception.Message
    }

    if (($Now - $state.StartedAt).TotalMinutes -ge $DurationMinutes) { return "time-limit" }
    if ($ExitAfterTaskCompletes -and ($Now - $state.ActiveAt).TotalSeconds -ge $quietSeconds) { return "quiet" }
}

function Write-FinalSummary {
    param([Parameter(Mandatory = $true)][string]$Reason)

    Write-Snapshot -Message "last"
    $summary = [ordered]@{
        Version = 2
        StartedAt = $state.StartedAt.ToString("o")
        FinishedAt = (Get-Date).ToString("o")
        Reason = $Reason
        RunLabel = $RunLabel
        InstallRoot = $InstallRoot
        Jsonl = $jsonlPath
        LastStage = $state.Stage
        LastDecision = $state.Decision
        SawRepairRunning = $state.SawRepairRunning
        IssueCounts = $state.IssueCounts
        UserActivityOverlapCount = $state.OverlapCount
    }
    foreach ($part in $state.Snapshot.Keys) { $summary[$part] = $state.Snapshot[$part] }
    $summary | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $summaryPath -Encoding utf8
    Write-ObserverEvent -Kind "observer" -Message "Observer ended: $Reason." -Data @{ SummaryPath = $summaryPath }
}

New-Item -ItemType Directory -Force -Path $reportsRoot | Out-Null
Initialize-ObserverSingleton
Set-Content -LiteralPath $pidPath -Value $PID -Encoding ascii

Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class StudioDisplayObserverNative
{
    private const uint PresentOfEnumerator = 0x101; // CM_GETIDLIST_FILTER_PRESENT | FILTER_ENUMERATOR
    private const uint HasProblem = 0x400; // DN_HAS_PROBLEM

    [StructLayout(LayoutKind.Sequential)]
    private struct LastInputInfo { public uint Size; public uint Time; }

    [DllImport("user32.dll")]
    private static extern bool GetLastInputInfo(ref LastInputInfo info);

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);

    [DllImport("cfgmgr32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern uint CM_Get_Device_ID_List_SizeW(out uint length, string filter, uint flags);

    [DllImport("cfgmgr32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern uint CM_Get_Device_ID_ListW(string filter, [Out] char[] buffer, uint length, uint flags);

    [DllImport("cfgmgr32.dll", ExactSpelling = true, CharSet = CharSet.Unicode)]
    private static extern uint CM_Locate_DevNodeW(out uint node, string id, uint flags);

    [DllImport("cfgmgr32.dll", ExactSpelling = true)]
    private static extern uint CM_Get_DevNode_Status(out uint status, out uint problem, uint node, uint flags);

    public static uint GetLastInputTick()
    {
        LastInputInfo info = new LastInputInfo { Size = (uint)Marshal.SizeOf(typeof(LastInputInfo)) };
        GetLastInputInfo(ref info);
        return info.Time;
    }

    public static uint GetForegroundProcessId()
    {
        uint id;
        GetWindowThreadProcessId(GetForegroundWindow(), out id);
        return id;
    }

    // Returns the present USB and HID devices of this vendor and product with their problem codes, 0 for none. This
    // takes 1 ms. The leanest WMI query takes 56 ms, and Get-PnpDevice, which reads every device, over a second.
    public static Dictionary<string, uint> GetDeviceProblems(string product)
    {
        Dictionary<string, uint> problems = new Dictionary<string, uint>();
        foreach (string enumerator in new[] { "USB", "HID" })
        {
            uint length;
            uint result = CM_Get_Device_ID_List_SizeW(out length, enumerator, PresentOfEnumerator);
            char[] buffer = new char[length + 4096]; // Devices can arrive between the two calls.
            if (result == 0) result = CM_Get_Device_ID_ListW(enumerator, buffer, (uint)buffer.Length, PresentOfEnumerator);
            if (result != 0) throw new InvalidOperationException("Windows did not list the " + enumerator + " devices: " + result);

            foreach (string id in new string(buffer).Split(new[] { '\0' }, StringSplitOptions.RemoveEmptyEntries))
            {
                uint node, status, problem;
                if (!id.StartsWith(enumerator + "\\" + product, StringComparison.OrdinalIgnoreCase)) continue;
                if (CM_Locate_DevNodeW(out node, id, 0) != 0 || CM_Get_DevNode_Status(out status, out problem, node, 0) != 0) continue;
                problems[id] = (status & HasProblem) != 0 ? problem : 0;
            }
        }
        return problems;
    }
}
'@

$state = New-ObserverState -Now (Get-Date)
# Only what is written from now on counts.
$state.Offsets[$sharedLog] = (Get-Item -LiteralPath $sharedLog -ErrorAction SilentlyContinue).Length
foreach ($log in Get-RepairLog) { $state.Offsets[$log.FullName] = $log.Length }
Write-ObserverEvent -Kind "observer" -Message "Passive hot-plug observer started. It will not run repairs or modify display state." -Data ([ordered]@{
    RunLabel = $RunLabel
    InstallRoot = $InstallRoot
    DurationMinutes = $DurationMinutes
    PollSeconds = $PollSeconds
    QuietSeconds = if ($ExitAfterTaskCompletes) { $quietSeconds } else { $null }
})

$reason = "stopped"
try {
    while ($true) {
        $end = Invoke-ObserverPass -Now (Get-Date)
        if ($end) {
            $reason = $end
            break
        }
        Start-Sleep -Seconds $PollSeconds
    }
}
finally {
    Write-FinalSummary -Reason $reason
    Remove-StudioDisplayOldReport -Root $InstallRoot
    Remove-Item -LiteralPath $pidPath -Force -ErrorAction SilentlyContinue
}
