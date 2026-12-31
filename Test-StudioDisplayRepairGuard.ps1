[CmdletBinding()]
param([string]$SourceRoot, [ValidateSet("", "Rules", "MomentsHdr", "MomentsOther", "Processes", "Search")][string]$Part)

# Checks the guard of a repair and the search for the display: when the guard ends a repair, in which order it goes on, and
# that it is gone as soon as a repair has ended by itself. The display and Windows are simulated. The processes are real,
# but the repairs among them are made up, and their mutexes have names of their own. Its parts run at the same time.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }
if (-not $Part) {
    $jobs = foreach ($name in "Rules", "MomentsHdr", "MomentsOther", "Processes", "Search") {
        Start-Job -Name $name -ArgumentList $PSCommandPath, $SourceRoot, $name -ScriptBlock { & $args[0] -SourceRoot $args[1] -Part $args[2] }
    }
    $results = @($jobs | Wait-Job | Receive-Job)
    $results | Format-Table -Property Name, Ok, Detail -AutoSize -Wrap | Out-String -Width 220 | Write-Output
    "Seconds: $(($jobs | ForEach-Object { "$($_.Name) $([int]($_.PSEndTime - $_.PSBeginTime).TotalSeconds)" }) -join ', ')"
    $jobs | Remove-Job
    $failed = @($results | Where-Object { -not $_.Ok }).Count
    "$($results.Count - $failed) of $($results.Count) checks passed."
    if ($failed) { exit 1 }
    return
}
$guardPath = Join-Path $SourceRoot "Watch-StudioDisplayRepair.ps1"
. (Join-Path $PSScriptRoot "StudioDisplayTestRepair.ps1") -SourceRoot $SourceRoot

# --- when the guard ends a repair, on a simulated clock
function Test-Rules {
    . ([scriptblock]::Create((Get-FunctionSource -Path $guardPath -Name "ConvertTo-GuardTime", "New-GuardWatch", "Get-GuardVerdict") -join "`n"))
    $limits = [System.Management.Automation.Language.Parser]::ParseFile($guardPath, [ref]$null, [ref]$null).Find({
        param($node) $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -eq '$patience' }, $true)
    . ([scriptblock]::Create($limits.Extent.Text))
    Assert-Value "The guard has the patience of the design" @{ Asked = 90; Writing = 180; Silent = 840; Task = 660 } $patience
    $noon = [DateTime]::new(2026, 12, 30, 12, 0, 0, [DateTimeKind]::Utc)
    Assert-Value "It reads the time of the repair in every form" @{ Local = $true; Universal = $true } @{
        Local = (ConvertTo-GuardTime $noon.ToLocalTime().ToString("o")) -eq $noon.ToLocalTime(); Universal = (ConvertTo-GuardTime $noon.ToString("o")) -eq $noon.ToLocalTime()
    }

    # Lets the seconds pass and returns when the guard ends the repair, or "never". Each second, the script block says what the
    # guard sees: the request to end, the stage, whether settings wait to be written back, and whether the log has grown.
    function Measure-Patience {
        param([scriptblock]$Seen, [string]$TaskStartedAt = "", [int]$Until = 2000)

        New-TestPc
        $startedAt = $pc.Now
        $watch = New-GuardWatch
        for ($second = 0; $second -le $Until; $second++) {
            $now = @{ Request = $false; Stage = "link"; Pending = $false; Log = $second; Sleep = 0 }
            $change = & $Seen $second
            if ($change) { foreach ($name in @($change.Keys)) { $now[$name] = $change[$name] } }
            if ($now.Sleep) { $pc.Now = $pc.Now.AddSeconds($now.Sleep); $startedAt = $startedAt.AddSeconds($now.Sleep) }
            $verdict = Get-GuardVerdict -Watch $watch -Request $(if ($now.Request) { @{} }) -Progress ([pscustomobject]@{ StageId = $now.Stage; UpdatedAt = "" }) `
                -Run ([pscustomobject]@{ RestorePending = $now.Pending }) -LogLength $now.Log
            if ($verdict) { return [int]($pc.Now - $startedAt).TotalSeconds }
            Step-TestPc -Seconds 1
        }
        "never"
    }
    $task = "2026-12-30T08:59:30.0000000" # half a minute before the guard
    $took = [ordered]@{
        "works" = Measure-Patience { }
        "asked at 100 s, does not react" = Measure-Patience { param($s) @{ Request = $s -ge 100 } }
        "asked at 100 s, writes back from 150 s and ends" = Measure-Patience -Until 320 { param($s) @{ Request = $s -ge 100; Stage = if ($s -ge 150) { "undo" } else { "link" } } }
        "asked at 100 s, writes back from 150 s without end" = Measure-Patience { param($s) @{ Request = $s -ge 100; Stage = if ($s -ge 150) { "undo" } else { "link" } } }
        "failed, writes back from 200 s without end" = Measure-Patience { param($s) @{ Stage = if ($s -ge 200) { "undo" } else { "link" }; Pending = $s -ge 50 } }
        "failed, has written back at 210 s and looks at the display for long" = Measure-Patience { param($s) @{ Stage = if ($s -ge 200) { "undo" } else { "link" }; Pending = $s -ge 50 -and $s -lt 210 } }
        "silent from 60 s" = Measure-Patience { param($s) @{ Log = [Math]::Min(60, $s) } }
        "silent for 13 minutes, then a line" = Measure-Patience { param($s) @{ Log = if ($s -lt 780) { 1 } else { $s } } }
        "of the scheduled task" = Measure-Patience -TaskStartedAt $task { }
        "of the scheduled task, writes back at that time" = Measure-Patience -TaskStartedAt $task -Until 700 { param($s) @{ Stage = if ($s -ge 600) { "undo" } else { "link" }; Pending = $true } }
        "asked, but the PC sleeps for an hour after 80 s" = Measure-Patience { param($s) @{ Request = $true; Sleep = if ($s -eq 80) { 3600 } else { 0 } } }
        "silent, but the PC sleeps for an hour after 800 s" = Measure-Patience { param($s) @{ Log = 1; Sleep = if ($s -eq 800) { 3600 } else { 0 } } }
        "of the scheduled task, but the PC sleeps after 600 s" = Measure-Patience -TaskStartedAt $task { param($s) @{ Sleep = if ($s -eq 600) { 3600 } else { 0 } } }
    }
    $expected = [ordered]@{
        "works" = "never"
        "asked at 100 s, does not react" = 190
        "asked at 100 s, writes back from 150 s and ends" = "never"
        "asked at 100 s, writes back from 150 s without end" = 330
        "failed, writes back from 200 s without end" = 380
        "failed, has written back at 210 s and looks at the display for long" = "never"
        "silent from 60 s" = 900
        "silent for 13 minutes, then a line" = "never"
        "of the scheduled task" = 630
        "of the scheduled task, writes back at that time" = "never"
        "asked, but the PC sleeps for an hour after 80 s" = 170
        "silent, but the PC sleeps for an hour after 800 s" = 1640
        "of the scheduled task, but the PC sleeps after 600 s" = 1260
    }
    foreach ($name in $expected.Keys) { Assert-Value "The guard's patience with a repair: $name" @{ Seconds = $expected[$name] } @{ Seconds = $took[$name] } }
}

# --- what the guard puts back, wherever the repair was ended
function Test-MomentsHdr { Test-Moments -Hdr }
function Test-MomentsOther { Test-Moments }
function Test-Moments {
    param([switch]$Hdr)

    . ([scriptblock]::Create((Get-FunctionSource -Path $guardPath -Name "ConvertTo-GuardTime", "Get-GuardedBackup", "Restore-GuardedDisplay", "Complete-GuardedRepair") -join "`n"))
    $backupDirectory = "$fixture\backups\XdrFallbackMonitor"
    $LogPath = "$reportsRoot\manual.log"
    function Write-GuardLog { param([string]$Message) $guardLog.Add("$($pc.Now.ToString('HH:mm:ss')) $Message") }
    function Invoke-GuardWriteBack { Restore-GuardedDisplay } # the other process
    function Write-Host {}

    # A process that is ended does nothing any more, not even its finally blocks. So the state of everything is kept as it is
    # at that moment, the simulated repair runs to its end, and then everything is put back to that moment.
    function Save-Moment {
        $key = $testHive.OpenSubKey($monitorKeyPath)
        $override = $key.OpenSubKey("EDID_OVERRIDE")
        $script:moment = @{
            Pc = $pc.Clone(); Events = $pc.Events.ToArray(); Actions = $pc.Actions.ToArray(); Workers = $pc.Workers.Clone()
            Values = @{}; Blocks = if ($override) { @{} }
        }
        foreach ($name in $key.GetValueNames()) { $moment.Values[$name] = $key.GetValue($name) }
        if ($override) {
            foreach ($name in $override.GetValueNames()) { $moment.Blocks[$name] = $override.GetValue($name) }
            $override.Dispose()
        }
        $key.Dispose()
        if ([IO.Directory]::Exists("$fixture\moment")) { [IO.Directory]::Delete("$fixture\moment", $true) }
        [void][IO.Directory]::CreateDirectory("$fixture\moment\backups")
        Copy-Item -Path "$fixture\*.json", "$reportsRoot\manual.*" -Destination "$fixture\moment"
        if ([IO.Directory]::Exists($backupDirectory)) { Copy-Item -Path "$backupDirectory\*" -Destination "$fixture\moment\backups" }
    }
    function Restore-Moment {
        $script:pc = $moment.Pc
        $pc.Events = New-Object System.Collections.Generic.List[object]
        $pc.Events.AddRange([object[]]$moment.Events)
        $pc.Actions = New-Object System.Collections.Generic.List[string]
        $pc.Actions.AddRange([string[]]$moment.Actions)
        $pc.Workers = $moment.Workers
        $pc.DuringTool = $null
        $pc.PnpBusy = $false
        $testHive.DeleteSubKeyTree("Enum", $false)
        $key = $testHive.CreateSubKey($monitorKeyPath)
        foreach ($name in $moment.Values.Keys) { $key.SetValue($name, $moment.Values[$name]) }
        if ($moment.Blocks) {
            $override = $key.CreateSubKey("EDID_OVERRIDE")
            foreach ($name in $moment.Blocks.Keys) { $override.SetValue($name, $moment.Blocks[$name], "Binary") }
            $override.Dispose()
        }
        $key.Dispose()
        Get-ChildItem -LiteralPath $fixture -Filter "*.json" -File | Remove-Item -Force
        if ([IO.Directory]::Exists($backupDirectory)) { [IO.Directory]::Delete($backupDirectory, $true) }
        [void][IO.Directory]::CreateDirectory($backupDirectory)
        Copy-Item -Path "$fixture\moment\StudioDisplay*.json" -Destination $fixture
        Copy-Item -Path "$fixture\moment\manual.*" -Destination $reportsRoot
        Copy-Item -Path "$fixture\moment\backups\*" -Destination $backupDirectory
    }

    foreach ($case in @(
            @{ Name = "HDR, lid open"; With = $hdrClosed + @{ LidOpen = $true }; Manual = "-RestartAppleUsb4Router", "-RecoverXdrNativeHdr"; Step = 5.3 }
            @{ Name = "5K60"; With = $noFiveK; Manual = "-RestartAppleUsb4Router"; Step = 11.3 }
        )) {
        if ($Hdr -ne ($case.Name -like "HDR*")) { continue }
        $wrong = New-Object System.Collections.Generic.List[string]
        $ended = $longest = $written = 0
        for ($second = 0.0; $second -lt 900; $second += $case.Step) {
            Start-Case -With $case.With
            $script:moment = $null
            $guardLog = New-Object System.Collections.Generic.List[string]
            $null = Add-TestEvent -InSeconds 1 -Action { $pc.PanelLevel = 30 }
            $null = Add-TestEvent -InSeconds $second -Action { Save-Moment }
            $script:recordProgress = $true
            $script:studioRepairStatus = $null
            $ErrorActionPreference = "Continue" # as in the scripts
            $null = Invoke-TestWorker -Arguments (@("-Apply") + $case.Manual)
            if (-not $moment) { break }
            Restore-Moment
            if ((Get-StudioDisplayRepairRun -Root $fixture).State -ne "Running") { break }

            $ended++
            if ((Get-BackupState) -like "*Pending*") { $written++ }
            $startedAt = $pc.Now
            Complete-GuardedRepair -Why "test"
            $ErrorActionPreference = "Stop"
            $took = ($pc.Now - $startedAt).TotalSeconds
            $longest = [Math]::Max($longest, $took)
            $run = Get-StudioDisplayRepairRun -Root $fixture
            $progress = Read-StudioDisplayStateFile -Path "$reportsRoot\manual.progress.json"
            $problems = @(
                if ("$($run.State) $($run.ExitCode) $($run.Reason)" -ne "Finished 1 Stopped") { "record: $($run.State) $($run.ExitCode) $($run.Reason)" }
                if ((Get-BackupState) -like "*Pending*" -or (Get-MonitorOverride) -ne "4 blocks" -or $run.RestorePending) { "settings: $(Get-BackupState), $(Get-MonitorOverride), pending $($run.RestorePending)" }
                if ($pc.Desktop -ne "External" -or -not $pc.MonitorPresent) { "display: $($pc.Desktop), present $($pc.MonitorPresent)" }
                if ($run.PanelBefore -and $pc.PanelLevel -ne 60) { "panel: $($pc.PanelLevel)" }
                if ($progress.Status -ne "Failed" -or $progress.StageId -ne "undo") { "progress: $($progress.Status) $($progress.StageId)" }
            )
            if ($problems) { $wrong.Add("$second s: $($problems -join ' / ') <- $($guardLog | Select-Object -Last 3)") }
        }
        Assert-Value "The guard puts everything back wherever a repair was ended: $($case.Name)" @{ Wrong = ""; Enough = $true; Backups = $case.Name -like "HDR*"; InTime = $true } @{
            Wrong = @($wrong | Select-Object -First 5) -join "; "; Enough = $ended -ge 8; Backups = $written -ge 8; InTime = $longest -le 180
        }
    }

    if ($Hdr) { return }

    # --- the display is not there, or the repair had changed nothing
    foreach ($case in @(
            @{ Name = "the display was unplugged"; Then = { $pc.Plugged = $false }; Second = 20; Run = "Finished 1 RestoreIncomplete"; Pending = $true; Actions = $true }
            @{ Name = "the user had asked for the end"; Then = { Save-StudioDisplayRepairStop -Root $fixture -LogPath $LogPath }; Second = 20; Run = "Finished 8 Cancelled"; Pending = $false; Actions = $true }
            @{ Name = "that, and the display was unplugged"; Then = { $pc.Plugged = $false; Save-StudioDisplayRepairStop -Root $fixture -LogPath $LogPath }; Second = 20; Run = "Finished 8 RestoreIncomplete"; Pending = $true; Actions = $true }
        )) {
        Start-Case -With $hdrClosed
        $guardLog = New-Object System.Collections.Generic.List[string]
        $null = Add-TestEvent -InSeconds $case.Second -Action { Save-Moment }
        $ErrorActionPreference = "Continue"
        $null = Invoke-TestWorker -Arguments "-Apply", "-RecoverXdrNativeHdr"
        Restore-Moment
        & $case.Then
        Complete-GuardedRepair -Why "test"
        $ErrorActionPreference = "Stop"
        $run = Get-StudioDisplayRepairRun -Root $fixture
        Assert-Value "The record says how it ended: $($case.Name)" @{ Run = $case.Run; Pending = $case.Pending; Kept = $case.Pending; Named = $case.Pending } @{
            Run = "$($run.State) $($run.ExitCode) $($run.Reason)"; Pending = $run.RestorePending; Kept = (Get-BackupState) -like "*Pending*"; Named = $run.Detail -like "*\XdrFallbackMonitor\*.json"
        }
    }
    Start-Case
    $guardLog = New-Object System.Collections.Generic.List[string]
    Set-StudioDisplayRepairRun -Root $fixture -New -Change @{ LogPath = $LogPath }
    & { function Invoke-GuardWriteBack { throw "There is nothing to put back." }; Complete-GuardedRepair -Why "test" }
    $run = Get-StudioDisplayRepairRun -Root $fixture
    Assert-Value "After a repair that had changed nothing, the display is left alone" @{ Run = "Finished 1 Stopped"; Actions = "" } @{ Run = "$($run.State) $($run.ExitCode) $($run.Reason)"; Actions = $pc.Actions -join ", " }
}

# --- real processes. The display answers always the same, and whatever would change it only writes down that it was asked
$standIn = @'
$events = Join-Path $PSScriptRoot "events.txt"
function Add-Event { param([string]$Text) [IO.File]::AppendAllText($events, "$([DateTime]::UtcNow.Ticks) $Text`r`n") }
function Test-Mark { param([string]$Name) [IO.File]::Exists((Join-Path $PSScriptRoot $Name)) }
function Get-StudioDisplayConnectionSnapshot {
    $there = -not (Test-Mark "away")
    $alone = $there -and -not (Test-Mark "both lit")
    [pscustomobject]@{
        Known = $true; StudioActive = $there; StudioAvailable = $there; ExternalOnly = $alone; CanSwitch = $there; UsbPresent = $there; Signature = "test"
        StudioTargetKey = "00000000:00000001:69"; StudioSourceName = "\\.\DISPLAY1"; StudioMonitorDevicePath = "\\?\DISPLAY#MS_0001#TEST#test"; AvailableInternalTargetCount = 1
    }
}
function Set-StudioDisplayExternalOnlyByTarget { param([string]$ExpectedKey, [switch]$ForceApply) Add-Event "XDR only"; [IO.File]::Delete((Join-Path $PSScriptRoot "both lit")); 0 }
function Get-StudioDisplayPresentXdrMonitorInstance { param([string]$DevicePath) "DISPLAY\MS_0001\TEST" }
function Invoke-StudioDisplayPnpUtil {
    param([string]$Arguments, [scriptblock]$EachSecond, [int]$TimeoutSeconds = 45)
    Add-Event "pnputil $Arguments"
    if (Test-Mark "found by the search") { [IO.File]::Delete((Join-Path $PSScriptRoot "away")) }
    [pscustomobject]@{ ExitCode = 0; Output = @() }
}
function Restore-StudioDisplayPanelLevel { param([object]$Before) Add-Event "panel $($Before.Level)" }
function Write-ProcessNote { param([string]$Name, [int]$Id = $PID) [IO.File]::WriteAllText((Join-Path $PSScriptRoot $Name), "$Id $((Get-Process -Id $Id).StartTime.Ticks)") }
function Get-StudioDisplayModeState { param($Connection) [pscustomobject]@{ Known = $true; HasCurrent5K = $true; HasCurrent5K60OrHigher = $true; Has5K60Enumerated = $true; Summary = "test mode" } }
function Get-StudioDisplayColorState { param($Connection) [pscustomobject]@{ Known = $true; HdrSupported = $true; HdrUnsupported = $false; HdrActive = $true; Summary = "test colour" } }
function Get-StudioDisplayBrightnessPercent { 50 }
function Get-StudioDisplayRuntimeState { [pscustomobject]@{ Ready = $true; Connection = Get-StudioDisplayConnectionSnapshot; ExternalOnly = $true; Current5K = $true; FiveK60Enumerated = $true; HdrActive = $true; BrightnessOk = $true; Detail = "test" } }
'@
$process = @'

function Test-IsAdministrator { -not [IO.File]::Exists((Join-Path $PSScriptRoot "no rights")) }
function Test-StudioDisplayWorker { $false }
function Stop-StudioDisplayWorker { throw "The test must not stop a worker." }
function Start-StudioDisplayWorker { throw "The test must not start a worker." }
'@
$mutexName = "StudioDisplayRepairGuardTest-" + [Guid]::NewGuid().ToString("N")
function New-ProgramFolder {
    # A space in the path checks the quoting as well. -Replace changes texts that have to be there.
    param([string]$Name, [string[]]$File, [string[]]$Mark, [hashtable]$Replace = @{})

    $folder = Join-Path $fixture "program $Name"
    [void][IO.Directory]::CreateDirectory("$folder\reports")
    foreach ($source in $File) {
        $text = [IO.File]::ReadAllText((Join-Path $SourceRoot $source)).Replace("StudioDisplayXdrTargetRefresh", "$mutexName-$Name")
        foreach ($old in $Replace.Keys) {
            if ($source -like "$(($old -split '\|')[0])*") {
                $old2 = ($old -split '\|', 2)[1]
                if (-not $text.Contains($old2)) { throw "$source no longer contains: $old2" }
                $text = $text.Replace($old2, $Replace[$old])
            }
        }
        if ($source -eq "StudioDisplayProcess.ps1") { $text += $process }
        [IO.File]::WriteAllText((Join-Path $folder $source), $text, (New-Object Text.UTF8Encoding($true)))
    }
    [IO.File]::WriteAllText("$folder\StudioDisplayHid.ps1", $standIn)
    foreach ($name in $Mark) { [IO.File]::WriteAllText("$folder\$name", "") }
    $folder
}
function Start-Program {
    param([string]$Path, [string[]]$Arguments)
    $started = Start-Process -FilePath (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe") -WindowStyle Hidden -PassThru -ArgumentList @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "`"$Path`"", $Arguments | ForEach-Object { $_ } | Where-Object { $_ })
    $null = $started.Handle
    $startedPrograms.Add($started)
    $started
}
function Read-SharedText {
    # The text of a file that another process may be writing to, or nothing.
    param([string]$Path)
    try { $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]"ReadWrite, Delete") }
    catch { return "" }
    try { (New-Object IO.StreamReader($stream)).ReadToEnd() } finally { $stream.Dispose() }
}
function Read-Event { param([string]$Folder) @((Read-SharedText "$Folder\events.txt") -split "\r?\n" | Where-Object { $_ } | ForEach-Object { [pscustomobject]@{ At = [long]($_ -split " ")[0]; Text = ($_ -split " ", 2)[1] } }) }
# A note holds the id of a process and when it began, because Windows soon gives the id to another one.
function Get-NotedProcess {
    param([string]$Path)
    $id, $ticks = (Read-SharedText $Path) -split " "
    if (-not $ticks) { return }
    Get-Process -Id ([int]$id) -ErrorAction SilentlyContinue | Where-Object { [Math]::Abs($_.StartTime.Ticks - [long]$ticks) -lt 1e7 }
}

function Test-Processes {
    function Get-Date { [DateTime]::Now } # Here the clock is the real one.
    # The made-up repair takes the mutex, writes what a real one writes, starts a tool and the guard, and then does what
    # its case says. The scheduled task runs it from a script with the name of the real one.
    $repair = @'
param([string]$LogPath, [string]$TaskStartedAt, [string]$Case)
. (Join-Path $PSScriptRoot "StudioDisplayProcess.ps1")
. (Join-Path $PSScriptRoot "StudioDisplayRepairStatus.ps1")
. (Join-Path $PSScriptRoot "StudioDisplayHid.ps1")
$scriptRoot = $PSScriptRoot
function Write-RepairLog { param([string]$Message) Add-StudioDisplayLogLine -Path $LogPath -Line $Message }
#START#
$mutex = [Threading.Mutex]::new($false, "#MUTEX#")
$null = $mutex.WaitOne(5000)
Write-ProcessNote "repair.pid"
Set-StudioDisplayRepairRun -Root $scriptRoot -New -Change @{ LogPath = $LogPath; Disruptive = $true; BackupWritten = $true; RestorePending = $true; PanelBefore = @{ Plan = "plan"; Level = 60; Own = 60 } }
Initialize-StudioDisplayRepairStatus -LogPath $LogPath -Mode $(if ($TaskStartedAt) { "Automatic" } else { "Manual" })
Set-StudioDisplayRepairStatus -Status Running -Percent 40 -Stage "test" -Description "test" -StageId link
[void][IO.Directory]::CreateDirectory((Join-Path $PSScriptRoot "backups\XdrFallbackMonitor"))
Write-StudioDisplayStateFile -Path (Join-Path $PSScriptRoot "backups\XdrFallbackMonitor\xdr-1.json") -State ([ordered]@{
    Version = 1; State = "Pending"; Step = "PnP"; Instance = "DISPLAY\MS_0001\TEST"; DevicePath = "\\?\DISPLAY#MS_0001#TEST#test"; InitialTarget = "00000000:00000001:69"
    CreatedAt = [DateTimeOffset]::Now.ToString("o"); Physical = @{ RouterInstanceId = "router"; UsbInstanceId = "usb" }
})
$tool = Start-Process ping.exe -ArgumentList "-n", "90", "127.0.0.1" -WindowStyle Hidden -PassThru
Write-ProcessNote "tool.pid" $tool.Id
Write-RepairLog "begins"
Start-RepairGuard
if ($Case -eq "writes") { Set-StudioDisplayRepairStatus -Status Running -Percent 80 -Stage "test" -Description "test" -StageId undo }
for ($second = 1; $second -le 90; $second++) {
    if ($Case -ne "silent") { Write-RepairLog "second $second" }
    # The guard is there when two of them would have been needed to start it.
    if ($Case -eq "ends" -and $second -ge 6) {
        Stop-Process -Id $tool.Id -Force
        Set-StudioDisplayRepairRun -Root $scriptRoot -Change @{ State = "Finished"; ExitCode = 3; Reason = "Hdr" }
        Add-Event "ends"
        $mutex.ReleaseMutex()
        exit 3
    }
    Start-Sleep -Seconds 1
}
'@
    $starter = Get-FunctionSource -Path "$SourceRoot\Repair-StudioDisplayIntegrated.ps1" -Name "Start-RepairGuard"
    $outer = 'param([string]$LogPath, [string]$TaskStartedAt, [string]$Case) . (Join-Path $PSScriptRoot "StudioDisplayHid.ps1"); Write-ProcessNote "outer.pid"
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot "Repair-StudioDisplayIntegrated.ps1") -LogPath $LogPath -TaskStartedAt $TaskStartedAt -Case $Case
[IO.File]::WriteAllText((Join-Path $PSScriptRoot "went on.txt"), "")'
    # Writing back only writes down that it was done, fails or hangs, as the case wants it.
    $writer = @'

function Wait-StudioDisplayXdrCycleTopology { param($Scope, [switch]$RestoreExternal, [int]$TimeoutSeconds) Add-Event "desktop $($Scope.RouterInstanceId) $($Scope.RecheckPhysical)" }
function Restore-StudioDisplayPendingFallbackMonitors {
    param([string]$BackupDirectory, $Scope, [scriptblock]$Log)
    Add-Event "write back"
    Write-ProcessNote "writer.pid"
    if (Test-Mark "hangs") { Start-Sleep -Seconds 90 }
    if (Test-Mark "fails") { return $false }
    foreach ($path in [IO.Directory]::GetFiles($BackupDirectory)) {
        $record = Read-StudioDisplayStateFile -Path $path
        $record.State = "Restored"
        Write-StudioDisplayStateFile -Path $path -State $record
    }
    $true
}
'@
    $files = "Watch-StudioDisplayRepair.ps1", "StudioDisplayProcess.ps1", "StudioDisplayState.ps1", "StudioDisplayRepairStatus.ps1", "StudioDisplayXdrFallbackMonitor.ps1", "StudioDisplayXdrLinkCycle.ps1"
    $quick = @{
        "Watch|Asked = 90 " = "Asked = 3 "; "Watch|Silent = 840 " = "Silent = 7 "; "Watch|Task = 660 " = "Task = 9 "
    }
    $cases = [ordered]@{
        ends = @{ Case = "ends" }
        asked = @{ Case = "works"; Ask = $true; Mark = @() }
        writes = @{ Case = "writes"; Limit = 15 }
        silent = @{ Case = "silent" }
        task = @{ Case = "works"; Task = $true }
        vanishes = @{ Case = "works"; Kill = $true }
        fails = @{ Case = "silent"; Mark = @("fails") }
        hangs = @{ Case = "silent"; Ask = $true; Mark = @("hangs"); Limit = 8 }
    }
    $clock = [Diagnostics.Stopwatch]::StartNew()
    foreach ($name in $cases.Keys) {
        $case = $cases[$name]
        # Only where the limit for writing back matters is it short. On a busy PC, a process may need seconds to start.
        $limit = if ($case.Limit) { $case.Limit } else { 180 }
        $case.Folder = New-ProgramFolder -Name $name -File $files -Mark $case.Mark -Replace ($quick + @{
            "Watch|Writing = 180 " = "Writing = $limit "
            # Says when the guard stands in line, which takes a while on a busy PC.
            "Watch|try { `$null = `$Mutex.WaitOne() }" = "[IO.File]::WriteAllText('$fixture\program $name\in line.txt', ''); try { `$null = `$Mutex.WaitOne() }"
        })
        [IO.File]::AppendAllText("$($case.Folder)\StudioDisplayXdrLinkCycle.ps1", $writer)
        [IO.File]::WriteAllText("$($case.Folder)\Repair-StudioDisplayIntegrated.ps1", $repair.Replace("#START#", $starter).Replace("#MUTEX#", "$mutexName-$name"), (New-Object Text.UTF8Encoding($true)))
        $case.Log = "$($case.Folder)\reports\StudioDisplayTest.log"
        $script = "Repair-StudioDisplayIntegrated.ps1"
        $arguments = @("-LogPath", "`"$($case.Log)`"", "-Case", $case.Case)
        if ($case.Task) {
            $script = "Invoke-StudioDisplayAutoRepair.ps1"
            [IO.File]::WriteAllText("$($case.Folder)\$script", $outer)
            $arguments += "-TaskStartedAt", [DateTime]::Now.ToString("o")
        }
        $case.Process = Start-Program -Path "$($case.Folder)\$script" -Arguments $arguments
        $case.Free = $false # somebody else could have taken the mutex before the record was complete
        $case.Done = $false
    }

    # The real repair starts the guard as well.
    $real = New-ProgramFolder -Name "real" -File ($files + "Repair-StudioDisplayIntegrated.ps1", "StudioDisplayXdrNativeRecovery.ps1")
    $watch = [IO.File]::ReadAllText("$real\Watch-StudioDisplayRepair.ps1")
    [IO.File]::WriteAllText("$real\Watch-StudioDisplayRepair.ps1", $watch.Replace('$ErrorActionPreference = "Continue"', '$ErrorActionPreference = "Continue"; [IO.File]::AppendAllText((Join-Path $scriptRoot "guard.txt"), "$Launch $RepairProcessId $TaskStartedAt|")'), (New-Object Text.UTF8Encoding($true)))
    $task = [DateTime]::Now.ToString("o")
    $program = Start-Program -Path "$real\Repair-StudioDisplayIntegrated.ps1" -Arguments "-Apply", "-TaskStartedAt", $task, "-LogPath", "`"$real\reports\StudioDisplayReal.log`""

    # Tries all the time to take the mutexes, as the tray and the next repair do, until every guard has closed its own.
    while ($clock.Elapsed.TotalSeconds -lt 75 -and @($cases.Values | Where-Object { -not $_.Done })) {
        foreach ($name in $cases.Keys) {
            $case = $cases[$name]
            if ($case.Done) { continue }
            $begun = [IO.File]::Exists("$($case.Folder)\repair.pid")
            if ($begun -and $case.Ask -and -not $case.Asked) {
                $case.Asked = $true
                Save-StudioDisplayRepairStop -Root $case.Folder -LogPath $case.Log
            }
            if ($begun -and $case.Kill -and -not $case.Killed -and [IO.File]::Exists("$($case.Folder)\in line.txt") -and (Read-SharedText $case.Log) -match "second 3") {
                $case.Killed = $true
                foreach ($note in "repair.pid", "tool.pid") { Get-NotedProcess "$($case.Folder)\$note" | Stop-Process -Force }
            }
            try { $mutex = [Threading.Mutex]::OpenExisting("$mutexName-$name") }
            catch { if ($begun -and $case.Process.HasExited) { $case.Done = $true; $case.DoneAt = [DateTime]::UtcNow.Ticks }; continue }
            $got = try { $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $true }
            if ($got) {
                if ($begun -and (Get-StudioDisplayRepairRun -Root $case.Folder).State -eq "Running") { $case.Free = $true }
                $mutex.ReleaseMutex()
            }
            $mutex.Dispose()
        }
        [Threading.Thread]::Sleep(10)
    }

    $order = "pnputil /scan-devices, desktop router True, write back, panel 60"
    $expected = @{
        ends = @{ Run = "Finished 3 Hdr"; Events = "ends"; Backup = "Pending"; Pending = $true; Progress = "Running link"; Why = "" }
        asked = @{ Run = "Finished 8 Cancelled"; Events = $order; Backup = "Restored"; Pending = $false; Progress = "Waiting undo"; Why = "asked to end" }
        writes = @{ Run = "Finished 1 Stopped"; Events = $order; Backup = "Restored"; Pending = $false; Progress = "Failed undo"; Why = "writing back" }
        silent = @{ Run = "Finished 1 Stopped"; Events = $order; Backup = "Restored"; Pending = $false; Progress = "Failed undo"; Why = "not written" }
        task = @{ Run = "Finished 1 Stopped"; Events = $order; Backup = "Restored"; Pending = $false; Progress = "Failed undo"; Why = "scheduled task" }
        vanishes = @{ Run = "Finished 1 Stopped"; Events = $order; Backup = "Restored"; Pending = $false; Progress = "Failed undo"; Why = "without a result" }
        fails = @{ Run = "Finished 1 RestoreIncomplete"; Events = $order; Backup = "Pending"; Pending = $true; Progress = "Failed undo"; Why = "not written" }
        hangs = @{ Run = "Finished 8 RestoreIncomplete"; Events = "pnputil /scan-devices, desktop router True, write back"; Backup = "Pending"; Pending = $true; Progress = "Failed undo"; Why = "takes too long" }
    }
    foreach ($name in $cases.Keys) {
        $case = $cases[$name]
        $folder = $case.Folder
        $run = Get-StudioDisplayRepairRun -Root $folder
        $log = Read-SharedText $case.Log
        $events = Read-Event -Folder $folder
        $progress = Read-StudioDisplayStateFile -Path "$folder\reports\StudioDisplayTest.progress.json"
        $why = $expected[$name].Why
        $actual = @{
            Run = "$($run.State) $($run.ExitCode) $($run.Reason)"; Events = @($events.Text) -join ", "; Pending = $run.RestorePending; Free = $case.Free; Done = $case.Done
            Backup = (Read-StudioDisplayStateFile -Path "$folder\backups\XdrFallbackMonitor\xdr-1.json").State; Progress = "$($progress.Status) $($progress.StageId)"
            Why = if ($why -and $log.Contains($why)) { $why } elseif ($log -like "*Guard:*") { "$(($log -split "`r?`n" | Where-Object { $_ -like '*Guard:*' }) -join ' | ')" } else { "" }
            Alive = @("repair.pid", "tool.pid", "writer.pid", "outer.pid" | ForEach-Object { $note = $_; Get-NotedProcess "$folder\$note" | ForEach-Object { "$note $($_.ProcessName) since $($_.StartTime.ToString('HH:mm:ss'))" } }) -join ", "
            WentOn = [IO.File]::Exists("$folder\went on.txt")
        }
        $title = switch ($name) {
            "ends" { "When a repair ends by itself, the guard changes nothing and lets the mutex go" }
            "asked" { "A repair that does not react to the user is ended, and then everything is put back in this order" }
            "writes" { "So is one that never ends writing back" }
            "silent" { "And one that writes nothing any more" }
            "task" { "Before the scheduled task runs out of time, the repair ends together with the script that called it" }
            "vanishes" { "The guard also completes a repair that somebody else has ended" }
            "fails" { "What cannot be written back stays in the backup, and the record says so" }
            "hangs" { "Writing back has a time limit as well" }
        }
        Assert-Value $title ($expected[$name] + @{ Free = $false; Done = $true; Alive = ""; WentOn = $false }) $actual
    }
    $ends = $cases.ends
    $endedAt = @(Read-Event -Folder $ends.Folder | Where-Object { $_.Text -eq "ends" })[0].At
    $after = ($ends.DoneAt - $endedAt) / 1e7
    Assert-Value "The guard is gone within three seconds after the repair" @{ InTime = $true } @{ InTime = $endedAt -and $after -lt 3 }

    $ended = $program.WaitForExit(30000)
    $id = $program.Id
    $deadline = $clock.Elapsed.TotalSeconds + 10
    $gone = $false
    while (-not $gone -and $clock.Elapsed.TotalSeconds -lt $deadline) {
        $noted = (Read-SharedText "$real\guard.txt") -like "*|*|"
        try { [Threading.Mutex]::OpenExisting("$mutexName-real").Dispose() } catch { $gone = $noted }
        [Threading.Thread]::Sleep(50)
    }
    $run = Get-StudioDisplayRepairRun -Root $real
    Assert-Value "The real repair starts the guard, which ends with it" @{ Ended = $true; Code = 0; Guard = "True $id $task|False $id $task|"; Gone = $true; Run = "Finished 0 Ready" } @{
        Ended = $ended; Code = $program.ExitCode; Guard = Read-SharedText "$real\guard.txt"; Gone = $gone; Run = "$($run.State) $($run.ExitCode) $($run.Reason)"
    }
}

# --- the search for the display
function Test-Search {
    $quick = @{
        "Find|`$limitSeconds = 45" = "`$limitSeconds = 7"; "Find|`$seconds -ge 25" = "`$seconds -ge 3"
        "Find|return [StudioDisplay.DisplayPoll]::D3DKMTPollDisplayChildren([ref]`$request)" = "Add-Event `"drivers `$(`$request.Flags)`"; return 0"
    }
    $files = "Find-StudioDisplayXdr.ps1", "StudioDisplayProcess.ps1", "StudioDisplayState.ps1"
    $once = "drivers 25, pnputil /scan-devices"
    $cases = [ordered]@{
        there = @{ Name = "The display is there"; Code = 0; Events = $once; Mark = @() }
        back = @{ Name = "Windows finds the display"; Code = 0; Events = $once; Mark = "away", "found by the search" }
        none = @{ Name = "Windows does not find it, also not the second time"; Code = 2; Events = "$once, $once"; Mark = @("away") }
        user = @{ Name = "Without administrator rights, only the drivers are asked"; Code = 2; Events = "drivers 25, drivers 25"; Mark = "away", "no rights" }
        busy = @{ Name = "A repair is under way"; Code = 8; Events = ""; Mark = @("away") }
    }
    $held = [Threading.Mutex]::new($true, "$mutexName-busy")
    foreach ($name in $cases.Keys) {
        $cases[$name].Folder = New-ProgramFolder -Name $name -File $files -Mark $cases[$name].Mark -Replace $quick
        $cases[$name].Process = Start-Program -Path "$($cases[$name].Folder)\Find-StudioDisplayXdr.ps1"
    }
    foreach ($name in $cases.Keys) {
        $case = $cases[$name]
        $ended = $case.Process.WaitForExit(50000)
        $left = try { [Threading.Mutex]::OpenExisting("$mutexName-$name").Dispose(); $true } catch { $false }
        Assert-Value "The search for the display: $($case.Name)" @{ Ended = $true; Code = $case.Code; Events = $case.Events; Left = $name -eq "busy"; Log = $true } @{
            Ended = $ended; Code = $case.Process.ExitCode; Events = @((Read-Event -Folder $case.Folder).Text) -join ", "; Left = $left; Log = [IO.File]::Exists("$($case.Folder)\reports\StudioDisplayXdrSearch.log")
        }
    }
    $held.ReleaseMutex()
    $held.Dispose()

    $text = [IO.File]::ReadAllText("$SourceRoot\Find-StudioDisplayXdr.ps1")
    Assert-Value "The search takes 45 seconds at most and touches neither the layout nor a device" @{ Limit = $true; Changes = "" } @{
        Limit = $text -match '(?m)^\$limitSeconds = 45\r?$'
        Changes = @("Set-StudioDisplay", "restart-device", "remove-device", "Repair-StudioDisplay", "DisplaySwitch" | Where-Object { $text.Contains($_) }) -join ", "
    }
    # The declaration is compiled and the function looked up, but it is not called.
    $poll = [System.Management.Automation.Language.Parser]::ParseInput((Get-FunctionSource -Path "$SourceRoot\Find-StudioDisplayXdr.ps1" -Name "Invoke-DisplayPoll"), [ref]$null, [ref]$null).Find({
        param($node) $node -is [System.Management.Automation.Language.CommandAst] -and $node.GetCommandName() -eq "Add-Type" }, $true)
    . ([scriptblock]::Create($poll.Extent.Text))
    Add-Type -Namespace StudioDisplayTest -Name Library -MemberDefinition @"
[DllImport("kernel32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr LoadLibraryW(string name);
[DllImport("kernel32.dll", CharSet = CharSet.Ansi)] public static extern IntPtr GetProcAddress(IntPtr library, string name);
"@
    Assert-Value "Windows has the function that asks the graphics drivers" @{ Found = $true; Size = 8 } @{
        Found = [StudioDisplayTest.Library]::GetProcAddress([StudioDisplayTest.Library]::LoadLibraryW("gdi32.dll"), "D3DKMTPollDisplayChildren") -ne [IntPtr]::Zero
        Size = [Runtime.InteropServices.Marshal]::SizeOf([type][StudioDisplay.DisplayPoll+Request])
    }
}

try {
    try { & "Test-$Part" }
    catch { $results.Add([pscustomobject]@{ Name = "The part $Part runs to its end"; Ok = $false; Detail = "$($_.Exception.Message) $($_.ScriptStackTrace)" }) }
    $results
}
finally { Remove-Fixture }
