# The automatic part of the tray. It watches the connection of the XDR, keeps the displays lit that the user wants,
# switches HDR on and has the elevated scheduled task repair what stays missing. It also does what the user asks for in
# the panel (the functions Request-...) and tells the panel what is going on (Get-StudioDisplayAutomationFacts). The tray
# calls Invoke-StudioDisplayAutomation every second. Reading the display takes a few milliseconds; everything slower runs
# in a process or in a lane of its own.

. (Join-Path $PSScriptRoot "StudioDisplayRepairStatus.ps1")
. (Join-Path $PSScriptRoot "StudioDisplaySettings.ps1")
. (Join-Path $PSScriptRoot "StudioDisplayBackground.ps1")

# --- the screen and the session

# Tells whether Windows has the screen switched on. At night, nobody needs a repair that cannot be seen either.
function Initialize-StudioDisplayScreenWatch {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class StudioDisplayScreen
{
    private delegate uint Callback(IntPtr context, uint type, IntPtr setting);
    [StructLayout(LayoutKind.Sequential)]
    private struct Recipient { public Callback Function; public IntPtr Context; }
    [DllImport("powrprof.dll")]
    private static extern uint PowerSettingRegisterNotification(ref Guid setting, uint flags, ref Recipient recipient, out IntPtr handle);

    private static readonly Callback Function = OnChange;
    private static IntPtr registration;
    private static volatile int state = 1;
    public static bool IsLit { get { return state != 0; } }

    private static uint OnChange(IntPtr context, uint type, IntPtr setting)
    {
        // POWERBROADCAST_SETTING is a GUID, the length of the data and the data: 0 off, 1 on, 2 dimmed.
        state = Marshal.ReadInt32(setting, 20);
        return 0;
    }

    public static uint Watch()
    {
        Guid consoleDisplayState = new Guid("6fe69556-704a-47a0-8f24-c28d936fda47");
        Recipient recipient = new Recipient { Function = Function };
        const uint notifyCallback = 2;
        return PowerSettingRegisterNotification(ref consoleDisplayState, notifyCallback, ref recipient, out registration);
    }

    [DllImport("wtsapi32.dll")]
    private static extern bool WTSQuerySessionInformationW(IntPtr server, int session, int kind, out IntPtr info, out int bytes);
    [DllImport("wtsapi32.dll")]
    private static extern void WTSFreeMemory(IntPtr info);

    public static bool IsLocked()
    {
        const int currentSession = -1, sessionInfoEx = 25;
        IntPtr info;
        int bytes;
        if (!WTSQuerySessionInformationW(IntPtr.Zero, currentSession, sessionInfoEx, out info, out bytes)) return false;
        // WTSINFOEX of level 1. After the session's number and state come its flags: 0 locked, 1 unlocked.
        try { return bytes >= 20 && Marshal.ReadInt32(info) == 1 && Marshal.ReadInt32(info, 16) == 0; }
        finally { WTSFreeMemory(info); }
    }

    [DllImport("kernel32.dll")]
    private static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")]
    private static extern IntPtr GetThreadDesktop(uint thread);
    [DllImport("user32.dll")]
    private static extern bool GetUserObjectInformationW(IntPtr handle, int index, out int value, int bytes, IntPtr needed);

    // The PIN page and a UAC prompt have a desktop of their own, which then gets the input.
    public static bool IsDesktopCovered()
    {
        const int receivesInput = 6;
        int value;
        return GetUserObjectInformationW(GetThreadDesktop(GetCurrentThreadId()), receivesInput, out value, sizeof(int), IntPtr.Zero) && value == 0;
    }
}
"@
    $code = [StudioDisplayScreen]::Watch()
    if ($code -ne 0) { Write-AppLog "Windows does not report whether the screen is on (code $code). It counts as on." }
}

function Test-StudioDisplayScreenLit { return [StudioDisplayScreen]::IsLit }

function Test-StudioDisplaySessionLocked { return [StudioDisplayScreen]::IsLocked() }

function Test-StudioDisplayDesktopCovered { return [StudioDisplayScreen]::IsDesktopCovered() }

# --- state

function New-StudioDisplayAutomation {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$TaskName,
        [switch]$SkipStartup, # after an update of the tool: wait for the next event
        [int]$TrayBefore,     # the process of a tray that got stuck: this one goes on where it was
        [switch]$Slept        # the PC has slept since that one has looked at the display
    )

    $never = [DateTime]::MinValue
    $script:automation = @{
        Root = $Root
        TaskName = $TaskName
        LastStepAt = Get-Date
        Slept = $false              # the PC slept and the screen has not been lit since
        AfterWake = $false          # the display has not been seen since the PC woke up or the screen was lit
        Covered = $false            # by the PIN page or a UAC prompt

        # What the user has chosen, and what is known about the present trouble. Accepted is what the user puts up with.
        Settings = $null; SettingsAt = 0; Accepted = ""
        Reading = $null             # the last complete look: with which displays, and whether HDR was on
        GoodAt = $never             # when everything worked for the last time
        NotListedSince = $never     # since when Windows no longer offers 5K60
        CountedRun = ""             # the last repair that was counted as failed
        OnlyAsked = $never          # when the user asked for the XDR as the only display, until that is done
        LapByUser = $false          # the user has lit the built-in panel next to the XDR, so it stays lit
        XdrMissed = $false          # the XDR was away in at least one sample since the last stable one
        PairBefore = $false         # both were lit when the XDR was last seen
        RestorePair = $false        # the repair has switched the built-in panel off, and the user wants both

        # The connection. Event is what happened to it and still has to be handled: Startup, Reconnect, Resume or Topology.
        Connection = $null
        Signature = ""
        Event = if ($SkipStartup) { "" } else { "Startup" }
        Ready = $false              # Windows offers a picture path to the XDR
        Unplugged = $false; UnpluggedAt = $never
        Baseline = ""               # the last layout that stayed for two samples
        Samples = 0; UnknownSamples = 0; AbsentSamples = 0; UsbSamples = 0
        AbsenceCountsFrom = $never  # after a repair or a wake-up, the display can be away without having been unplugged
        AfterRepair = $false        # a repair has ended, and the display has not been back since
        RepairEndedAt = $never
        LateReturns = 0             # how often in a row it was back only minutes after a repair, or away again soon
        LeaveAlone = $false         # the last repair was ended, so a changed layout is not put right afterwards
        OutSince = $never; UnreadSince = $never

        # The current round of checks. It lasts until 5K60, HDR and the brightness work.
        Pending = $false
        QuietRound = $false         # it only makes up for the end of a repair, so the panel does not show a check
        RoundStartedAt = $never
        Reason = "tray startup display restore"
        Display = $null; DisplayAt = $never # the last look at 5K60, HDR and the brightness
        NextLookAt = $never
        Problem = ""; ProblemSince = $never
        VideoWorked = $false        # 5K60 has worked since the last event or repair
        Child = $null               # a switch of the layout or of HDR that the tray started
        Wishes = New-Object Collections.Generic.List[hashtable] # switches of the user that wait for it, one of each kind
        LayoutTries = 0; NextLayoutTryAt = $never; LastLayoutTryAt = $never
        HdrSwitchTries = 0; NextHdrSwitchAt = $never
        HdrSwitched = $false        # switched for the user, and nobody has looked since

        # Repairs. The tries count since the XDR was connected, Windows was switched on or everything worked.
        Launch = $null              # a repair that was started and has not returned a result
        RepairSeen = $false
        Series = $false             # the automatic repair has not finished: another one follows after a pause
        View = $null                # the repair as its files show it: LogPath, Progress, and when something last moved
        Ending = $null              # the user has ended it: Then, LogPath, At
        EndedLog = ""               # the last repair that the user has ended
        Soft = $null                # the simple display mode is being switched on: Until
        SoftFailedAt = $never
        LastLaunch = $null          # the last repair that this tray has started: its log, for whom, and what was missing
        LastProgress = @{}
        Result = $null; ResultAt = -1 # the record of the last repair, and the stamp of the file that it was read from
        VideoTries = 0; HdrTries = 0; HdrTriedWithoutPanel = $false
        RecentRepairs = @()
        RetryAt = $never
        TaskRetryAt = $never
        Permission = $null; NextPermissionAt = $never # whether the repair task can run

        # What the user has asked for: Id, Goal, State (Running, Done, Failed, Refused, Missing, Foreign), Reason, At.
        Requests = @{}; LastRequest = 0
        Approval = $null            # Windows asks the user, or has been told yes: Kind, Work, Process
        Scan = $null                # Windows looks for the display again: Process, EndsAt
        Restarting = $false

        # The last decision. ResultOwed: a repair has just turned the screen black, so the user should hear how it
        # ended. Notice is that result, or something else worth telling, until the tray has shown it.
        Decision = ""; Stage = ""; Action = ""
        ResultOwed = $false; Notice = ""
    }
    Update-StudioDisplayAutomationSettings
    Import-StudioDisplaySimpleMode

    $saved = Read-StudioDisplayStateFile -Path (Join-Path $Root "StudioDisplayAutomationState.json")
    $savedAt = Get-StudioDisplayStateTime -State $saved
    if ($savedAt -gt (Get-StudioDisplayStartTime) -and $savedAt -ge (Get-StudioDisplayReconnectTime -Root $Root)) {
        $automation.VideoTries = [int]$saved.VideoTries
        $automation.HdrTries = [int]$saved.HdrTries
        $automation.HdrTriedWithoutPanel = [bool]$saved.HdrTriedWithoutPanel
    }
    if (-not (Test-StudioDisplayRepairRunning)) { Close-StudioDisplayStoppedRepair }
    # How the last repair ended was counted by the tray that saw it.
    $run = Get-StudioDisplayRepairRun -Root $Root
    if ($run.State -eq "Finished") { $automation.CountedRun = "$($run.LogPath)$($run.StartedAt)" }
    if ($TrayBefore) { Import-StudioDisplayMemory -ProcessId $TrayBefore }
    if ($Slept) { $automation.Slept = $true }
}

# --- what the next tray has to know

# A tray that gets stuck is ended and started again (StudioDisplayShell.ps1). The next one has to go on where this one was.
# If it began anew, it would check the display as at sign-in: a repair that the user has ended would be followed by another,
# the panel that the user has lit would go dark, and HDR that is just being switched off would come back. So these things are
# written down at the end of every step in which one of them has changed.
$studioDisplayMemory = @(
    "Event", "Baseline", "Unplugged", "UnpluggedAt", "XdrMissed", "AbsenceCountsFrom", "Slept", "AfterWake", "AfterRepair", "RepairEndedAt", "LateReturns", "LeaveAlone", "OutSince", "UnreadSince"
    "Pending", "QuietRound", "RoundStartedAt", "Reason", "Stage", "Action", "Problem", "ProblemSince", "VideoWorked", "GoodAt", "NotListedSince"
    "LayoutTries", "NextLayoutTryAt", "LastLayoutTryAt", "HdrSwitchTries", "NextHdrSwitchAt", "HdrSwitched", "OnlyAsked", "LapByUser", "PairBefore", "RestorePair"
    "RepairSeen", "Series", "EndedLog", "SoftFailedAt", "RetryAt", "TaskRetryAt", "CountedRun", "ResultOwed"
)
$studioDisplayMemoryTables = "Launch", "Child", "Ending", "Soft", "LastLaunch"

function Get-StudioDisplayMemoryPath { Join-Path $automation.Root "StudioDisplayTrayMemory.xml" }

function Save-StudioDisplayMemory {
    $memory = @{ ProcessId = $PID; RecentRepairs = @($automation.RecentRepairs); Wishes = @($automation.Wishes) }
    foreach ($name in $studioDisplayMemory) { $memory[$name] = $automation[$name] }
    foreach ($name in $studioDisplayMemoryTables) {
        if (-not $automation[$name]) { $memory[$name] = $null; continue }
        $table = $memory[$name] = $automation[$name].Clone()
        # A process or work in a lane cannot be written down. Another tray finds the process of a switch by its number and start.
        if ($name -eq "Child") {
            try { $table.ProcessId = $table.Process.Id; $table.Began = $table.Process.StartTime }
            catch { $table.Remove("ProcessId") } # It has just ended.
        }
        if ($name -in "Launch", "Child") { foreach ($part in "Process", "Deadline", "Ending") { $table.Remove($part) } }
    }
    # The time of the last good look is a new one every 45 seconds. It only counts whether that was after the last repair.
    $goodAt = $memory.GoodAt
    $memory.GoodAt = $goodAt -gt $memory.RepairEndedAt
    $sign = [Management.Automation.PSSerializer]::Serialize($memory, 4)
    if ($sign -ceq $script:studioDisplayMemorySign) { return }
    $memory.GoodAt = $goodAt
    $path = Get-StudioDisplayMemoryPath
    $newPath = "$path.$PID.tmp"
    try {
        # Nobody needs it after a power failure, so it does not have to reach the disk at once.
        [IO.File]::WriteAllText($newPath, [Management.Automation.PSSerializer]::Serialize($memory, 4))
        if ([IO.File]::Exists($path)) { [IO.File]::Replace($newPath, $path, [NullString]::Value) } else { [IO.File]::Move($newPath, $path) }
        $script:studioDisplayMemorySign = $sign
    }
    catch { Write-Verbose "The state of the tray could not be written down: $($_.Exception.Message)" } # The next step tries it again.
}

# Takes over what the tray with this process number has written down. If anything is wrong with it, this tray starts as usual.
function Import-StudioDisplayMemory {
    param([Parameter(Mandatory = $true)][int]$ProcessId)

    $path = Get-StudioDisplayMemoryPath
    if (-not [IO.File]::Exists($path)) { return }
    try {
        $memory = [Management.Automation.PSSerializer]::Deserialize([IO.File]::ReadAllText($path))
        if ($memory.ProcessId -ne $ProcessId) { throw "It is of another tray." }
        foreach ($name in $studioDisplayMemory) {
            if ($null -eq $memory[$name] -or $memory[$name].GetType() -ne $automation[$name].GetType()) { throw "$name is not right." }
        }
        foreach ($name in $studioDisplayMemoryTables) { if ($null -ne $memory[$name] -and $memory[$name] -isnot [hashtable]) { throw "$name is not right." } }
        $wishes = [hashtable[]]@($memory.Wishes)
        $recent = [DateTime[]]@($memory.RecentRepairs)
    }
    catch { Write-AppLog "What the tray before this one had in hand is not known: $($_.Exception.Message)"; return }

    foreach ($name in $studioDisplayMemory + $studioDisplayMemoryTables) { $automation[$name] = $memory[$name] }
    foreach ($wish in $wishes) { $automation.Wishes.Add($wish) }
    $automation.RecentRepairs = $recent
    if ($automation.Launch) { $automation.Launch.Process = $null; $automation.Launch.Deadline = (Get-Date).AddSeconds(60) }
    $child = $automation.Child
    if ($child) {
        # If the switch is over, its exit code is not known. Then only what the display does now counts.
        $child.Ending = $child.Process = $null
        try {
            $process = if ($child.ProcessId) { Get-Process -Id $child.ProcessId -ErrorAction Stop }
            if ($process -and $process.StartTime -eq $child.Began) {
                $null = $process.Handle # Windows tells the exit code only if this was opened in time.
                $child.Process = $process
            }
        }
        catch { Write-Verbose "The switch is over: $($_.Exception.Message)" }
    }
    Write-AppLog "This tray goes on where the one before it was: event=$($automation.Event) pending=$($automation.Pending) stage=$($automation.Stage) action=$($automation.Action)"
}

# --- what the user has chosen

# Tells whether a file has changed since it was read.
function Get-StudioDisplayFileStamp { param([string]$Path) return [IO.File]::GetLastWriteTimeUtc($Path).Ticks }

# Reads the settings again if they have changed. The progress window of the command line changes them, too.
function Update-StudioDisplayAutomationSettings {
    $path = Join-Path $automation.Root "StudioDisplaySettings.json"
    $stamp = Get-StudioDisplayFileStamp -Path $path
    if ($automation.Settings -and $stamp -eq $automation.SettingsAt) { return }

    $automation.Settings = Get-StudioDisplaySettings -Root $automation.Root
    if ($automation.Settings.Unreadable) {
        # Nobody knows what the user has switched off, so nothing starts by itself until the next start or the next choice.
        Write-AppLog "The settings cannot be read. They are kept as StudioDisplaySettings.unreadable.json, and nothing is repaired by itself for now."
        try {
            $aside = Join-Path $automation.Root "StudioDisplaySettings.unreadable.json"
            [IO.File]::Delete($aside)
            [IO.File]::Move($path, $aside)
        }
        catch { Write-AppLog "They could not be put aside: $($_.Exception.Message)" }
        $stamp = Get-StudioDisplayFileStamp -Path $path
    }
    $automation.SettingsAt = $stamp
}

# Changes settings. What the tray notes by itself is not written while nobody knows what the user had chosen.
function Set-StudioDisplayAutomationSetting {
    param([Parameter(Mandatory = $true)][hashtable]$Change, [switch]$ByUser)

    $settings = $automation.Settings
    $new = @{}
    foreach ($name in $Change.Keys) { if ($settings.$name -ne $Change[$name]) { $new[$name] = $Change[$name] } }
    if (-not $new.Count -and -not ($ByUser -and $settings.Unreadable)) { return }
    foreach ($name in $new.Keys) { $settings.$name = $new[$name] }
    if ($settings.Unreadable -and -not $ByUser) { return }
    try {
        $automation.Settings = Set-StudioDisplaySettings -Root $automation.Root -Change $(if ($settings.Unreadable) { $Change } else { $new })
        $automation.SettingsAt = Get-StudioDisplayFileStamp -Path (Join-Path $automation.Root "StudioDisplaySettings.json")
    }
    catch { Write-AppLog "The settings could not be saved: $($_.Exception.Message)" } # They hold until the next start.
}

# Earlier versions kept the simple display mode in a file of its own.
function Import-StudioDisplaySimpleMode {
    $path = Join-Path $automation.Root "StudioDisplayFastVisibleFallbackState.json"
    if (-not [IO.File]::Exists($path)) { return }
    $state = Read-StudioDisplayStateFile -Path $path
    $time = Get-StudioDisplayStateTime -State $state
    if ($state.Status -in "Requested", "Running", "Completed" -and $time -gt (Get-StudioDisplayStartTime) -and $time -ge (Get-StudioDisplayReconnectTime -Root $automation.Root)) {
        Set-StudioDisplayAutomationSetting -Change @{ Accepted = "Fallback"; AcceptedAt = $time }
    }
    try { [IO.File]::Delete($path) }
    catch { Write-AppLog "An old state file could not be removed: $($_.Exception.Message)" }
}

function Update-StudioDisplayAccepted {
    $accepted = $automation.Settings.Accepted
    if ($accepted -eq "Fallback") { $accepted = Get-StudioDisplayAccepted -Root $automation.Root -Settings $automation.Settings }
    if ($accepted -ne $automation.Settings.Accepted) { Set-StudioDisplayAutomationSetting -Change @{ Accepted = $accepted } }
    $automation.Accepted = $accepted
}

# Whether the tray may repair by itself. Reading and telling go on in any case.
function Test-StudioDisplayRepairsItself { return [bool]($automation.Settings.AutoRepair -and -not $automation.Settings.Unreadable -and -not $automation.Accepted) }

# Both displays may stay lit: the user wants it, has not been asked yet, or has just lit the built-in panel.
function Test-StudioDisplayMayStayLit { return ($automation.Settings.LitDisplays -ne "One" -or $automation.LapByUser) }

function Save-StudioDisplayRepairTries {
    param([int]$Video, [int]$Hdr, [switch]$HdrWithoutPanel)

    if ($Video -eq $automation.VideoTries -and $Hdr -eq $automation.HdrTries -and [bool]$HdrWithoutPanel -eq $automation.HdrTriedWithoutPanel) { return }
    $automation.VideoTries = $Video
    $automation.HdrTries = $Hdr
    $automation.HdrTriedWithoutPanel = [bool]$HdrWithoutPanel
    try {
        Write-StudioDisplayStateFile -Path (Join-Path $automation.Root "StudioDisplayAutomationState.json") -State ([ordered]@{
            Version = 1; UpdatedAt = (Get-Date).ToString("o")
            VideoTries = $Video; HdrTries = $Hdr; HdrTriedWithoutPanel = [bool]$HdrWithoutPanel
        })
    }
    catch { Write-AppLog "The number of repairs could not be saved: $($_.Exception.Message)" }
}

# Records what the tray decided, for its log, the observer and the details window. Action is one of Check, Wait, Act,
# Stop (until something changes), Complete and None (seen, but left alone). The same decision is recorded once.
function Save-StudioDisplayDecision {
    param(
        [Parameter(Mandatory = $true)][string]$Stage,
        [Parameter(Mandatory = $true)][string]$Action,
        [string]$Detail = ""
    )

    $display = $automation.Display
    $state = [ordered]@{
        Current5K = [bool]$display.Current5K
        FiveK60Enumerated = [bool]$display.FiveK60Enumerated
        HdrSupported = [bool]$display.HdrSupported
        HdrActive = [bool]$display.HdrActive
        BrightnessOk = [bool]$display.BrightnessOk
    }
    $decision = "$Stage $Action $($automation.Reason) $($state.Values)"
    if ($decision -eq $automation.Decision) { return }
    $automation.Decision = $decision
    $automation.Stage = $Stage
    $automation.Action = $Action

    Write-AppLog "Pipeline decision for $($automation.Reason): stage=$Stage action=$Action detail=$Detail"
    try {
        Write-StudioDisplayStateFile -Path (Join-Path $automation.Root "StudioDisplayHotplugPipelineDecision.json") -State ([ordered]@{
            Version = 2; UpdatedAt = (Get-Date).ToString("o"); Reason = $automation.Reason
            Stage = $Stage; Action = $Action; Detail = $Detail; State = $state
        })
    }
    catch { Write-AppLog "The decision could not be saved: $($_.Exception.Message)" }
}

# The automatic repair can do nothing more for now. It keeps looking, because Windows can recover by itself, but ever
# more rarely, because this can last for days.
function Stop-StudioDisplayRestore {
    param([Parameter(Mandatory = $true)][string]$Stage, [Parameter(Mandatory = $true)][string]$Detail)

    Save-StudioDisplayDecision -Stage $Stage -Action "Stop" -Detail $Detail
    Send-StudioDisplayResult -Stage $Stage
    $now = Get-Date
    $automation.NextLookAt = $now.AddSeconds([Math]::Max(6.0, [Math]::Min(45.0, ($now - $automation.ProblemSince).TotalSeconds / 10)))
}

function Send-StudioDisplayResult {
    param([Parameter(Mandatory = $true)][string]$Stage)

    if ($automation.ResultOwed) { $automation.Notice = $Stage }
    $automation.ResultOwed = $false
}

# What is still missing is not repaired by itself. Ends the round, or the tray would look every three seconds.
function Close-StudioDisplayRound {
    param([string]$Detail)

    Save-StudioDisplayDecision -Stage "RepairOff" -Action "None" -Detail $Detail
    $automation.Pending = $false
    $automation.NextLookAt = (Get-Date).AddSeconds(45)
    Send-StudioDisplayResult -Stage "RepairOff"
}

# --- the connection

# Takes a sample of the connection. Windows reports a change piece by piece, so an event needs the same answer twice.
function Update-StudioDisplayConnection {
    $now = Get-Date
    $never = [DateTime]::MinValue
    $connection = Get-StudioDisplayConnectionSnapshot
    $automation.Connection = $connection
    $automation.Ready = $false
    if (-not $connection.Known) {
        $automation.Samples = $automation.AbsentSamples = $automation.UsbSamples = 0
        $automation.UnknownSamples++
        return
    }

    $automation.UnknownSamples = 0
    if (-not $connection.StudioAvailable) { $automation.XdrMissed = $true }
    $automation.Samples = if ($connection.Signature -eq $automation.Signature) { [Math]::Min(2, $automation.Samples + 1) } else { 1 }
    $automation.Signature = $connection.Signature
    $automation.UsbSamples = if ($connection.UsbPresent -eq $true) { [Math]::Min(2, $automation.UsbSamples + 1) } else { 0 }
    $absent = -not $connection.StudioAvailable -and -not $connection.StudioActive -and $connection.UsbPresent -eq $false
    if (-not $absent) { $automation.OutSince = $never } elseif ($automation.OutSince -eq $never) { $automation.OutSince = $now }
    $automation.AbsentSamples = if ($absent -and $now -ge $automation.AbsenceCountsFrom) { $automation.AbsentSamples + 1 } else { 0 }
    if ($automation.AbsentSamples -eq 2) { Set-StudioDisplayUnplugged }
    if ($automation.Samples -lt 2) { return }

    $afterRepair = $automation.AfterRepair
    $automation.Ready = [bool]$connection.StudioAvailable
    $back = $automation.Ready -and $automation.UsbSamples -eq 2
    if ($back -and $automation.AfterWake) {
        # The display is back after the PC woke up, so from now on a missing one was unplugged.
        $automation.AfterWake = $false
        if (-not $afterRepair) { $automation.AbsenceCountsFrom = $never }
    }
    if ($back -and $automation.Unplugged) {
        $automation.Unplugged = $false
        $late = $afterRepair -or ($automation.UnpluggedAt - $automation.RepairEndedAt).TotalSeconds -lt 90
        $automation.LateReturns = if ($late) { $automation.LateReturns + 1 } else { 0 }
        $automation.Event = "Reconnect"
    }
    elseif ($automation.Ready -and $automation.Baseline -and $automation.Baseline -ne $connection.Signature -and -not $automation.Event -and
        -not ($automation.LeaveAlone -and $afterRepair)) {
        # What a repair that was ended has changed is no event: the next repair would begin by itself.
        $automation.Event = "Topology"
        # Windows lights the built-in panel by itself only where the XDR was away. Otherwise somebody wanted it. While the
        # repair waits for the lid to be opened, the panel comes with it.
        $settled = -not $automation.Pending -or ($automation.Action -eq "Stop" -and -not $automation.HdrTriedWithoutPanel)
        $automation.LapByUser = $connection.InternalActive -and -not $automation.XdrMissed -and $settled -and
            -not $afterRepair -and ($now - $automation.LastLayoutTryAt).TotalSeconds -gt 60
    }
    if ($automation.Ready) { $automation.XdrMissed = $false }
    if ($automation.Event -eq "Topology" -and $afterRepair) { $automation.QuietRound = $true }
    if ($back -and $afterRepair) {
        # The display is back, so from now on a missing one was unplugged.
        $automation.AfterRepair = $false
        $automation.AbsenceCountsFrom = $never
        # The layout may have changed in the last moments of the repair, for example because the lid was opened. One
        # that the user has insisted on stays, and so does everything after a repair that was ended.
        if (-not $automation.Pending -and -not $automation.Event -and -not $connection.ExternalOnly -and -not $automation.LeaveAlone -and $automation.Stage -ne "LayoutSwitchFailed") {
            $automation.Event = "Topology"
            $automation.QuietRound = $true
        }
    }
    $automation.Baseline = $connection.Signature
    if ($connection.StudioActive) { $automation.PairBefore = [bool]$connection.InternalActive }
}

# The cable has come out. That counts as an attempt to help, whether the user was asked for it or not.
function Set-StudioDisplayUnplugged {
    $automation.Unplugged = $true
    $automation.UnpluggedAt = Get-Date
    if ($automation.Settings.TroubleSince -ne [DateTime]::MinValue) { Set-StudioDisplayAutomationSetting -Change @{ TriedReplug = $true } }
}

# Forgets the last layout, so that what the tool itself has just changed is not taken for an event.
function Reset-StudioDisplayConnectionBaseline {
    $automation.Baseline = ""
    $automation.Samples = $automation.AbsentSamples = $automation.UsbSamples = 0
    $automation.VideoWorked = $false
}

# Begins a new round of checks after an event and allows again what the event may have made possible.
function Start-StudioDisplayRestore {
    $cause = $automation.Event
    $now = Get-Date
    $never = [DateTime]::MinValue
    $automation.Event = ""
    $automation.LeaveAlone = $false
    $automation.Reading = $null
    if ($cause -ne "Topology") { $automation.LapByUser = $false }
    if ($cause -in "Reconnect", "Resume") { $automation.Series = $false }
    if ($cause -ne "Topology" -or -not $automation.QuietRound) {
        $automation.RoundStartedAt = $now
        $automation.UnreadSince = $never
    }
    $automation.QuietRound = $false
    $automation.Reason = switch ($cause) {
        "Reconnect" { "automatic Thunderbolt hot-plug restore" }
        "Resume" { "automatic display restore after power resume" }
        "Topology" { "automatic Thunderbolt display topology restore" }
        default { "tray startup display restore" }
    }
    $automation.Pending = $true
    $automation.NextLookAt = $never
    $automation.Problem = ""
    if ($cause -ne "Topology") { $null = Get-StudioDisplayLookBrightness -Fresh } # The last answer is from before.
    $automation.VideoWorked = $false
    $automation.HdrSwitchTries = 0
    $automation.NextHdrSwitchAt = $never
    # Windows or the user may undo the switch at once, which is an event as well. Do not answer that without end.
    if ($cause -ne "Topology" -or ($now - $automation.LastLayoutTryAt).TotalSeconds -gt 60) {
        $automation.LayoutTries = 0
        $automation.NextLayoutTryAt = $never
    }

    $mayRebuildLink = $false
    switch ($cause) {
        "Reconnect" {
            try {
                Write-StudioDisplayStateFile -Path (Join-Path $automation.Root "StudioDisplayPhysicalReenumerationState.json") -State ([ordered]@{
                    Version = 2; UpdatedAt = $now.ToString("o"); Event = "Reconnected"
                    DisplayTopologySignature = $automation.Connection.Signature
                })
            }
            catch { Write-AppLog "The new connection could not be recorded: $($_.Exception.Message)" }
            # A link that needs minutes after every repair must not start the count again each time.
            if ($automation.LateReturns -le 1) { Save-StudioDisplayRepairTries }
            $automation.RetryAt = $automation.TaskRetryAt = $never
            $mayRebuildLink = $automation.HdrTries -lt 2
        }
        "Resume" {
            Save-StudioDisplayRepairTries -Hdr $automation.HdrTries -HdrWithoutPanel:$automation.HdrTriedWithoutPanel
            $automation.RetryAt = $never
            # A rebuild that failed twice on this connection will not help a third time.
            $mayRebuildLink = $automation.HdrTries -lt 2
        }
        "Startup" {
            # If no repair has run since Windows was switched on, the display has just got its power back.
            $repairedAt = "StudioDisplayRepairRun.json", "StudioDisplayLastFailureState.json", "StudioDisplayKnownGoodState.json" |
                ForEach-Object { Get-StudioDisplayStateTime -State (Read-StudioDisplayStateFile -Path (Join-Path $automation.Root $_)) }
            $mayRebuildLink = -not ($repairedAt | Where-Object { $_ -ge (Get-StudioDisplayStartTime) })
        }
    }
    if ($mayRebuildLink -and -not $automation.Settings.HdrOffByUser) {
        try { Save-StudioDisplayNativeHdrRequest -Root $automation.Root -Reason $automation.Reason }
        catch { Write-AppLog "The rebuild for HDR could not be requested: $($_.Exception.Message)" }
    }

    Write-AppLog "Queued Studio Display restore. event=$cause topology=$($automation.Connection.Signature)"
    Save-StudioDisplayDecision -Stage "Checking" -Action "Check" -Detail "event=$cause"
    Start-StudioDisplayObserver
}

# The observer writes a report about what follows. It changes nothing and ends by itself.
function Start-StudioDisplayObserver {
    try {
        if (Get-StudioDisplayPidFileProcess -Path (Join-Path $automation.Root "StudioDisplayPassiveHotplugObserver.pid")) { return }
        Start-StudioDisplayScript -Path (Join-Path $automation.Root "Watch-StudioDisplayHotplugAutomation.ps1") -Arguments @(
            "-InstallRoot", "`"$($automation.Root)`"", "-ExitAfterTaskCompletes", "-RunLabel", "`"$($automation.Reason)`""
        ) | Out-Null
    }
    catch { Write-AppLog "The passive observer could not be started: $($_.Exception.Message)" }
}

# --- switches that need no administrator rights

# Kind tells what the switch is for: Layout and Hdr are the tray's own, UserHdr and UserBoth were asked for in the panel,
# Pair lights the built-in panel again after a repair, and Soft is the simple display mode.
function Start-StudioDisplayChild {
    param([Parameter(Mandatory = $true)][string]$Name, [Parameter(Mandatory = $true)][string]$Script, [string[]]$Arguments, [string]$Kind = "Layout", [string]$Goal = "")

    try {
        $process = Start-StudioDisplayScript -Path (Join-Path $automation.Root $Script) -Arguments $Arguments
        $automation.Child = @{ Name = $Name; Kind = $Kind; Goal = $Goal; Process = $process; EndsAt = (Get-Date).AddSeconds(60); Ending = $null }
        Write-AppLog "Started: $Name."
    }
    catch {
        Write-AppLog "Could not start ${Name}: $($_.Exception.Message)"
        Complete-StudioDisplayChild -Child @{ Name = $Name; Kind = $Kind; Goal = $Goal } -ExitCode 1
    }
}

# Lines a switch up that the user wants. Another one of its kind that still waits is no longer wanted.
function Add-StudioDisplayWish {
    param([Parameter(Mandatory = $true)][hashtable]$Child)

    Remove-StudioDisplayWish -Kind $Child.Kind
    $automation.Wishes.Add($Child)
}

function Remove-StudioDisplayWish {
    param([Parameter(Mandatory = $true)][string]$Kind)
    for ($i = $automation.Wishes.Count - 1; $i -ge 0; $i--) { if ($automation.Wishes[$i].Kind -eq $Kind) { $automation.Wishes.RemoveAt($i) } }
}

# Returns whether the last switch is still at work. One that hangs is ended after a minute.
function Test-StudioDisplayChildRunning {
    $child = $automation.Child
    if (-not $child) {
        if (-not $automation.Wishes.Count) { return $false }
        $next = $automation.Wishes[0]
        $automation.Wishes.RemoveAt(0)
        Start-StudioDisplayChild @next
        return [bool]$automation.Child
    }
    $code = 1
    if ($child.Ending) {
        if (-not (Receive-StudioDisplayLaneWork -Work $child.Ending)) { return $true }
    }
    elseif ($child.Process -and -not $child.Process.HasExited) {
        if ((Get-Date) -ge $child.EndsAt -and (Test-StudioDisplayLaneFree -Name Work)) {
            Write-AppLog "Stopped after 60 seconds without a result: $($child.Name)."
            $child.Ending = Start-StudioDisplayLaneWork -Name Work -Parameter @{ Process = $child.Process } -Script { param($Process) Stop-StudioDisplayProcessTree -Process $Process }
        }
        return $true
    }
    elseif ($child.Process) {
        $code = $child.Process.ExitCode
        Write-AppLog "Ended with exit code ${code}: $($child.Name)."
    }
    else {
        # The exit code only counts for the simple display mode, and what the display does now tells the same.
        Write-AppLog "Ended while the tray was started again: $($child.Name)."
        $display = Get-StudioDisplayRuntimeState -SkipBrightness
        $code = if (-not $display.Connection.StudioActive) { 4 } elseif ($display.Current5K) { 1 } else { 0 }
    }

    if ($child.Process) { $child.Process.Dispose() }
    $automation.Child = $null
    $automation.NextLookAt = [DateTime]::MinValue
    Reset-StudioDisplayConnectionBaseline
    Complete-StudioDisplayChild -Child $child -ExitCode $code
    return $false
}

# Settles what the user has asked for. What the display does now counts, not the exit code of the switch: Windows can
# refuse to switch HDR off without an error.
function Complete-StudioDisplayChild {
    param([Parameter(Mandatory = $true)][hashtable]$Child, [int]$ExitCode)

    switch ($Child.Kind) {
        "UserHdr" {
            $on = $Child.Goal -eq "On"
            $display = Get-StudioDisplayRuntimeState -SkipBrightness
            if ($display.HdrKnown -and $display.HdrActive -eq $on) {
                Set-StudioDisplayAutomationSetting -Change @{ HdrOffByUser = -not $on }
                $automation.HdrSwitched = $true # Until the next look the panel shows the old state, so the request ends with that.
            }
            else {
                # Windows no longer offers HDR at all. So the user is not the one who keeps it off.
                if ($on -and $display.HdrKnown -and -not $display.HdrSupported) { Set-StudioDisplayAutomationSetting -Change @{ HdrOffByUser = $false } }
                Complete-StudioDisplayRequest -Kind Hdr -State Failed
            }
        }
        "UserBoth" {
            $lit = Get-StudioDisplayConnectionSnapshot
            Complete-StudioDisplayRequest -Kind Layout -State $(if ($lit.StudioActive) { "Done" } else { "Failed" })
            if (-not $automation.Event) { $automation.Event = "Topology" } # Somebody has to switch HDR on for the XDR.
        }
        "Soft" { Complete-StudioDisplaySimpleMode -ExitCode $ExitCode }
    }
}

# Reads 5K60 and HDR for the panel and does nothing about them.
function Read-StudioDisplayNow {
    $display = Get-StudioDisplayLook
    if ($display) { Save-StudioDisplayReading -Display $display }
}

# Returns a look at the display, or nothing if the displays have changed a moment ago. The next sample shows how. The
# backlight is read in a lane, because the display can take its time to answer: $null means that it has not answered yet.
function Get-StudioDisplayLook {
    $display = Get-StudioDisplayRuntimeState -SkipBrightness
    if (-not $display.Connection.StudioActive -or $display.ExternalOnly -ne $automation.Connection.ExternalOnly) { return }
    $display.BrightnessOk = (Get-StudioDisplayLookBrightness).Ok
    $display
}

# Notes what a look has shown: since when something is missing, and what the user has changed.
function Save-StudioDisplayReading {
    param([Parameter(Mandatory = $true)][object]$Display)

    $now = Get-Date
    $never = [DateTime]::MinValue
    $automation.Display = $Display
    $automation.DisplayAt = $now
    if (-not ($Display.ModeKnown -and $Display.HdrKnown)) { return }
    if ($automation.HdrSwitched) {
        $automation.HdrSwitched = $false
        Complete-StudioDisplayRequest -Kind Hdr
    }

    $settings = $automation.Settings
    $video = $Display.Current5K -and $Display.FiveK60Enumerated
    $change = @{}

    # HDR that was on and is off now, with nothing in between that could have done it: the user has switched it off. A new
    # connection, sleep and a repair make the tray forget the last reading.
    $last = $automation.Reading
    $signature = $Display.Connection.Signature
    $hdrOff = $settings.HdrOffByUser
    if ($Display.HdrActive) { $hdrOff = $false }
    elseif ($last.HdrActive -and $last.Signature -eq $signature -and $Display.HdrSupported) { $hdrOff = $true }
    $change.HdrOffByUser = $hdrOff
    $automation.Reading = @{ HdrActive = $Display.HdrActive; Signature = $signature }

    # Another resolution: Windows still offers 5K60, so somebody has chosen it. If that lasts, but 5K60 is gone as well, it is
    # a fault after all.
    if ($video) { $automation.VideoWorked = $true }
    if ($Display.FiveK60Enumerated) { $automation.NotListedSince = $never }
    elseif ($automation.NotListedSince -eq $never) { $automation.NotListedSince = $now }
    $accepted = $automation.Accepted
    if (-not $accepted -and $automation.VideoWorked -and $Display.FiveK60Enumerated -and -not $Display.Current5K) { $accepted = "Mode" }
    elseif ($accepted -eq "Mode" -and $video) { $accepted = "" }
    elseif ($accepted -in "Mode", "Hdr", "Lum" -and $automation.NotListedSince -ne $never -and ($now - $automation.NotListedSince).TotalSeconds -ge 30) { $accepted = "" }

    $bright = $Display.BrightnessOk
    if ($video -and ($Display.HdrActive -or ($hdrOff -and $bright))) {
        # Everything works, so the trouble is over. If it was there before this round and nobody has repaired anything, the
        # user hears about it.
        if ($settings.TroubleSince -ne $never -and $settings.TroubleSince -lt $automation.RoundStartedAt -and -not $accepted -and
            -not $automation.ResultOwed -and $automation.RepairEndedAt -lt $automation.RoundStartedAt) { $automation.Notice = "Back" }
        $automation.GoodAt = $now
        $accepted = ""
        $change.TroubleSince = $never
        $change.TriedReplug = $change.TriedReboot = $false
        $change.FailedRepairs = 0
    }
    elseif ($settings.TroubleSince -eq $never -and $accepted -ne "Mode" -and -not ($video -and $hdrOff -and $null -eq $bright)) {
        # What a repair has left behind is as old as the repair, or its result would count as one of an earlier trouble.
        $run = Get-StudioDisplayLastRun
        $startedAt = Get-StudioDisplayStateTime -State $run -Name StartedAt
        $change.TroubleSince = if ($automation.RepairEndedAt -gt $automation.GoodAt -and $startedAt -gt $automation.GoodAt) { $startedAt } else { $now }
    }
    elseif ($settings.TroubleSince -ne $never -and -not $settings.TriedReboot -and (Get-StudioDisplayBootTime) -gt $settings.TroubleSince) { $change.TriedReboot = $true }

    if ($accepted -ne $automation.Accepted) {
        $change.Accepted = $automation.Accepted = $accepted
        $change.AcceptedAt = if ($accepted) { $now } else { $never }
    }
    Set-StudioDisplayAutomationSetting -Change $change
}

function Start-StudioDisplayExternalOnlySwitch {
    $now = Get-Date
    if ($now -lt $automation.NextLayoutTryAt) { return }
    if ($automation.LayoutTries -ge 4) {
        Read-StudioDisplayNow
        Stop-StudioDisplayRestore -Stage "LayoutSwitchFailed" -Detail "Four switches did not make the XDR the only display. topology=$($automation.Connection.Signature)"
        return
    }

    $automation.NextLayoutTryAt = $now.AddSeconds((6, 12, 24, 24)[$automation.LayoutTries])
    $automation.LastLayoutTryAt = $now
    $automation.LayoutTries++
    Save-StudioDisplayDecision -Stage "SwitchingLayout" -Action "Act" -Detail "topology=$($automation.Connection.Signature)"
    Start-StudioDisplayChild -Name "switch to the XDR as the only display, attempt $($automation.LayoutTries)" `
        -Script "Repair-StudioDisplayExternalMode.ps1" -Arguments "-Topology", "External", "-TopologyOnly"
}

function Start-StudioDisplayHdrSwitch {
    $now = Get-Date
    if ($now -lt $automation.NextHdrSwitchAt) { return }
    if ($automation.HdrSwitchTries -ge 4) {
        Stop-StudioDisplayRestore -Stage "HdrSwitchFailed" -Detail "Windows supports HDR but did not switch it on after four requests. $($automation.Display.Detail)"
        return
    }

    $automation.NextHdrSwitchAt = $now.AddSeconds(45)
    $automation.HdrSwitchTries++
    Save-StudioDisplayDecision -Stage "SwitchingHdrOn" -Action "Act" -Detail $automation.Display.Detail
    Start-StudioDisplayChild -Name "switch HDR on, attempt $($automation.HdrSwitchTries)" `
        -Script "Set-StudioDisplayHdrState.ps1" -Kind Hdr -Arguments "-Enable", "-StudioDisplayOnly", "-SkipDxDiagFallback"
}

# --- repairs

# Every repair holds this mutex for as long as it works on the display. A search for the display holds it, too, so that no
# repair begins meanwhile, but it is none.
function Test-StudioDisplayRepairRunning {
    return (-not $automation.Scan -and $automation.Approval.Kind -ne "Scan" -and (Test-StudioDisplayMutexHeld -Name "StudioDisplayXdrTargetRefresh"))
}

# Returns the record of the last repair. It is read again when its file has changed.
function Get-StudioDisplayLastRun {
    $stamp = Get-StudioDisplayFileStamp -Path (Join-Path $automation.Root "StudioDisplayRepairRun.json")
    if ($stamp -ne $automation.ResultAt) {
        $automation.Result = Get-StudioDisplayRepairRun -Root $automation.Root
        $automation.ResultAt = $stamp
    }
    $automation.Result
}

# A repair that was ended from outside leaves its record open. After the next start of Windows, that would look like
# a repair that brought Windows down.
function Close-StudioDisplayStoppedRepair {
    $run = Get-StudioDisplayRepairRun -Root $automation.Root
    if ($run.State -ne "Running" -or (Get-StudioDisplayStateTime -State $run) -lt (Get-StudioDisplayBootTime)) { return }
    $process = Get-Process -Id ([int]$run.ProcessId) -ErrorAction SilentlyContinue
    if ($process.ProcessName -in "powershell", "pwsh") { return }
    try {
        Set-StudioDisplayRepairRun -Root $automation.Root -Change @{
            State = "Finished"; ExitCode = 1; Reason = "Stopped"; Detail = "The repair ended without a result."
        }
    }
    catch { Write-AppLog "The record of the stopped repair could not be closed: $($_.Exception.Message)" }
}

# Follows a repair from its start to its result and returns whether one is under way. It may switch displays and
# restart the link, so what the connection does meanwhile counts for nothing.
function Test-StudioDisplayRepairUnderWay {
    $now = Get-Date
    $launch = $automation.Launch
    if (Test-StudioDisplayRepairRunning) {
        $automation.RepairSeen = $true
        # The scheduled task still verifies the result after the repair itself.
        if ($launch) { $launch.Deadline = $now.AddSeconds(60) }
        return $true
    }
    if (-not $launch -and -not $automation.RepairSeen) { return $false }

    $run = Get-StudioDisplayRepairRun -Root $automation.Root
    $finished = $launch -and $run.State -eq "Finished" -and (Get-StudioDisplayStateTime -State $run) -ge $launch.At
    if ($launch -and -not $finished -and $now -lt $launch.Deadline) {
        try { $gone = $launch.Process -and $launch.Process.HasExited }
        catch { $gone = $false } # Windows can refuse to tell this about a process with higher rights.
        if (-not $gone) { return $true }
    }
    Complete-StudioDisplayRepair -Finished:$finished
    return $false
}

function Complete-StudioDisplayRepair {
    param([switch]$Finished)

    $now = Get-Date
    $launch = $automation.Launch
    $worked = $automation.RepairSeen
    $ending = $automation.Ending
    $automation.Launch = $automation.View = $automation.Ending = $null
    $automation.RepairSeen = $false
    $automation.AbsenceCountsFrom = $now.AddSeconds(60)
    $automation.AfterRepair = $true
    $automation.RepairEndedAt = $now
    $automation.LapByUser = $automation.LeaveAlone = $false
    $automation.Display = $automation.Reading = $null # They show the time before the repair.
    $automation.NextLookAt = [DateTime]::MinValue
    $automation.Problem = ""
    Reset-StudioDisplayConnectionBaseline

    $open = (Get-StudioDisplayRepairRun -Root $automation.Root).State -eq "Running"
    Close-StudioDisplayStoppedRepair
    $run = Get-StudioDisplayRepairRun -Root $automation.Root
    if ($launch -and $run.LogPath) { $automation.LastLaunch = @{ LogPath = [string]$run.LogPath; ByUser = -not $launch.Problem; Missing = $launch.Missing; HadHdr = $launch.HadHdr } }
    if ($run.Reason -eq "Unplugged") { Set-StudioDisplayUnplugged } # The repair has made sure of it.
    # A repair makes the XDR the only lit display. If the user wants both, the built-in panel is lit again.
    $automation.RestorePair = $automation.PairBefore -and $automation.Settings.LitDisplays -ne "One" -and $worked -and $ending.Then -ne "Fallback"

    if ($ending -and -not ($Finished -and $run.ExitCode -eq 0)) {
        Complete-StudioDisplayEndedRepair -Then $ending.Then -Run $run
        return
    }
    if ($run.ExitCode -eq 0 -or $run.Reason -eq "Brightness") { $automation.Series = $false } # No repair follows by itself.
    if (-not $launch.Problem) {
        Write-AppLog "A display repair that this tray did not start by itself has ended."
        $automation.ResultOwed = [bool]$launch
        # Whoever repairs by hand decides what comes next, so the tray only shows the state. A tray that has just
        # started cannot know who began the repair and checks the display as usual.
        if ($automation.Event -ne "Startup") {
            $automation.Event = ""
            $automation.Pending = $false
        }
        return
    }

    $result = if ($Finished -or $open) { "code $($run.ExitCode) ($($run.Reason)) $($run.Detail)" } else { "no result" }
    Write-AppLog "The automatic repair of $($launch.Problem) has ended: $($result.TrimEnd())."
    # If it has changed nothing, 0 and 8 say that it found nothing to do or something in its way. After a loss of 5K60,
    # so do 3 and 7, because only HDR was missing any more.
    $idle = -not $run.Disruptive -and $run.ExitCode -in $(if ($launch.Problem -eq "Video") { 0, 3, 7, 8 } else { 0, 8 })
    if (($Finished -or $open) -and -not $idle) {
        $automation.ResultOwed = [bool]$run.Disruptive -or $automation.ResultOwed
        # An error comes back with every new try, so it uses up the permission to rebuild the link.
        if ($launch.Problem -eq "Hdr" -and $run.ExitCode -eq 1) { Remove-StudioDisplayNativeHdrRequest -Root $automation.Root }
    }
    elseif ($Finished -or $open -or -not $worked) {
        # Then it does not count, and neither does one that never began.
        $before = $launch.Before
        Save-StudioDisplayRepairTries @before
    }
    # 0 and 3 say that 5K60 works, and the rebuild for HDR that may follow is a repair of another kind.
    $videoWorks = $Finished -and $run.ExitCode -in 0, 3
    $automation.RetryAt = if ($videoWorks) { [DateTime]::MinValue } else { $now.AddSeconds(90) }

    if ($run.Reason -eq "Stopped" -and ($Finished -or $open)) {
        # It has ended itself because the screen stayed black for too long, or it broke down. Whatever comes next, the user
        # begins it: another black screen without anybody asking for it would be worse than a missing HDR.
        Stop-StudioDisplayRestore -Stage $(if ($launch.Problem -eq "Video") { "VideoFailed" } else { "HdrClosed" }) -Detail "The repair has stopped: $($run.Detail)"
        $automation.Pending = $automation.Series = $false
        $automation.LeaveAlone = $true
    }
}

# The user has ended the repair, so nothing follows it by itself.
function Complete-StudioDisplayEndedRepair {
    param([string]$Then, [object]$Run)

    $automation.Event = ""
    $automation.ResultOwed = $false
    $automation.Series = $false
    $automation.LeaveAlone = $true
    $automation.EndedLog = [string]$Run.LogPath
    Remove-StudioDisplayNativeHdrRequest -Root $automation.Root
    try { Remove-StudioDisplayRepairStop -Root $automation.Root }
    catch { Write-AppLog "The request to end the repair could not be removed: $($_.Exception.Message)" }
    Close-StudioDisplayRound -Detail "The user has ended the repair."
    $automation.NextLookAt = [DateTime]::MinValue
    if ($Then -eq "Fallback") { $automation.Soft = @{ Until = (Get-Date).AddSeconds(60) } }
    else { $automation.Notice = "Ended" }
}

# Keeps up with the files of a running repair: its progress, and when something last moved in them. If the user wants to end
# it, the request can be written only when its log is known, because an automatic repair names its log itself.
function Update-StudioDisplayRepairView {
    $now = Get-Date
    $launch = $automation.Launch
    if (-not $automation.View) { $automation.View = @{ LogPath = [string]$launch.LogPath; Progress = $null; Sign = ""; SignAt = $now; Written = "" } }
    $view = $automation.View
    if (-not $view.LogPath -or -not $view.Progress) {
        $since = if ($launch) { $launch.At.AddSeconds(-5) } else { [DateTime]::MinValue }
        $progress = Find-StudioDisplayRunningProgress -LogPath $view.LogPath -Since $since
        if ($progress) { $view.LogPath = [string]$progress.LogPath; $view.Progress = $progress }
    }
    if (-not $view.LogPath) { return }

    $progressPath = [IO.Path]::ChangeExtension($view.LogPath, ".progress.json")
    $written = "$(Get-StudioDisplayFileStamp -Path $progressPath)"
    if ($written -ne $view.Written) {
        $progress = Read-StudioDisplayStateFile -Path $progressPath
        if ($progress) { $view.Progress = $progress; $view.Written = $written }
    }
    $sign = "$written $(Get-StudioDisplayFileStamp -Path $view.LogPath)"
    if ($sign -ne $view.Sign) { $view.Sign = $sign; $view.SignAt = $now }

    $ending = $automation.Ending
    if ($ending -and -not $ending.LogPath) {
        $ending.LogPath = $view.LogPath
        try { Save-StudioDisplayRepairStop -Root $automation.Root -LogPath $view.LogPath -Then $ending.Then }
        catch {
            $ending.LogPath = ""
            Write-AppLog "The repair could not be asked to end: $($_.Exception.Message)"
        }
    }
}

# Returns the progress of the repair that writes this log, or of the one that has begun since then. Without a time, only that
# of a repair that still runs.
function Find-StudioDisplayRunningProgress {
    param([string]$LogPath, [DateTime]$Since)

    if ($LogPath) { return (Read-StudioDisplayStateFile -Path ([IO.Path]::ChangeExtension($LogPath, ".progress.json"))) }
    $reports = Join-Path $automation.Root "reports"
    if (-not [IO.Directory]::Exists($reports)) { return }
    $files = [IO.Directory]::GetFiles($reports, "StudioDisplay*.progress.json") | Sort-Object { [IO.File]::GetLastWriteTimeUtc($_) } -Descending | Select-Object -First 3
    foreach ($file in $files) {
        $progress = Read-StudioDisplayStateFile -Path $file
        if (-not $progress.ProcessId) { continue }
        if ($Since -ne [DateTime]::MinValue) { if ((ConvertTo-StudioDisplayProgressTime $progress.UpdatedAt).LocalDateTime -ge $Since) { return $progress } }
        elseif ($progress.Status -eq "Running" -and (Test-StudioDisplayProgressOwner $progress)) { return $progress }
    }
}

function Start-StudioDisplayAutomaticRepair {
    param([Parameter(Mandatory = $true)][ValidateSet("Video", "Hdr")][string]$Problem)

    $now = Get-Date
    if ($automation.Scan) { return } # It holds what a repair needs.
    if (Get-StudioDisplayInterruptedRepair -Root $automation.Root) {
        Stop-StudioDisplayRestore -Stage "InterruptedRepair" -Detail "Windows went down during the last repair. The next one waits for a new connection or for the user."
        return
    }
    $automation.RecentRepairs = @($automation.RecentRepairs | Where-Object { $_ -gt $now.AddHours(-1) })
    if ($automation.RecentRepairs.Count -ge 8) {
        Stop-StudioDisplayRestore -Stage "RepairLimit" -Detail "Eight automatic repairs have run within an hour."
        return
    }
    if ($now -lt $automation.TaskRetryAt) { return }
    if ($now -lt $automation.RetryAt) {
        Save-StudioDisplayDecision -Stage "RepairPause" -Action "Wait" -Detail "The next repair of $Problem starts after $($automation.RetryAt.ToString('HH:mm:ss'))."
        return
    }

    Save-StudioDisplayDecision -Stage "Repairing$Problem" -Action "Act" -Detail $automation.Display.Detail
    if (-not (Start-StudioDisplayRepairTask)) { return }
    Start-StudioDisplayObserver # The one of the event may have ended long ago.
    $before = @{ Video = $automation.VideoTries; Hdr = $automation.HdrTries; HdrWithoutPanel = $automation.HdrTriedWithoutPanel }
    $automation.Launch = @{ Problem = $Problem; At = $now; Deadline = $now.AddSeconds(60); Process = $null; Before = $before; LogPath = ""; Missing = $Problem; HadHdr = [bool]$automation.Display.HdrActive }
    $automation.Series = $true
    $automation.SoftFailedAt = [DateTime]::MinValue
    $automation.Notice = "AutoStart" # before the screen goes black
    $automation.RecentRepairs += $now
    $tries = $before.Clone()
    $tries[$Problem]++
    if ($Problem -eq "Hdr") { $tries.HdrWithoutPanel = $automation.Connection.AvailableInternalTargetCount -eq 0 }
    Save-StudioDisplayRepairTries @tries
    Write-AppLog "Started scheduled integrated Studio Display auto repair for $($automation.Reason) through task '$($automation.TaskName)'. problem=$Problem"
}

# Returns the repair task, or nothing. Its COM interface answers within milliseconds; the cmdlets for it take a second.
function Get-StudioDisplayRepairTask {
    try {
        if (-not $script:studioDisplaySchedule) {
            $service = New-Object -ComObject Schedule.Service
            $service.Connect()
            $script:studioDisplaySchedule = $service
        }
        $script:studioDisplaySchedule.GetFolder("\").GetTask($automation.TaskName)
    }
    catch { Write-Verbose "The task was not found: $($_.Exception.Message)" }
}

function Update-StudioDisplayPermission {
    $task = Get-StudioDisplayRepairTask
    $automation.Permission = [bool]($task -and (Test-StudioDisplayRepairTask -Task $task -ScriptPath (Join-Path $automation.Root "Invoke-StudioDisplayAutoRepair.ps1")))
    $automation.NextPermissionAt = (Get-Date).AddMinutes(1)
}

# Starts the elevated task and returns whether that worked. If it cannot run, the panel says so, and Windows asks for the
# permission only when the user wants to give it.
function Start-StudioDisplayRepairTask {
    $task = Get-StudioDisplayRepairTask
    try {
        if (-not $task) { throw "It is not registered." }
        # Whoever refuses the permission at an update still has the task of the earlier version. That one must not go on.
        if (-not (Test-StudioDisplayRepairTask -Task $task -ScriptPath (Join-Path $automation.Root "Invoke-StudioDisplayAutoRepair.ps1"))) { throw "It is disabled or comes from an earlier version." }
        [void]$task.Run($null)
        return $true
    }
    catch { Write-AppLog "The task '$($automation.TaskName)' could not be started: $($_.Exception.Message)" }

    $automation.TaskRetryAt = (Get-Date).AddMinutes(5)
    Update-StudioDisplayPermission
    if ("$($task.State)" -in "1", "Disabled") {
        Stop-StudioDisplayRestore -Stage "TaskDisabled" -Detail "The repair task was disabled. It stays that way until the user registers it again."
    }
    else { Stop-StudioDisplayRestore -Stage "TaskUnavailable" -Detail "The repair task is missing or cannot run." }
    return $false
}

# --- what the user asks for in the panel

# Begins a request and returns it. The panel follows its State: Running, Done, Failed, Refused (Windows was told no),
# Missing (there is no such script) or Foreign (another repair is at work).
function New-StudioDisplayRequest {
    param([Parameter(Mandatory = $true)][string]$Kind, [string]$Goal = "")

    $automation.LastRequest++
    $automation.Requests[$Kind] = @{ Id = $automation.LastRequest; Goal = $Goal; State = "Running"; Reason = ""; At = Get-Date }
    $automation.Requests[$Kind]
}

function Complete-StudioDisplayRequest {
    param([Parameter(Mandatory = $true)][string]$Kind, [string]$State = "Done", [string]$Reason = "")

    $request = $automation.Requests[$Kind]
    if (-not $request -or $request.State -ne "Running") { return }
    $request.State = $State
    $request.Reason = $Reason
    if ($State -ne "Done") { Write-AppLog "The request $Kind $($request.Goal) has ended: $State $Reason".TrimEnd() }
}

# Starts a script that needs administrator rights. Windows asks the user, who can take minutes to answer, so the question
# waits in a lane. Update-StudioDisplayApproval goes on with the answer.
function Start-StudioDisplayApproval {
    param([Parameter(Mandatory = $true)][ValidateSet("Repair", "Permission", "Scan")][string]$Kind, [Parameter(Mandatory = $true)][string]$Script, [string[]]$Arguments = @(), [string]$LogPath = "")

    $path = Join-Path $automation.Root $Script
    if (-not [IO.File]::Exists($path)) { Complete-StudioDisplayRequest -Kind $Kind -State Missing -Reason ""; return }
    if ($automation.Approval) { Complete-StudioDisplayRequest -Kind $Kind -State Failed; return }
    $approval = @{ Kind = $Kind; LogPath = $LogPath; Work = $null; Process = $null; EndsAt = [DateTime]::MaxValue }
    try {
        # A tray with administrator rights gets the same answer without a question.
        $approval.Work = Start-StudioDisplayLaneWork -Name Start -Parameter @{ Path = $path; Arguments = $Arguments } -Script {
            param($Path, $Arguments)
            Start-StudioDisplayElevatedProcess -Path $Path -Arguments $Arguments
        }
        $automation.Approval = $approval
        Update-StudioDisplayApproval
    }
    catch { Complete-StudioDisplayRequest -Kind $Kind -State Failed -Reason $_.Exception.Message }
}

function Update-StudioDisplayApproval {
    $approval = $automation.Approval
    if (-not $approval) { return }
    $now = Get-Date
    $kind = $approval.Kind
    if (-not $approval.Process) {
        $answer = Receive-StudioDisplayLaneWork -Work $approval.Work
        if (-not $answer) { return }
        if (-not $answer.Value.Process) {
            $automation.Approval = $null
            if ($answer.Value.Refused) { Complete-StudioDisplayRequest -Kind $kind -State Refused }
            else { Complete-StudioDisplayRequest -Kind $kind -State Failed -Reason "$(if ($answer.Error) { $answer.Error.Message } else { $answer.Value.Error })" }
            return
        }
        $approval.Process = $answer.Value.Process
    }

    switch ($kind) {
        "Repair" {
            $automation.Approval = $null
            $display = $automation.Display
            $missing = if ($display -and -not ($display.Current5K -and $display.FiveK60Enumerated)) { "Video" } elseif ($display.HdrActive -or $automation.Settings.HdrOffByUser) { "Brightness" } else { "Hdr" }
            $automation.Launch = @{
                Problem = ""; At = $now; Deadline = $now.AddSeconds(60); Process = $approval.Process; LogPath = $approval.LogPath
                Missing = $missing; HadHdr = [bool]$display.HdrActive
            }
            $automation.View = $null
            $automation.Series = $false
            $automation.SoftFailedAt = [DateTime]::MinValue
            Set-StudioDisplayAccepted -Reason "" # Whoever repairs no longer puts up with it.
            Complete-StudioDisplayRequest -Kind Repair
            Write-AppLog "Started for the user: the complete repair, log $($approval.LogPath)"
        }
        "Scan" {
            $automation.Approval = $null
            $automation.Scan = @{ Process = $approval.Process; Seen = $false; EndsAt = $now.AddSeconds(90) }
            Write-AppLog "Windows looks for the display again."
        }
        "Permission" {
            if ($approval.EndsAt -eq [DateTime]::MaxValue) { $approval.EndsAt = $now.AddSeconds(60) }
            if (-not (Test-StudioDisplayProcessEnded -Process $approval.Process) -and $now -lt $approval.EndsAt) { return }
            $automation.Approval = $null
            Update-StudioDisplayPermission
            Write-AppLog "The registration of the repair task has ended. The task can run: $($automation.Permission)."
            if ($automation.Permission) { $automation.TaskRetryAt = $automation.NextLookAt = [DateTime]::MinValue }
            Complete-StudioDisplayRequest -Kind Permission -State $(if ($automation.Permission) { "Done" } else { "Failed" })
        }
    }
}

function Test-StudioDisplayProcessEnded {
    param([object]$Process)
    try { return [bool]$Process.HasExited }
    catch { return $false } # Windows can refuse to tell this about a process with higher rights.
}

# Has everything repaired that is missing. The script switches the built-in panel off by itself.
function Request-StudioDisplayRepair {
    if ($automation.Requests.Repair.State -eq "Running") { return $automation.Requests.Repair } # Windows still asks for the permission.
    $request = New-StudioDisplayRequest -Kind Repair
    if ($automation.Launch -or $automation.Scan -or $automation.Approval -or (Test-StudioDisplayRepairRunning)) { Complete-StudioDisplayRequest -Kind Repair -State Foreign; return $request }

    $reports = Join-Path $automation.Root "reports"
    $log = Join-Path $reports "StudioDisplayIntegratedRepair-$((Get-Date).ToString('yyyyMMdd-HHmmss')).log"
    try { [void][IO.Directory]::CreateDirectory($reports) } # The script does not do that for a log that it is given.
    catch { Write-AppLog "The folder for the reports could not be made: $($_.Exception.Message)" }
    $arguments = @("-Apply", "-RestartAppleUsb4Router", "-LogPath", "`"$log`"")
    if ($automation.Settings.HdrOffByUser) { $arguments += "-SkipHdr" } elseif (-not $automation.Display.HdrActive) { $arguments += "-RecoverXdrNativeHdr" }
    Start-StudioDisplayApproval -Kind Repair -Script "Repair-StudioDisplayIntegrated.ps1" -Arguments $arguments -LogPath $log
    $request
}

# Ends the repair. It writes back what it has changed first. -Then Fallback shows the simple display mode afterwards.
function Request-StudioDisplayRepairStop {
    param([ValidateSet("", "Fallback")][string]$Then = "")

    $request = New-StudioDisplayRequest -Kind Stop -Goal $Then
    if ($automation.Launch -or $automation.RepairSeen) {
        $automation.Ending = @{ Then = $Then; LogPath = ""; At = Get-Date }
        Update-StudioDisplayRepairView
    }
    elseif ($automation.Series) {
        # Between two automatic repairs there is nothing to end but the plan for the next one.
        Complete-StudioDisplayEndedRepair -Then $Then -Run (Get-StudioDisplayLastRun)
    }
    Complete-StudioDisplayRequest -Kind Stop
    $request
}

function Request-StudioDisplayPermission {
    if ($automation.Requests.Permission.State -eq "Running") { return $automation.Requests.Permission }
    $request = New-StudioDisplayRequest -Kind Permission
    if ($automation.Approval) { Complete-StudioDisplayRequest -Kind Permission -State Foreign; return $request }
    Start-StudioDisplayApproval -Kind Permission -Script "Register-StudioDisplayAutoRepairTask.ps1" `
        -Arguments "-TaskName", "`"$($automation.TaskName)`"", "-InstallRoot", "`"$($automation.Root)`"", "-UserSid", ([Security.Principal.WindowsIdentity]::GetCurrent().User.Value), "-Quiet"
    $request
}

# Has Windows look for the display again. That changes neither the layout nor the display.
function Request-StudioDisplayScan {
    if ($automation.Requests.Scan.State -eq "Running") { return $automation.Requests.Scan }
    $request = New-StudioDisplayRequest -Kind Scan
    if ($automation.Launch -or $automation.Scan -or $automation.Approval -or (Test-StudioDisplayRepairRunning)) { Complete-StudioDisplayRequest -Kind Scan -State Foreign; return $request }
    Start-StudioDisplayApproval -Kind Scan -Script "Find-StudioDisplayXdr.ps1"
    $request
}

function Update-StudioDisplayScan {
    $scan = $automation.Scan
    if (-not $scan) { return }
    # It takes 45 seconds at most, and PowerShell some more to begin. If Windows does not tell about its process, the lock that
    # it holds does.
    $ended = Test-StudioDisplayProcessEnded -Process $scan.Process
    if (Test-StudioDisplayMutexHeld -Name "StudioDisplayXdrTargetRefresh") { $scan.Seen = $true } elseif ($scan.Seen) { $ended = $true }
    if (-not $ended -and (Get-Date) -lt $scan.EndsAt) { return }
    $automation.Scan = $null
    $automation.NextLookAt = [DateTime]::MinValue
    $there = if ((Get-StudioDisplayConnectionSnapshot).StudioAvailable) { 0 } else { 2 }
    $code = try { if ($ended) { [int]$scan.Process.ExitCode } else { $there } } catch { $there }
    Write-AppLog "The search for the display has ended with code $code."
    Complete-StudioDisplayRequest -Kind Scan -State $(if ($code -eq 0) { "Done" } else { "Failed" })
}

# Looks again at once, as after a new connection.
function Request-StudioDisplayLook {
    $request = New-StudioDisplayRequest -Kind Look
    $automation.RoundStartedAt = Get-Date
    $automation.NextLookAt = $automation.UnreadSince = [DateTime]::MinValue
    Complete-StudioDisplayRequest -Kind Look
    $request
}

# One: only the XDR is lit, now and after every new connection. Both: neither is switched off by the tray.
function Request-StudioDisplayLayout {
    param([Parameter(Mandatory = $true)][ValidateSet("One", "Both")][string]$Lit)

    $request = New-StudioDisplayRequest -Kind Layout -Goal $Lit
    Set-StudioDisplayAutomationSetting -ByUser -Change @{ LitDisplays = $Lit }
    $connection = $automation.Connection
    $canSwitch = $connection.StudioAvailable -and -not ($automation.Launch -or $automation.RepairSeen)
    $automation.LapByUser = $false
    $automation.OnlyAsked = [DateTime]::MinValue
    if ($Lit -eq "One") {
        # The tray switches at its next step, tries again if that fails, and goes on with HDR and 5K60 afterwards.
        $automation.LayoutTries = 0
        $automation.NextLayoutTryAt = [DateTime]::MinValue
        Remove-StudioDisplayWish -Kind UserBoth
        # With a further external display the tray switches nothing, so there is nothing to wait for.
        if ($canSwitch -and $connection.CanSwitch -and ($connection.InternalActive -or -not $connection.StudioActive)) { $automation.OnlyAsked = Get-Date }
        if ($canSwitch -and -not $automation.Event) { $automation.Event = "Topology" }
        Complete-StudioDisplayRequest -Kind Layout
    }
    elseif ($canSwitch -and -not ($connection.InternalActive -and $connection.StudioActive)) {
        # Generic keeps the script from changing the mode of the main display as well.
        Add-StudioDisplayWish @{ Name = "light both displays"; Script = "Repair-StudioDisplayExternalMode.ps1"; Arguments = @("-Topology", "Extend", "-AppleDisplayProfile", "Generic"); Kind = "UserBoth" }
    }
    else { Complete-StudioDisplayRequest -Kind Layout }
    $request
}

function Request-StudioDisplayHdr {
    param([Parameter(Mandatory = $true)][bool]$On)

    $request = New-StudioDisplayRequest -Kind Hdr -Goal $(if ($On) { "On" } else { "Off" })
    if ($automation.Launch -or $automation.RepairSeen) { Complete-StudioDisplayRequest -Kind Hdr -State Foreign; return $request }
    Add-StudioDisplayWish @{
        Name = "switch HDR $(if ($On) { 'on' } else { 'off' }) for the user"; Script = "Set-StudioDisplayHdrState.ps1"; Kind = "UserHdr"; Goal = $request.Goal
        Arguments = @($(if ($On) { "-Enable" } else { "-Disable" }), "-StudioDisplayOnly", "-SkipDxDiagFallback")
    }
    $request
}

# The user puts up with what is missing: Hdr, Video or Lum. An empty reason ends that.
function Set-StudioDisplayAccepted {
    param([Parameter(Mandatory = $true)][AllowEmptyString()][ValidateSet("", "Hdr", "Video", "Lum", "Fallback")][string]$Reason)

    Set-StudioDisplayAutomationSetting -ByUser -Change @{ Accepted = $Reason; AcceptedAt = $(if ($Reason) { Get-Date } else { [DateTime]::MinValue }) }
    $automation.Accepted = $Reason
}

# Shows the simple display mode. The display can take a minute to come back after a repair was ended, so it is tried again.
function Start-StudioDisplaySimpleMode {
    # Naming the display keeps the switch away from the built-in panel while the XDR is not there.
    Start-StudioDisplayChild -Name "switch to the simple display mode" -Script "Repair-StudioDisplayExternalMode.ps1" -Kind Soft -Arguments @(
        "-Topology", "External", "-AppleDisplayProfile", "StudioDisplayXDR", "-Width", "2560", "-Height", "1440", "-RefreshRate", "60",
        "-ExpectedWidth", "1920", "-ExpectedHeight", "1080", "-ExpectedRefreshRate", "60",
        "-AllowLowResolutionFallback", "-AllowDisplaySwitchFallback", "-SkipSafetyMode"
    )
}

function Complete-StudioDisplaySimpleMode {
    param([int]$ExitCode)

    $notThere = 4
    if (-not $automation.Soft -or ($ExitCode -eq $notThere -and (Get-Date) -lt $automation.Soft.Until)) { return }
    $automation.Soft = $null
    if ($ExitCode -eq 0) {
        Set-StudioDisplayAccepted -Reason Fallback
        $automation.Notice = "Soft"
    }
    elseif ($ExitCode -eq $notThere) {
        $automation.SoftFailedAt = Get-Date
        $automation.Notice = "SoftBad"
    }
    # Any other code: the display is lit, only not in that mode. What is read next says the rest.
}

# --- the steps

# Looks at 5K60, HDR and the brightness and does the next thing that is needed, if any.
function Invoke-StudioDisplayLook {
    $display = Get-StudioDisplayLook
    if (-not $display) { return }
    $now = Get-Date
    $automation.NextLookAt = $now.AddSeconds(3)
    Save-StudioDisplayReading -Display $display
    $hdrOff = $automation.Settings.HdrOffByUser
    $readsItself = $automation.Settings.AutoRepair -and -not $automation.Settings.Unreadable

    $video = $display.Current5K -and $display.FiveK60Enumerated
    $problem = if (-not $display.ModeKnown) { "Unknown" }
    elseif (-not $video) { "Video" }
    elseif (-not $display.HdrKnown) { "Unknown" }
    elseif (-not $display.HdrActive -and -not $hdrOff) { if ($display.HdrSupported) { "HdrOff" } else { "HdrClosed" } }
    elseif ($display.BrightnessOk) { "" }
    elseif ($null -eq $display.BrightnessOk) { "Reading" }
    elseif ($display.HdrActive) { "Brightness" }
    else { "HdrOff" }
    # When Windows itself loses 5K60, it no longer offers it either. Any other change is somebody's choice.
    if ($video) { $automation.VideoWorked = $true }
    $chosen = $problem -eq "Video" -and ($automation.Accepted -eq "Fallback" -or ($display.FiveK60Enumerated -and ($automation.VideoWorked -or $automation.Accepted -eq "Mode")))
    if ($problem -ne $automation.Problem) {
        $automation.Problem = $problem
        $automation.ProblemSince = $now
    }

    if ($problem -in "", "Brightness") {
        # The picture is right, so nothing is left to be tried for it.
        Save-StudioDisplayRepairTries
        Remove-StudioDisplayNativeHdrRequest -Root $automation.Root
    }
    if (-not $problem) {
        Complete-StudioDisplayRestore -Stage $(if ($display.HdrActive) { "Healthy" } else { "HdrOff" })
        return
    }
    if ($problem -eq "Reading") {
        # Only the backlight is still to come. Without it, there is nothing to conclude.
        $automation.NextLookAt = $now.AddSeconds(1)
        return
    }
    if (-not $display.ExternalOnly -and -not $automation.Connection.CanSwitch) {
        # Another display is lit as well. Nothing is switched or repaired there, and what is missing is only read.
        Save-StudioDisplayDecision -Stage "SeveralDisplays" -Action "Wait" -Detail $display.Detail
        $automation.NextLookAt = $now.AddSeconds([Math]::Max(3.0, [Math]::Min(45.0, ($now - $automation.ProblemSince).TotalSeconds / 10)))
        return
    }
    if ($problem -eq "HdrOff" -and $hdrOff) { $automation.Pending = $false } # The user wants it off; only the backlight cannot be read.
    if (-not $automation.Pending -or $chosen) {
        # Nothing happened to the connection. So the user or a program wanted it this way, or a repair by the user failed.
        $automation.NextLookAt = $now.AddSeconds($(if ($problem -eq "Unknown") { 3 } else { 45 }))
        $stage = switch ($problem) {
            "Video" { if ($chosen -or $display.FiveK60Enumerated) { "ModeChanged" } else { "VideoFailed" } }
            "HdrOff" { "HdrOff" }
            "HdrClosed" { if ($automation.Connection.CanSwitch) { "HdrClosed" } else { "SeveralDisplays" } }
            "Brightness" { "BrightnessUnreadable" }
        }
        if ($stage) {
            Save-StudioDisplayDecision -Stage $stage -Action "None" -Detail $display.Detail
            Send-StudioDisplayResult -Stage $stage
        }
        return
    }
    if ($problem -eq "Unknown") {
        Save-StudioDisplayDecision -Stage "StateUnknown" -Action "Wait" -Detail $display.Detail
        return
    }
    if ($problem -eq "HdrOff") {
        if ($readsItself) { Start-StudioDisplayHdrSwitch } else { Close-StudioDisplayRound -Detail $display.Detail }
        return
    }

    # After a change, Windows takes its time to list the modes and HDR. A repair would also take away an HDR that works.
    $settleSeconds = if ($problem -eq "Video" -and $display.HdrSupported) { 30 } else { 15 }
    if (($now - $automation.ProblemSince).TotalSeconds -lt $settleSeconds) {
        # What stopped the automatic repair before stays on show until something new is known.
        if ($automation.Action -ne "Stop") { Save-StudioDisplayDecision -Stage "Settling" -Action "Wait" -Detail $display.Detail }
        return
    }
    # A repair switches the built-in panel off. While both are lit, only the user may want that.
    if (-not $display.ExternalOnly -or -not (Test-StudioDisplayRepairsItself)) {
        Close-StudioDisplayRound -Detail $display.Detail
        return
    }

    switch ($problem) {
        "Video" {
            # Where Windows shows 5K at least in part, or the monitor driver is missing, another try has helped before.
            $partly = $display.Current5K -or $display.FiveK60Enumerated -or (Get-StudioDisplayMonitorIdentity -Connection $display.Connection).NeedsDriver
            $limit = if ($partly) { 3 } else { 1 }
            if ($automation.VideoTries -lt $limit) { Start-StudioDisplayAutomaticRepair -Problem Video }
            else { Stop-StudioDisplayRestore -Stage "VideoFailed" -Detail "5K60 is still missing after $($automation.VideoTries) repair(s). $($display.Detail)" }
        }
        "HdrClosed" {
            if (-not $automation.Connection.CanSwitch) {
                Stop-StudioDisplayRestore -Stage "SeveralDisplays" -Detail "The rebuild for HDR needs the XDR as the only external display. $($display.Detail)"
                return
            }
            if (Get-StudioDisplayRestartHold -Root $automation.Root) {
                Stop-StudioDisplayRestore -Stage "RestartRequired" -Detail "Windows has to restart to finish configuring the Apple USB devices (code 3010). $($display.Detail)"
                return
            }
            if ($automation.HdrTriedWithoutPanel -and $automation.Connection.AvailableInternalTargetCount) {
                # The second round of the rebuild needs the built-in panel, which was not there the last time.
                Save-StudioDisplayRepairTries -Video $automation.VideoTries -Hdr $automation.HdrTries
                Save-StudioDisplayNativeHdrRequest -Root $automation.Root -Reason "the built-in panel became available"
            }
            # The rebuild of the link turns the screen black for a while, so it runs only where an event allows it.
            if (Get-StudioDisplayNativeHdrRequest -Root $automation.Root) { Start-StudioDisplayAutomaticRepair -Problem Hdr }
            else { Stop-StudioDisplayRestore -Stage "HdrClosed" -Detail "Windows reports no HDR support. $($display.Detail)" }
        }
        "Brightness" {
            # Only the complete repair can do something about it, and it is not worth a black screen by itself.
            Stop-StudioDisplayRestore -Stage "BrightnessUnreadable" -Detail $display.Detail
            $automation.Pending = $false
        }
    }
}

# Everything works: closes the round and removes what an earlier failure left behind.
function Complete-StudioDisplayRestore {
    param([string]$Stage = "Healthy")

    $automation.Pending = $false
    $automation.NextLookAt = (Get-Date).AddSeconds(45)
    try { [IO.File]::Delete((Join-Path $automation.Root "StudioDisplayLastFailureState.json")) }
    catch { Write-AppLog "An old state file could not be removed: $($_.Exception.Message)" }
    Save-StudioDisplayDecision -Stage $Stage -Action "Complete" -Detail $automation.Display.Detail
    Send-StudioDisplayResult -Stage $Stage
}

# Lights the built-in panel again after a repair, which has switched it off, and returns whether that is under way.
function Restore-StudioDisplayPair {
    $connection = $automation.Connection
    $automation.RestorePair = $false
    if ($automation.Settings.LitDisplays -eq "One" -or $connection.InternalActive -or -not $connection.StudioActive -or -not $connection.CanSwitch -or -not $connection.AvailableInternalTargetCount) { return $false }
    Start-StudioDisplayChild -Name "light the built-in panel again" -Script "Repair-StudioDisplayExternalMode.ps1" -Kind Pair -Arguments "-Topology", "Extend", "-AppleDisplayProfile", "Generic"
    return [bool]$automation.Child
}

# Notes at the end of every step what the panel needs to know: since when Windows does not answer, whether the automatic
# repair goes on, whether the switch that the user asked for is done, and whether the last repair has failed.
function Update-StudioDisplayTimes {
    $now = Get-Date
    $never = [DateTime]::MinValue
    $connection = $automation.Connection
    $display = $automation.Display
    if (-not $connection) { return }

    $silent = -not $connection.Known -or
        ($connection.StudioActive -and $display -and $automation.DisplayAt -gt $automation.RoundStartedAt -and -not ($display.ModeKnown -and $display.HdrKnown)) -or
        (-not $connection.StudioActive -and -not $connection.StudioAvailable -and $null -eq $connection.UsbPresent)
    if (-not $silent -or $automation.Launch -or $automation.RepairSeen -or $automation.Child) { $automation.UnreadSince = $never }
    elseif ($automation.UnreadSince -eq $never) { $automation.UnreadSince = $now }

    if (-not $automation.Launch -and ($automation.Action -in "Stop", "Complete", "None" -or $automation.Stage -eq "SeveralDisplays")) { $automation.Series = $false }

    if ($automation.OnlyAsked -ne $never -and $connection.Known -and (
        ($connection.ExternalOnly -and $automation.DisplayAt -gt $automation.OnlyAsked) -or
        ($automation.Stage -eq "LayoutSwitchFailed" -and $automation.LayoutTries -ge 4) -or
        (-not ($connection.StudioAvailable -and $connection.CanSwitch) -and $automation.Samples -ge 2))) { $automation.OnlyAsked = $never }

    if ($automation.SoftFailedAt -ne $never -and $connection.StudioActive) { $automation.SoftFailedAt = $never }

    # Of a series of automatic repairs only the last one counts.
    if ($automation.Launch -or $automation.RepairSeen -or $automation.Series) { return }
    $run = Get-StudioDisplayLastRun
    $id = "$($run.LogPath)$($run.StartedAt)"
    if ($run.State -ne "Finished" -or $id -eq $automation.CountedRun) { return }
    $automation.CountedRun = $id
    if ($run.ExitCode -ne 0 -and $run.Reason -notin "Brightness", "ProbeUnreadable", "Unplugged", "Cancelled", "Busy" -and $run.LogPath -ne $automation.EndedLog) {
        Set-StudioDisplayAutomationSetting -Change @{ FailedRepairs = $automation.Settings.FailedRepairs + 1 }
    }
}

# One step of the automatic repair. The tray calls it every second.
function Invoke-StudioDisplayAutomation {
    $now = Get-Date
    # Windows stops the tray while the PC sleeps, so a gap between two steps shows that it slept. A clock that was
    # set back would leave everything waiting, so it counts as well.
    $gap = $now - $automation.LastStepAt
    if ([Math]::Abs($gap.TotalSeconds) -gt 30) {
        $automation.Slept = $true
        # The time that the PC slept is none in which a repair was stuck or the display did not come.
        if ($automation.View) { $automation.View.SignAt = $now }
        if ($automation.Soft) { $automation.Soft.Until = $now.AddSeconds(60) }
    }
    if ($gap.TotalSeconds -lt -30) {
        foreach ($underWay in $automation.Launch, $automation.Child, $automation.Approval, $automation.Scan) {
            foreach ($name in "At", "Deadline", "EndsAt") { if ($underWay.$name -and $underWay.$name -ne [DateTime]::MaxValue) { $underWay.$name += $gap } }
        }
    }
    try {
        Update-StudioDisplayAutomationSettings
        Update-StudioDisplayAccepted
        if ($now -ge $automation.NextPermissionAt) { Update-StudioDisplayPermission }
        Update-StudioDisplayApproval
        Update-StudioDisplayScan
        if (Test-StudioDisplayRepairUnderWay) {
            Update-StudioDisplayRepairView
            return
        }
        if (Test-StudioDisplayChildRunning) { return }
        if ($automation.Soft) {
            Start-StudioDisplaySimpleMode
            return
        }

        $screenLit = Test-StudioDisplayScreenLit
        if ($automation.Slept -or -not $screenLit) {
            $automation.AbsenceCountsFrom = $now.AddSeconds(60)
            $automation.AfterWake = $true
            $automation.AfterRepair = $false
            $automation.RepairEndedAt = [DateTime]::MinValue
            $automation.Problem = "" # Windows gets its time to settle again when the screen is lit.
        }
        if ($automation.Slept -and $screenLit) {
            $automation.Slept = $false
            $automation.Samples = 0
            if ($automation.Event -ne "Reconnect") { $automation.Event = "Resume" }
            Write-AppLog "The PC woke up. The display is checked as soon as Windows offers its picture path."
        }
        # Windows refuses to change the layout, the mode or HDR while the PIN page or a UAC prompt is open.
        $covered = Test-StudioDisplayDesktopCovered
        if ($automation.Covered -and -not $covered -and $automation.Pending) {
            # Only now the tray can go on, so the check begins now.
            $automation.RoundStartedAt = $now
            $automation.UnreadSince = [DateTime]::MinValue
        }
        $automation.Covered = $covered

        Update-StudioDisplayConnection
        if ($automation.RestorePair -and $automation.Ready -and $screenLit -and -not $covered -and (Restore-StudioDisplayPair)) { return }
        if ($automation.Event -and $automation.Ready) {
            Start-StudioDisplayRestore
            Update-StudioDisplayAccepted # The simple display mode ends with a new connection.
        }

        $connection = $automation.Connection
        $detail = "ccdStatus=$($connection.CcdStatus) usbStatus=$($connection.UsbStatus) topology=$($connection.Signature)"
        if ($automation.UnknownSamples -ge 5) { Save-StudioDisplayDecision -Stage "LayoutUnknown" -Action "Wait" -Detail $detail }
        if ($automation.Samples -lt 2) { return }
        if (-not $automation.Ready) {
            $automation.Display = $null
            if ($automation.UsbSamples -eq 2) {
                Save-StudioDisplayDecision -Stage "WaitingForPicture" -Action "Wait" -Detail $detail
                # A repair that has just ended may have left it like this. Where it has not waited for the picture itself, that
                # gets some seconds to come.
                if ($automation.ResultOwed -and (($now - $automation.RepairEndedAt).TotalSeconds -ge 10 -or (Get-StudioDisplayLastRun).Reason -eq "LayoutChanged")) { Send-StudioDisplayResult -Stage "WaitingForPicture" }
            }
            elseif ($connection.UsbPresent -eq $false) {
                $automation.Pending = $false
                Save-StudioDisplayDecision -Stage "NotConnected" -Action "None" -Detail $detail
            }
            return
        }

        if (-not $screenLit -or $now -lt $automation.NextLookAt -or $covered) { return }
        if ($connection.ExternalOnly) { Invoke-StudioDisplayLook }
        elseif (-not $connection.CanSwitch) {
            if ($connection.StudioActive) { Invoke-StudioDisplayLook }
            else { Save-StudioDisplayDecision -Stage "SeveralDisplays" -Action "Wait" -Detail $detail }
        }
        elseif ($automation.Pending -and -not (Test-StudioDisplayMayStayLit)) { Start-StudioDisplayExternalOnlySwitch }
        else {
            # Both displays may stay lit, or nothing is switched any more, for example because the user has ended a repair. The
            # panel still has to know how things are.
            if ($connection.StudioActive) { Invoke-StudioDisplayLook }
            elseif ($automation.Pending) { Close-StudioDisplayRound -Detail $detail }
        }
    }
    finally {
        $automation.LastStepAt = Get-Date
        Update-StudioDisplayTimes
        Save-StudioDisplayMemory
    }
}

# --- what the panel is told

# Returns what is known about the repair that is under way, or about the pause between two of them, or nothing.
function Get-StudioDisplayRepairFact {
    $now = Get-Date
    $never = [DateTime]::MinValue
    $launch = $automation.Launch
    $view = $automation.View
    $running = $automation.RepairSeen
    $run = Get-StudioDisplayLastRun
    # What is shown until the display was read again. A repair that the user has ended is over at once.
    $settling = -not $running -and -not $launch -and -not $automation.Display -and $automation.RepairEndedAt -ne $never -and
        ($now - $automation.RepairEndedAt).TotalSeconds -lt 10 -and $run.LogPath -ne $automation.EndedLog
    if (-not ($running -or $launch -or $automation.Soft -or $automation.Series -or $settling)) { return }

    $progress = $view.Progress
    $ending = if ($automation.Soft) { "Fallback" } elseif ($automation.Ending) { if ($automation.Ending.Then) { "Fallback" } else { "Stop" } } else { "" }
    $known = $launch
    if (-not $running -and -not $launch) {
        $progress = Get-StudioDisplayLastProgress
        if ($automation.LastLaunch.LogPath -eq $run.LogPath) { $known = $automation.LastLaunch }
        # Between two automatic repairs the next one is what counts: it begins with the first step, since the last one has ended.
        # While the screen is off, that time is not kept.
        if ($automation.Series -and -not $settling -and -not $ending) {
            $since = if ($automation.RepairEndedAt -ne $never) { $automation.RepairEndedAt } else { $now }
            $progress = [pscustomobject]@{ Mode = $progress.Mode; StartedAt = $since.ToString("o"); History = @() }
        }
    }
    @{
        Running = [bool]$running
        Starting = [bool]($launch -and -not $running)
        Launched = [bool]$launch # by this tray
        Foreign = [bool]($running -and -not $launch -and -not $progress)
        ByUser = if ($launch) { -not $launch.Problem } else { $progress.Mode -eq "Manual" }
        Progress = $progress
        Run = $run
        LogPath = if ($view.LogPath) { $view.LogPath } else { [string]$run.LogPath }
        StartedAt = if ($launch) { $launch.At } else { $never }
        Missing = [string]$known.Missing # empty: the course of the repair tells it
        HadHdr = [bool]$known.HadHdr
        Series = $automation.Series
        Ending = $ending
        Stuck = [bool]($running -and $view -and -not $ending -and ($now - $view.SignAt).TotalSeconds -ge 240)
        SettlingSince = if ($settling) { $automation.RepairEndedAt } else { $never }
    }
}

# Returns the progress file of the last repair. It is read again when the record has changed.
function Get-StudioDisplayLastProgress {
    $run = Get-StudioDisplayLastRun
    if (-not $run.LogPath) { return }
    if ($automation.LastProgress.For -ne "$($run.LogPath)$($run.UpdatedAt)") {
        $automation.LastProgress = @{
            For = "$($run.LogPath)$($run.UpdatedAt)"
            Progress = Read-StudioDisplayStateFile -Path ([IO.Path]::ChangeExtension([string]$run.LogPath, ".progress.json"))
        }
    }
    $automation.LastProgress.Progress
}

# Returns how the last repair has ended, or nothing.
function Get-StudioDisplayResultFact {
    $run = Get-StudioDisplayLastRun
    if ($run.State -ne "Finished") { return }
    $log = [string]$run.LogPath
    $progress = Get-StudioDisplayLastProgress
    $launch = if ($log -and $automation.LastLaunch.LogPath -eq $log) { $automation.LastLaunch } # Nobody knows it after another start of the tray.
    @{
        Reason = [string]$run.Reason; ExitCode = [int]$run.ExitCode
        ByUser = if ($launch) { $launch.ByUser } else { $progress.Mode -eq "Manual" }
        Missing = [string]$launch.Missing; HadHdr = [bool]$launch.HadHdr
        EndedByUser = $log -and $log -eq $automation.EndedLog
        Rounds = [int]$run.Rounds; NoPanel = [bool]$run.NoPanel
        LogPath = $log
        StartedAt = Get-StudioDisplayStateTime -State $run -Name StartedAt
        UpdatedAt = Get-StudioDisplayStateTime -State $run
        Progress = $progress
        Run = $run
    }
}

# Returns everything that the panel is drawn from, except what the tray knows by itself.
function Get-StudioDisplayAutomationFacts {
    $display = $automation.Display
    $run = Get-StudioDisplayLastRun
    $rate = [int]$display.RefreshRate
    @{
        Now = Get-Date
        Connection = $automation.Connection
        Samples = $automation.Samples
        Display = $display
        DisplayAt = $automation.DisplayAt
        # 59.94 Hz is reported as 59.
        Mode = @{ Width = [int]$display.Width; Height = [int]$display.Height; RefreshRate = if ($rate % 10 -eq 9) { $rate + 1 } else { $rate } }
        RoundStartedAt = $automation.RoundStartedAt
        RepairEndedAt = $automation.RepairEndedAt
        UnreadSince = $automation.UnreadSince
        OutSince = $automation.OutSince
        OnlyAsked = $automation.OnlyAsked
        SoftFailedAt = $automation.SoftFailedAt
        Stage = $automation.Stage
        Action = $automation.Action
        Pending = $automation.Pending
        VideoWorked = $automation.VideoWorked
        LayoutTries = $automation.LayoutTries
        LapByUser = $automation.LapByUser
        PairBefore = $automation.PairBefore
        # The cable is loose, and the repairs that a new connection would allow again are used up.
        TriesSpent = $automation.LateReturns -ge 1 -and ($automation.VideoTries -ge 1 -or $automation.HdrTries -ge 2)
        Covered = $automation.Covered
        Scanning = [bool]$automation.Scan
        Repair = Get-StudioDisplayRepairFact
        Result = Get-StudioDisplayResultFact
        Interrupted = $(if ($run.State -eq "Running" -and -not $automation.RepairSeen -and -not $automation.Launch) { Get-StudioDisplayInterruptedRepair -Root $automation.Root })
        Settings = $automation.Settings
        Accepted = $automation.Accepted
        Permission = $automation.Permission
        Requests = $automation.Requests
        Restarting = $automation.Restarting
    }
}
