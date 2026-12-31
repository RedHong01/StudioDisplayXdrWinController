[CmdletBinding()]
param([string]$SourceRoot)

# Checks the passive observer of repairs and the trace of the brightness keys. Their code is the project's own. The
# display, the repairs, the clock and the keys are simulated, and nothing on this PC changes. Exits with 1 when a
# check fails.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }

$script:failed = 0
$script:passed = 0
function Assert-That {
    param([string]$Name, [bool]$Condition, [string]$Detail = "")

    if ($Condition) { $script:passed++; Write-Host "[PASS] $Name" }
    else { $script:failed++; Write-Host "[FAIL] $Name $Detail" }
}

function Get-ScriptStatement {
    # Returns the statements of a script as texts, so that some of them can run here.
    param([string]$Name)

    $text = [IO.File]::ReadAllText((Join-Path $SourceRoot $Name)).Replace('$PSScriptRoot', '$SourceRoot')
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$null)
    $ast.EndBlock.Statements | ForEach-Object { $_.Extent.Text }
}

$fixture = Join-Path ([IO.Path]::GetTempPath()) ("Studio Display 测试 " + [Guid]::NewGuid().ToString("N"))
$InstallRoot = $fixture
$RunLabel = "重新连接"
$started = New-Object System.Collections.Generic.List[object]
New-Item -ItemType Directory -Force -Path (Join-Path $fixture "reports") | Out-Null

try {
    # Behind its last function stands the main part of the observer. It runs below on a simulated PC. The rest is
    # loaded here.
    $statements = @(Get-ScriptStatement "Watch-StudioDisplayHotplugAutomation.ps1")
    for ($last = $statements.Count - 1; $statements[$last] -notlike "function *"; $last--) { }
    $main = [scriptblock]::Create($statements[($last + 1)..($statements.Count - 1)] -join "`n")
    . ([scriptblock]::Create(($statements[0..$last] + ($statements -like "Add-Type *")) -join "`n"))
    $ErrorActionPreference = "Stop"

    # The tray decides whether a repair starts, and starts the observer. These are its own functions for that.
    . (Join-Path $SourceRoot "StudioDisplayState.ps1")
    . ([scriptblock]::Create((@(Get-ScriptStatement "StudioDisplayAutomation.ps1") -match '^function (Save-StudioDisplayDecision|Start-StudioDisplayObserver) ') -join "`n"))
    $automation = @{ Root = $fixture; Reason = "重新连接 & 'XDR'" }
    function Write-AppLog { param([string]$Message) Add-LogLine $sharedLog $Message }
    function Get-ObserverCall {
        # Returns the arguments with which the tray would start an observer now, nothing if it would not.
        $call = @{}
        function Start-StudioDisplayScript { param([string]$Path, [string[]]$Arguments) $call.Arguments = $Arguments }
        Start-StudioDisplayObserver
        $call.Arguments
    }

    # --- What the observer asks this PC -----------------------------------------------------------------------
    [void](Get-ObserverSnapshot) # The first call compiles the display queries.
    $looks = New-Object System.Collections.Generic.HashSet[string]
    $best = (1..10 | ForEach-Object { (Measure-Command { [void]$looks.Add((Get-ObserverSnapshot | ConvertTo-Json -Depth 4 -Compress)) }).TotalMilliseconds } |
        Measure-Object -Minimum).Minimum
    # The start of a PowerShell is the yardstick, because a busy PC slows both down.
    $start = (Measure-Command { powershell.exe -NoProfile -Command 1 }).TotalMilliseconds
    Assert-That "one look at this PC takes less than half the time that a PowerShell needs to start" ($best -lt $start / 2) ("{0:0} and {1:0} ms" -f $best, $start)
    Assert-That "it finds the same as long as nothing changes" ($looks.Count -eq 1) ($looks -join "`n")

    $query = "SELECT DeviceID, ConfigManagerErrorCode FROM Win32_PnPEntity WHERE DeviceID LIKE 'USB\\VID[_]%' OR DeviceID LIKE 'HID\\VID[_]%'"
    $listed = @(Get-CimInstance -Query $query | ForEach-Object { "$($_.DeviceID) $($_.ConfigManagerErrorCode)" })
    $problems = [StudioDisplayObserverNative]::GetDeviceProblems("VID_")
    $different = @(Compare-Object $listed @($problems.Keys | ForEach-Object { "$_ $($problems[$_])" }))
    Assert-That "the direct device query finds the same devices and problems as WMI" ($different.Count -eq 0) ($different.InputObject -join ", ")

    # A Task Scheduler that has only the task that the project registers. It says 3 for ready and 4 for running.
    $registrar = [IO.File]::ReadAllText((Join-Path $SourceRoot "Register-StudioDisplayAutoRepairTask.ps1"))
    $states = & {
        $scheduler = [pscustomobject]@{} | Add-Member ScriptMethod Connect { } -PassThru |
            Add-Member ScriptMethod GetFolder { param($Path) if ($Path -eq "\") { $scheduler } } -PassThru |
            Add-Member ScriptMethod GetTask { param($Name) if ($registrar.Contains("`"$Name`"")) { $task } } -PassThru
        function New-Object { $scheduler }
        foreach ($number in 3, 4) {
            $task = [pscustomobject]@{ State = $number; LastRunTime = Get-Date; LastTaskResult = 0 }
            (Get-TaskState).State
        }
    }
    Assert-That "the observer finds the repair task and knows whether it runs" ("$states" -eq "Ready Running") "$states"

    # GetLastInputInfo counts unsigned, TickCount signed: 30 days are 2592000000 or -1702967296 milliseconds.
    $idle = try { Get-IdleSeconds -TickCount -1702967296 -LastInput 2591995000 } catch { "$_" }
    Assert-That "the idle time is known after 30 days without a restart" ($idle -eq 5) "$idle"
    $idle = try { Get-IdleSeconds -TickCount 1000 -LastInput 4294966296 } catch { "$_" }
    Assert-That "the idle time is known when the counter starts over after 49 days" ($idle -eq 2) "$idle"

    # --- The simulated PC -------------------------------------------------------------------------------------
    function Get-TaskState { [ordered]@{ Found = $true; State = $pc.Task } }
    function Test-StudioDisplayMutexHeld {
        param([string]$Name)
        if ($Name -ne "StudioDisplayXdrTargetRefresh") { return $true }
        if ($pc.Task -eq "Running") { $pc.Disturbed = $true }
        $pc.Repair
    }
    function Test-StudioDisplayWorker { param([string[]]$Name) $true }
    function Get-StudioDisplayConnectionSnapshot {
        if (-not $pc.Answers) { throw "The display topology is changing." }
        [pscustomobject]@{ Known = $true; Signature = "XDR"; StudioMonitorDevicePath = "monitor"; UsbPresent = $true }
    }
    function Get-StudioDisplayModeState { param($Connection) [pscustomobject]@{ Known = $true; HasCurrent5K = $true; Has5K60Enumerated = $true } }
    function Get-StudioDisplayColorState {
        param($Connection)
        # The brightness keys change the SDR white level all the time.
        $pc.SdrWhite++
        [pscustomobject]@{ Known = $true; HdrActive = $pc.Hdr; HdrSupported = $pc.Hdr; HdrUnsupported = -not $pc.Hdr; WcgActive = -not $pc.Hdr; SdrWhiteNits = $pc.SdrWhite }
    }
    function Get-AppleUsbSnapshot { [ordered]@{ QueryOk = $true; DeviceCount = 16; Failed = @([ordered]@{ InstanceId = "USB\VID_05AC&PID_1116&MI_08\7"; ConfigManagerErrorCode = 10 }) } }
    function Get-UserActivityState {
        $pc.Idle++
        [ordered]@{ IdleSeconds = $pc.Idle; ForegroundProcess = "记事本"; UserActiveLikely = $pc.UserActive }
    }

    $repairLog = Join-Path $reportsRoot "StudioDisplayAutoIntegratedRepair-20300101-120000.log"
    function New-Pc {
        param([switch]$WithoutHdr)
        foreach ($file in [IO.Directory]::GetFiles($reportsRoot) + $sharedLog + $pidPath) { [IO.File]::Delete($file) }
        $script:pc = @{ Task = "Ready"; Repair = $false; Disturbed = $false; Answers = $true; Hdr = -not $WithoutHdr; SdrWhite = 0; Idle = 0; UserActive = $false }
    }
    function Add-LogLine {
        param([string]$Path, [string]$Text)
        [IO.File]::AppendAllText($Path, "2030-01-01 12:00:00.000 $Text`r`n")
    }
    function Invoke-Watch {
        # Runs the observer's main part on a simulated clock. $Events says what happens at which second.
        param([hashtable]$Events = @{}, [int]$PollSeconds = 5, [int]$DurationMinutes = 20, [bool]$ExitAfterTaskCompletes = $true)

        $clock = @{ Seconds = 0; Asked = 0 }
        $due = New-Object System.Collections.Generic.Queue[int] (, [int[]]@($Events.Keys | Sort-Object))
        function Get-Date {
            if (++$clock.Asked -gt 100) { $clock.Asked = 0; throw "It does not pause." }
            ([DateTime]"2030-01-01 12:00").AddSeconds($clock.Seconds)
        }
        function Start-Sleep {
            [CmdletBinding()]
            param([ValidateRange(1, 60)][int]$Seconds)
            $clock.Asked = 0
            $clock.Seconds += $Seconds
            if ($clock.Seconds -gt 1300) { throw "It does not end." }
            while ($due.Count -and $due.Peek() -le $clock.Seconds) { & $Events[$due.Dequeue()] }
        }
        $problem = try { . $main 6>$null } catch { "$_" }

        $summary = [IO.File]::ReadAllText($summaryPath) | ConvertFrom-Json
        [pscustomobject]@{
            Seconds = $clock.Seconds
            Reason = "$($summary.Reason) $problem".Trim()
            Report = @([IO.File]::ReadAllLines($jsonlPath) | ConvertFrom-Json)
            Summary = $summary
        }
    }
    function Assert-End {
        param([string]$Name, [object]$Watch, [int]$Second, [string]$Reason = "quiet")
        Assert-That $Name ($Watch.Reason -eq $Reason -and $Watch.Seconds -ge $Second -and $Watch.Seconds -lt $Second + 10) "ended after $($Watch.Seconds) s: $($Watch.Reason)"
    }
    function Get-Message { param([object]$Watch, [string]$Kind) @($Watch.Report | Where-Object { $_.Kind -eq $Kind } | ForEach-Object { $_.Message }) }

    # --- When the watch ends ----------------------------------------------------------------------------------
    New-Pc
    $watch = Invoke-Watch
    Assert-End "without a repair the watch ends after two minutes" $watch 120
    $messages = (Get-Message $watch "snapshot") -join ", "
    Assert-That "a report in which nothing changes has the first and the last snapshot only" ($messages -eq "first, last") $messages
    $healthy = "$($watch.Summary.IssueCounts.PSObject.Properties.Name)"

    $chatter = @{}
    foreach ($second in 0..60 | ForEach-Object { $_ * 20 + 1 }) {
        $chatter[$second] = {
            Add-LogLine $sharedLog "Pipeline decision for startup: stage=HdrClosed action=Stop detail=5K60 works, but HDR supported=False"
            Add-LogLine $sharedLog "The automatic repair of Hdr has ended: HDR supported=False, mode=WCG"
            Add-LogLine $sharedLog "Studio Display brightness set to 45% by a brightness key."
        }
    }
    New-Pc -WithoutHdr
    $watch = Invoke-Watch $chatter
    Assert-End "it ends as early while the display waits and the tray keeps writing to its log" $watch 120
    $counted = $watch.Summary.IssueCounts.HdrCapabilityGateClosed
    Assert-That "what the log repeats is counted, but reported once" ($counted -ge 5 -and (Get-Message $watch "issue").Count -eq 1 -and (Get-Message $watch "decision").Count -eq 1) "count=$counted issues=$(Get-Message $watch 'issue') decisions=$(Get-Message $watch 'decision')"
    $issues = "$($watch.Summary.IssueCounts.PSObject.Properties.Name | Sort-Object)"
    Assert-That "a display without HDR has its issues in the report, a healthy one none" ($issues -eq "AppleUsbMi08Mi09FailedStart HdrCapabilityGateClosed WcgIsNotHdr" -and -not $healthy) "without HDR: $issues; healthy: $healthy"

    New-Pc
    $watch = Invoke-Watch @{ 27 = { $pc.Task = "Running" }; 310 = { $pc.Task = "Ready" } }
    Assert-End "a repair that starts after 27 seconds is watched to its end" $watch 430
    Assert-That "the report shows its start and its end" ((Get-Message $watch "snapshot") -join ", " -eq "first, changed: RepairRunning, Task, changed: RepairRunning, Task, last" -and $watch.Summary.SawRepairRunning -and -not $watch.Summary.RepairRunning) ((Get-Message $watch "snapshot") -join ", ")
    Assert-That "a silent repair is reported every 90 seconds" ((Get-Message $watch "stall").Count -eq 3) "$((Get-Message $watch 'stall').Count) times"
    Assert-That "while its task runs, a repair can take the mutex undisturbed" (-not $pc.Disturbed)

    New-Pc
    $watch = Invoke-Watch @{ 119 = { $pc.Task = "Running" }; 300 = { $pc.Task = "Ready" } }
    Assert-End "so is one that starts when the two minutes are almost over" $watch 420

    New-Pc
    $watch = Invoke-Watch @{ 20 = { $pc.Task = "Running" }; 239 = { $pc.Task = "Ready" }; 336 = { $pc.Task = "Running" }; 430 = { $pc.Task = "Ready" } }
    Assert-End "a failed repair that the tray repeats 97 seconds later is seen twice" $watch 550

    New-Pc
    $watch = Invoke-Watch @{ 60 = { $pc.Repair = $true }; 200 = { $pc.Repair = $false } }
    Assert-End "a repair outside the scheduled task is watched to its end" $watch 320

    New-Pc
    $watch = Invoke-Watch @{ 90 = { Add-LogLine $repairLog "Running HDR state repair." } }
    Assert-End "a new line in the log of a repair prolongs the watch" $watch 210

    New-Pc
    $watch = Invoke-Watch @{ 90 = { $pc.Hdr = $false } }
    Assert-End "a change of the display prolongs the watch" $watch 210
    Assert-That "the snapshot says what changed" ((Get-Message $watch "snapshot")[1] -eq "changed: Hdr") (Get-Message $watch "snapshot")[1]

    New-Pc
    $watch = Invoke-Watch @{ 90 = { Save-StudioDisplayDecision -Stage "HotplugTargetReady" -Action "ProbeAndDecide" -Detail "ready" } }
    Assert-End "a new decision of the tray prolongs the watch, because a repair can follow" $watch 210
    Assert-That "the report has that decision" ($watch.Summary.LastDecision -eq "HotplugTargetReady ProbeAndDecide") "$($watch.Summary.LastDecision)"

    New-Pc
    $watch = Invoke-Watch @{ 30 = { $pc.Answers = $false }; 90 = { $pc.Answers = $true } }
    Assert-End "a display query that fails for a minute does not end the watch" $watch 205
    New-Pc
    $pc.Answers = $false
    $watch = Invoke-Watch -PollSeconds 60
    Assert-End "one that always fails ends it after twenty minutes" $watch 1200 "time-limit"
    Assert-That "the report says why" ((Get-Message $watch "error")[0] -eq "The display topology is changing.") (Get-Message $watch "error")[0]

    New-Pc
    $watch = Invoke-Watch @{ 20 = { $pc.Task = "Running" } } -PollSeconds 60
    Assert-End "a repair that hangs is watched for twenty minutes" $watch 1200 "time-limit"
    New-Pc
    $watch = Invoke-Watch -DurationMinutes 4 -ExitAfterTaskCompletes $false
    Assert-End "without -ExitAfterTaskCompletes the watch lasts the whole time" $watch 240 "time-limit"

    # --- What the report says ---------------------------------------------------------------------------------
    New-Pc
    $watch = Invoke-Watch @{
        20 = { $pc.Task = "Running"; Add-LogLine $repairLog "Running HDR state repair." }
        50 = { $pc.UserActive = $true }
        95 = { $pc.UserActive = $false; $pc.Task = "Ready" }
    }
    Assert-That "input during a sensitive step is noted every 15 seconds" ((Get-Message $watch "user-overlap").Count -eq 3 -and $watch.Summary.UserActivityOverlapCount -eq 3) "$((Get-Message $watch 'user-overlap').Count) times"
    $programs = "$($watch.Summary.User.ForegroundProcess) $(@($watch.Report | Where-Object { $_.Kind -eq "snapshot" })[0].Data.User.ForegroundProcess)"
    Assert-That "both report files keep Chinese text" ($watch.Summary.RunLabel -eq $RunLabel -and $programs -eq "记事本 记事本") "$($watch.Summary.RunLabel) $programs"

    New-Pc
    $state = New-ObserverState -Now (Get-Date)
    Write-ObserverEvent -Kind "test" -Message "alone" 6>$null
    $reader = [IO.File]::Open($jsonlPath, "Open", "Read", "ReadWrite, Delete")
    $problem = try { Write-ObserverEvent -Kind "test" -Message "with a reader" 6>$null } catch { "$_" } finally { $reader.Dispose() }
    $lines = ([IO.File]::ReadAllLines($jsonlPath) | ConvertFrom-Json | ForEach-Object { $_.Message }) -join " / "
    Assert-That "the report loses no line while another program reads it" ($lines -eq "alone / with a reader") "$lines $problem"
    $problem = & {
        $jsonlPath = Join-Path $fixture "missing\watch.jsonl"
        try { Write-ObserverEvent -Kind "test" -Message "lost" 6>$null } catch { "$_" }
    }
    Assert-That "a report that cannot be written does not end the watch" (-not $problem) $problem

    # A line, the stage that it starts and the issue that it shows.
    $examples = @(
        @("Automatic repair started. Reason=重新连接 Log=repair.log", "ScheduledTaskStarted", ""),
        @("Automatic repair finished with exit code 8 (LayoutChanged). ", "RepairSkipped", ""),
        @("Native recovery before: target=1 monitor=1 HDR supported=False, mode=WCG, flags=0x000000c7", "NativeHdrRecovery", "HdrCapabilityGateClosed"),
        @("Native HDR repair interrupted: The XDR is no longer the only active display.", "observer-started", "NativeHdrRecoveryStopped"),
        @("Studio Display XDR link refresh: Restarting the display's USB4 router. Its picture, sound and camera drop out for some seconds.", "AppleUsb4RouterRestart", ""),
        @("Windows lists 5K60. Restoring the XDR-only desktop and the 5K mode.", "FiveK60ModeTableRecovered", ""),
        @("5K60 mode table: current mode 5120x2880@60Hz, 5K at 60 Hz", "observer-started", ""),
        @("5K60 mode table: current mode 5120x2880@60Hz, 5K at no Hz", "observer-started", "Desktop5KButModeTableDegraded"),
        @("HDR state: HDR supported=True, mode=WCG, flags=0x000000c7", "observer-started", "WcgIsNotHdr"),
        @("HDR state repair: WARNING: HDR state request was not sent because Windows reports HighDynamicRangeSupported=False for the active path.", "observer-started", "HdrPacketBlockedBeforeSend"),
        @("  USB\VID_05AC&PID_1116&MI_08\7 USB 'Apple' status=Error problem=CM_PROB_FAILED_START", "observer-started", "AppleUsbMi08Mi09FailedStart"),
        @("Apple USB/HID interface repair: APPLE_USB_REBOOT_REQUIRED=True label='Apple USB' instanceId='1' exitCode=3010", "observer-started", "AppleUsbRestartRequiresReboot"),
        @("Brightness services started again: True.", "BrightnessRestore", ""),
        @("Automatic repair finished with exit code 0 (Ready). ", "CompleteCode0", ""),
        @("Integrated repair finished with exit code 3 (Hdr). Windows reports no HDR support.", "CompleteWithFailure", "")
    )
    $misread = foreach ($example in $examples) {
        $state = New-ObserverState -Now (Get-Date)
        Register-LogLine -Line $example[0] -Source "test" 6>$null
        if ($state.Stage -ne $example[1] -or "$($state.IssueCounts.Keys)" -ne $example[2]) { "$($example[0]) -> $($state.Stage) $($state.IssueCounts.Keys)" }
    }
    Assert-That "the lines of a repair give the right stages and issues" (-not $misread) ($misread -join "; ")

    # The labels of "Running <label>." and the values stand elsewhere in the scripts that write these lines.
    $writers = (Get-ChildItem -LiteralPath $SourceRoot -Filter *.ps1 | Where-Object { $_.Name -notmatch '^(Watch|Test)-' -or $_.Name -eq "Test-StudioDisplayResolutionLadder.ps1" } |
        ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"
    $orphaned = @(foreach ($pattern in @($stagePatterns.Values) + @($issuePatterns.Values) | ForEach-Object { $_ -split '\|' }) {
        $text = ($pattern -replace '^Running ' -split '\\|\[|\.\*')[0] -replace '(?<==)(True|False|WCG)$' -replace '[\dx@]+(Hz)?$'
        if ($writers.IndexOf($text, [StringComparison]::OrdinalIgnoreCase) -lt 0) { $pattern }
    })
    Assert-That "every text that the observer looks for is still written by a script" ($orphaned.Count -eq 0) ($orphaned -join "; ")

    # --- How it reads logs ------------------------------------------------------------------------------------
    New-Pc
    $names = "StudioDisplayAutoIntegratedRepair-1.log", "StudioDisplayAutoRepairTask.log", "StudioDisplayIntegratedRepair-1.log", "StudioDisplayXdrLinkRefresh-1.log"
    foreach ($name in $names + "StudioDisplayAutoRepairTaskRegistration.log" + "StudioDisplayBrightnessInputTrace-1.log") { Add-LogLine (Join-Path $reportsRoot $name) "line" }
    $read = @(Get-RepairLog | ForEach-Object { $_.Name } | Sort-Object)
    Assert-That "it reads the logs of all repairs and no others" ("$read" -eq "$names") "$read"
    $unknown = @($names | Where-Object { -not $writers.Contains(($_ -replace '1\.log$')) })
    Assert-That "repairs still give their logs these names" ($unknown.Count -eq 0) ($unknown -join ", ")

    $state = New-ObserverState -Now (Get-Date)
    $log = Join-Path $fixture "read.log"
    function Read-Log { (Read-NewLogLine -Path $log) -join "|" }
    [IO.File]::WriteAllText($log, "one`r`ntwo`r`nhal", (New-Object Text.UTF8Encoding $true))
    $read = @(Read-Log; Read-Log)
    [IO.File]::AppendAllText($log, "f 显示器`r`n")
    $read += Read-Log
    Assert-That "each line of a log is read once and only when it is complete" (($read -join " / ") -eq "one|two /  / half 显示器") ($read -join " / ")

    [IO.File]::WriteAllText($log, "new`r`n")
    $read = Read-Log
    Assert-That "a log that a shorter one replaced is read from its start" ($read -eq "new") $read

    $ansi = [Text.Encoding]::Default
    $sample = $ansi.GetString($ansi.GetBytes("é 显示器"))
    [IO.File]::WriteAllText($log, "$sample`r`n", $ansi)
    $state.Offsets.Clear()
    $read = Read-Log
    Assert-That "a line in the code page of the system stays readable" ($read -eq $sample) $read

    # This handle deletes the file when it closes. Until then, Windows opens the file only for programs that share
    # deleting it.
    $state.Offsets.Clear()
    $holder = [IO.FileStream]::new($log, [IO.FileMode]::Open, [IO.FileAccess]::ReadWrite, [IO.FileShare]"ReadWrite, Delete", 4096, [IO.FileOptions]::DeleteOnClose)
    try { $read = Read-Log }
    finally { $holder.Dispose() }
    Assert-That "a log can be read while another program renames or deletes it" ($read -eq $sample -and -not [IO.File]::Exists($log)) "read: $read"
    Assert-That "a missing log is no error" (-not (Read-Log))

    # --- The whole script, started with the tray's own call ---------------------------------------------------
    New-Pc
    $arguments = @(Get-ObserverCall)
    $observer = Join-Path $SourceRoot "Watch-StudioDisplayHotplugAutomation.ps1"
    $known = @((Get-Command $observer).Parameters.Keys | ForEach-Object { "-$_" })
    $unknown = @($arguments | Where-Object { $_ -match '^-[A-Z]' -and $_ -notin $known })
    Assert-That "the observer knows every parameter that the tray passes" ($arguments.Count -gt 0 -and $unknown.Count -eq 0) ($unknown -join ", ")

    # One look is enough here.
    $position = [Array]::IndexOf($arguments, "-DurationMinutes")
    if ($position -ge 0) { $arguments[$position + 1] = "0" } else { $arguments += "-DurationMinutes", "0" }
    function Invoke-Observer {
        $process = Start-StudioDisplayScript -Path $observer -Arguments $arguments
        $started.Add($process)
        if ($process.WaitForExit(60000)) { $process.ExitCode } else { "no end" }
    }

    [void](Invoke-Watch @{ 30 = { $pc.Call = Get-ObserverCall; $pc.Second = Invoke-Observer } })
    Assert-That "the tray starts no observer while one runs, but again after its end" (-not $pc.Call -and (Get-ObserverCall)) "call while one ran: $($pc.Call)"
    $reports = [IO.Directory]::GetFiles($reportsRoot, "*.jsonl").Count
    Assert-That "a second observer ends with exit code 9 and writes no report" ($pc.Second -eq 9 -and $reports -eq 1) "code=$($pc.Second) reports=$reports"

    $stopped = & {
        $ReplaceExisting = $true
        function Get-StudioDisplayPidFileProcess { [pscustomobject]@{ Id = 11 } }
        function Get-StudioDisplayScriptProcess { 11, 12 | ForEach-Object { [pscustomobject]@{ Id = $_ } } }
        $ids = New-Object System.Collections.Generic.List[int]
        function Stop-StudioDisplayProcess { param([object]$Process) $ids.Add($Process.Id); $true }
        Initialize-ObserverSingleton 6>$null
        "$ids"
    }
    Assert-That "-ReplaceExisting ends every other observer" ($stopped -eq "11 12") "ended $stopped"

    New-Pc
    foreach ($example in $examples) { Add-LogLine $sharedLog $example[0]; Add-LogLine $repairLog $example[0] }
    $old = 1..55 | ForEach-Object { Join-Path $reportsRoot ("StudioDisplayPassiveHotplugObserver-20200101-{0:000000}.txt" -f $_) }
    foreach ($path in $old) { [IO.File]::WriteAllText($path, "") }
    $code = Invoke-Observer
    $files = @([IO.Directory]::GetFiles($reportsRoot, "*.json*") | ForEach-Object { [IO.Path]::GetFileName($_) }) -join " "
    $left = @($old | Where-Object { [IO.File]::Exists($_) })
    Assert-That "at its end it leaves the newest 50 reports" ($left.Count -eq 49 -and $left[0] -eq $old[6]) "$($left.Count) old ones are left"
    Assert-That "the observer writes its two reports and removes its pid file" ($code -eq 0 -and $files -match '^StudioDisplayPassiveHotplugObserver-(\d{8}-\d{6})\.jsonl StudioDisplayPassiveHotplugObserver-\1\.summary\.json$' -and -not [IO.File]::Exists($pidPath)) "code=$code files=$files"
    $first = Get-ChildItem -LiteralPath $reportsRoot -Filter *.jsonl | ForEach-Object { [IO.File]::ReadAllLines($_.FullName)[0] } | ConvertFrom-Json
    $report = Get-ChildItem -LiteralPath $reportsRoot -Filter *.summary.json | ForEach-Object { [IO.File]::ReadAllText($_.FullName) } | ConvertFrom-Json
    Assert-That "the tray's reason arrives in the report" ($report.RunLabel -eq "重新连接 & 'XDR'") "$($report.RunLabel)"
    Assert-That "the tray's call lets it end when nothing happens" ($first.Data.QuietSeconds -gt 0) "$($first.Data.QuietSeconds)"
    Assert-That "what the logs said before the start does not count" ($report.LastStage -eq "observer-started") "$($report.LastStage)"
    Assert-That "the report knows the idle time and the devices of this PC" ($report.User.IdleSeconds -ge 0 -and $report.AppleUsb.QueryOk) "$($report.User.IdleSeconds) $($report.AppleUsb.QueryOk)"

    # --- The trace of the brightness keys ---------------------------------------------------------------------
    # The whole script runs here, but on a made-up Windows: its class gets this base class, whose functions take the
    # place of the ones it imports. The imports get names that Windows does not have, so nothing listens to this PC.
    $fakeWindows = @'
public class FakeWindows : NativeWindow
{
    private Delegate hook;
    private byte[] rawInput;
    private readonly List<string> wanted = new List<string>();
    public bool Hooked { get { return hook != null; } }
    public int Swallowed; // keys that the hook kept from the other programs

    protected IntPtr SetWindowsHookEx(int kind, Delegate callback, IntPtr module, uint thread) { hook = callback; return new IntPtr(kind); }
    protected bool UnhookWindowsHookEx(IntPtr id) { hook = null; return true; }
    protected IntPtr CallNextHookEx(IntPtr id, int code, IntPtr message, IntPtr key) { return new IntPtr(7); }

    protected bool RegisterRawInputDevices(Array devices, uint count, uint size)
    {
        foreach (object device in devices)
        {
            Type type = device.GetType();
            wanted.Add(type.GetField("usUsagePage").GetValue(device) + " " + type.GetField("usUsage").GetValue(device) + " " + type.GetField("dwFlags").GetValue(device));
        }
        return true;
    }

    protected uint GetRawInputData(IntPtr handle, uint command, IntPtr data, ref uint size, uint headerSize)
    {
        size = (uint)rawInput.Length;
        if (data == IntPtr.Zero) return 0;
        Marshal.Copy(rawInput, 0, data, rawInput.Length);
        return size;
    }

    protected uint GetRawInputDeviceInfo(IntPtr device, uint command, IntPtr data, ref uint size) { size = 32; return 0; }
    protected uint GetRawInputDeviceInfo(IntPtr device, uint command, StringBuilder name, ref uint size)
    {
        name.Append(new[] { "mouse", "keyboard", "media keys" }[device.ToInt32() - 1]);
        return size;
    }

    protected int HidP_GetUsages(Enum type, ushort page, ushort collection, ushort[] usages, ref uint count, IntPtr device, IntPtr report, uint size)
    {
        usages[0] = (ushort)Marshal.ReadInt16(report);
        count = 1;
        return 0x110000; // HIDP_STATUS_SUCCESS
    }

    // Windows shows a key to the hook and, as raw input, to the windows that want it.
    public void SendKey(ushort key, ushort scanCode, ushort up)
    {
        if (hook != null)
        {
            IntPtr data = Marshal.AllocHGlobal(24);
            Marshal.Copy(new int[] { key, scanCode, 0, 0, 0, 0 }, 0, data, 6); // KBDLLHOOKSTRUCT
            object next = null;
            try { next = hook.DynamicInvoke(0, new IntPtr(0x100 + up), data); }
            catch (System.Reflection.TargetInvocationException) { } // Windows would end the process.
            if (!new IntPtr(7).Equals(next)) Swallowed++;
            Marshal.FreeHGlobal(data);
        }
        SendRawInput(1, scanCode, up, 0, key, (ushort)(0x100 + up), 0, 0, 0); // RAWKEYBOARD
    }

    // The kinds are 0 for a mouse, 1 for a keyboard and 2 for media keys.
    public void SendRawInput(byte kind, params ushort[] data)
    {
        // Usage page, usage and RIDEV_INPUTSINK, without which a window in the background gets nothing.
        if (!wanted.Contains(new[] { "1 2 256", "1 6 256", "12 1 256" }[kind])) return;
        byte[] header = new byte[8 + 2 * IntPtr.Size]; // RAWINPUTHEADER: kind, size, device, wParam
        header[0] = kind;
        header[8] = (byte)(kind + 1);
        rawInput = new byte[header.Length + 2 * data.Length];
        header.CopyTo(rawInput, 0);
        Buffer.BlockCopy(data, 0, rawInput, header.Length, 2 * data.Length);
        Message message = Message.Create(Handle, 0xFF, IntPtr.Zero, IntPtr.Zero); // WM_INPUT
        WndProc(ref message);
    }
}

'@
    $source = [IO.File]::ReadAllText((Join-Path $SourceRoot "Trace-StudioDisplayBrightnessInput.ps1")) -replace '(extern \w+ )(?=\w+\()', '$1Unused'
    $class = "public sealed class StudioDisplayBrightnessInputTraceWindow : "
    $source = $source.Replace("${class}NativeWindow", "$fakeWindows${class}FakeWindows").Replace('[System.Windows.Forms.Application]::Run($form)', '& $User')
    if ($source -match 'extern (?!\w+ Unused)|Application\]::Run') { throw "The trace would listen to this PC." }
    $trace = [scriptblock]::Create($source)
    $traceLog = Join-Path $fixture "trace.log"

    function Invoke-Trace {
        # Runs the trace. What $User does happens while its window would be open. Returns the log without the times.
        param([scriptblock]$User)

        [IO.File]::Delete($traceLog)
        try {
            [void](& $trace -DurationSeconds 45 -LogPath $traceLog 6>$null)
            [IO.File]::ReadAllLines($traceLog) -replace '^\S+ \S+ '
        }
        catch { "$_" }
    }
    function Push-Key {
        param([int]$Key, [int]$ScanCode = 0x1E)
        foreach ($up in 0, 1) { $traceWindow.SendKey($Key, $ScanCode, $up) }
    }
    function Assert-Trace {
        param([string]$Name, [object[]]$Lines, [object[]]$Expected)
        $Expected = @("Trace started. Press the brightness up/down keys now.", "Keyboard hook: True") + $Expected
        $different = Compare-Object $Expected $Lines -SyncWindow 0 | ForEach-Object { "$($_.SideIndicator) $($_.InputObject)" }
        Assert-That $Name (-not $different) ($different -join "; ")
    }

    $hints = [ordered]@{ "0070" = " hint=F1 possible-brightness-down"; "0071" = " hint=F2 possible-brightness-up"; "007D" = " hint=F14 brightness-down"; "007E" = " hint=F15 brightness-up"
        "00AF" = ""; "00B7" = ""; "0097" = ""; "00E8" = ""; "00EA" = ""; "00FF" = "" }
    $lines = Invoke-Trace { foreach ($key in $hints.Keys) { Push-Key ([Convert]::ToInt32($key, 16)) 0x6E } }
    Assert-Trace "F1, F2, F14, F15, media, vendor and unnamed keys are recorded with their codes and their keyboard" $lines @(foreach ($key in $hints.Keys) {
        $code = "VKey=0x$key ScanCode=0x006E$($hints[$key])"
        "HOOK_KEYBOARD DOWN $code Flags=0x0000", "KEYBOARD DOWN $code Flags=0x0000 Message=0x0100 device=keyboard"
        "HOOK_KEYBOARD UP $code Flags=0x0000", "KEYBOARD UP $code Flags=0x0001 Message=0x0101 device=keyboard"
    })

    $lines = Invoke-Trace { $traceWindow.SendRawInput(2, [uint16[]](2, 0, 3, 0, 0x6F, 0x70, 0xE9)) } # RAWHID with three reports of two bytes
    Assert-Trace "so are the signals of media keys" $lines "CONSUMER usage=0x006F hint=brightness-up device=media keys", "CONSUMER usage=0x0070 hint=brightness-down device=media keys", "CONSUMER usage=0x00E9 device=media keys"

    $lines = Invoke-Trace {
        foreach ($buttons in 0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x400, 0x800, 0x40, 0x80, 0x100, 0x200) {
            $traceWindow.SendRawInput(0, [uint16[]](0, 0, $buttons, 120, 0, 0, 640, 0, 480, 0, 0, 0)) # RAWMOUSE
        }
    }
    Assert-Trace "of a mouse only the side buttons are recorded" $lines "MOUSE XButton1 DOWN device=mouse", "MOUSE XButton1 UP device=mouse", "MOUSE XButton2 DOWN device=mouse", "MOUSE XButton2 UP device=mouse"

    $lines = Invoke-Trace {
        $script:window = $traceWindow
        $other = [IO.File]::Open($traceLog, "Open", "Read", "Read")
        try { Push-Key 0x70 } finally { $other.Dispose() }
        Push-Key 0x71
        $script:shown = $textBox.Text
    }
    Assert-That "while another program has the log open, a key still goes on to the other programs and shows in the window" ($window.Swallowed -eq 0 -and
        $shown -match 'HOOK_KEYBOARD DOWN VKey=0x0070 .+\(not in the log: ' -and "$lines" -notmatch 'VKey=0x0070' -and "$lines" -match 'HOOK_KEYBOARD DOWN VKey=0x0071') "swallowed $($window.Swallowed): $shown"

    $null = Invoke-Trace {
        $script:window = $traceWindow
        $list = $textBox
        Set-Variable -Name textBox -Scope 1 -Value ([pscustomobject]@{ IsDisposed = $false })
        try { Push-Key 0x70 } catch { $script:listError = "$_" }
        Set-Variable -Name textBox -Scope 1 -Value $list
    }
    Assert-That "nor is a key held back when the window fails to show it" ($window.Swallowed -eq 0 -and $listError -match 'AppendText') "swallowed $($window.Swallowed): $listError"

    # Every key with a character or a function of its own on some keyboard. 0xE7 carries a whole character as its scan
    # code, 0x92, 0xC1, 0xC2, 0xDF, 0xE2 and 0xF3 write characters on Japanese, Brazilian and European keyboards, and
    # 0xF0 to 0xF5 switch the kind of characters on Japanese ones.
    $normalKeys = @(0x00, 0x08, 0x09, 0x0C, 0x0D) + 0x10..0x39 + 0x41..0x5D + 0x5F..0x6F + 0x72..0x7C + 0x7F..0x87 + 0x90..0x92 +
        0xA0..0xA5 + 0xBA..0xC2 + 0xDB..0xDF + @(0xE2, 0xE5, 0xE7) + 0xF0..0xFE
    $lines = Invoke-Trace {
        foreach ($key in $normalKeys) { Push-Key $key }
        Push-Key 0xFF 0x2A # comes along with the arrow keys
        $script:window = $traceWindow
        $script:shown = $textBox.Text
        $script:explanation = $label.Text
    }
    Assert-Trace "all normal keys together leave one line without a code" $lines "OTHER KEY pressed. Normal keys are not recorded and not mentioned again."
    Assert-That "the window shows the same lines as the log" (($shown -replace '(?m)^\S+ \S+ ').TrimEnd() -eq ($lines -join "`r`n")) $shown
    Assert-That "the window says that normal typing is not recorded" ($explanation -match '只记录亮度键和特殊按键，不记录普通打字|records brightness keys and special keys, no normal typing') $explanation
    Assert-That "every key reaches the other programs too, and in the end nothing listens any more" ($window.Swallowed -eq 0 -and -not $window.Hooked -and $window.Handle -eq [IntPtr]::Zero) "swallowed $($window.Swallowed), hooked $($window.Hooked), handle $($window.Handle)"
}
finally {
    foreach ($process in $started) { if (-not $process.HasExited) { [void](Stop-StudioDisplayProcess -Process $process) } }
    # A virus scanner can hold a new file for a moment.
    for ($try = 0; $try -lt 20 -and [IO.Directory]::Exists($fixture); $try++) {
        Remove-Item -LiteralPath $fixture -Recurse -Force -ErrorAction SilentlyContinue
        if ([IO.Directory]::Exists($fixture)) { Start-Sleep -Milliseconds 100 }
    }
}

Write-Host "$($script:passed) passed, $($script:failed) failed."
if ($script:failed -gt 0) { exit 1 }
exit 0
