[CmdletBinding()]
param([string]$SourceRoot, [ValidateSet("", "Display", "Repair", "Limits", "Loose", "Tray", "Again", "User", "Lit", "Switch", "Asked", "Known", "After", "Ended", "Panel1", "Panel2", "Panel3")][string]$Part)

# Checks when the tray repairs the display by itself, when it waits and when it gives up. The tray's automation, the
# scheduled task and the repair are the project's own code and run side by side; Windows, the XDR and the clock are
# simulated, so hours pass in a moment and nothing on this PC changes. Its parts run at the same time.

$ErrorActionPreference = "Stop"
if (-not $SourceRoot) { $SourceRoot = $PSScriptRoot }
if (-not $Part) {
    $jobs = foreach ($name in "Display", "Repair", "Limits", "Loose", "Tray", "Again", "User", "Lit", "Switch", "Asked", "Known", "After", "Ended", "Panel1", "Panel2", "Panel3") {
        Start-Job -ArgumentList $PSCommandPath, $SourceRoot, $name -ScriptBlock { & $args[0] -SourceRoot $args[1] -Part $args[2] }
    }
    $results = @($jobs | Receive-Job -Wait -AutoRemoveJob)
    $results | Format-Table -Property Name, Ok, Detail -AutoSize -Wrap | Out-String -Width 220 | Write-Output
    $failed = @($results | Where-Object { -not $_.Ok }).Count
    "$($results.Count - $failed) of $($results.Count) checks passed."
    if ($failed) { exit 1 }
    return
}
. (Join-Path $PSScriptRoot "StudioDisplayTestRepair.ps1") -SourceRoot $SourceRoot -Module "StudioDisplayBackground.ps1", "StudioDisplayAutomation.ps1", "StudioDisplayPanelState.ps1", "StudioDisplayPanelData.ps1"

# --- the tray and what it starts
function Write-Host {}
function Write-AppLog { param([string]$Message) $tray.Log.Add("$($pc.Now.ToString('HH:mm:ss')) $Message") }
function Test-StudioDisplayScreenLit { $pc.ScreenLit }
function Test-StudioDisplaySessionLocked { $pc.Locked }
function Test-StudioDisplayDesktopCovered { $pc.DesktopCovered }
function Test-IsAdministrator { $tray.Admin }
function Get-StudioDisplayPidFileProcess { param([string]$Path) }
function Get-Process { param([int]$Id, $ErrorAction) $tray.Processes | Where-Object { $_.Id -eq $Id -and -not $_.HasExited } } # A repair that was ended is gone.
function Test-StudioDisplayRepairTask { param($Task, [string]$ScriptPath) $Task.State -eq "Ready" }
function Stop-StudioDisplayProcessTree { param($Process) $tray.Killed++; $Process.HasExited = $true; $true }

# The task as its COM interface gives it.
function Get-StudioDisplayRepairTask {
    if ($tray.Task -eq "Missing") { return }
    $task = [pscustomobject]@{ State = $tray.Task }
    $task | Add-Member -MemberType ScriptMethod -Name Run -Value {
        if ($tray.Task -notin "Ready", "Old") { throw "The task cannot run." }
        $null = Add-TestEvent -InSeconds 1 -Action { Invoke-TestTask }
    } -PassThru
}

# A lane does its work at once here. Only the user can take a while to answer Windows, and a display 0.3 seconds.
function Test-StudioDisplayLaneFree { param([string]$Name) $true }
function Start-StudioDisplayLaneWork {
    param([string]$Name, [scriptblock]$Script, [hashtable]$Parameter = @{})
    $work = [pscustomobject]@{ Value = $null; Error = $null; Script = $Script; Parameter = $Parameter; ReadyAt = $pc.Now }
    if ($Name -eq "Start") { $work.ReadyAt = $pc.Now.AddSeconds($tray.AnswerAfter); return $work } # Until then nothing has begun.
    if ($Name -in "External", "Internal") { $work.ReadyAt = $pc.Now.AddSeconds(0.3) }
    Complete-TestLaneWork $work
    $work
}
function Complete-TestLaneWork {
    param([object]$Work)
    $script, $parameter = $Work.Script, $Work.Parameter
    $Work.Script = $null
    if ($script) { try { $Work.Value = & $script @parameter } catch { $Work.Error = $_.Exception } }
}
function Receive-StudioDisplayLaneWork { param([object]$Work) if ($pc.Now -ge $Work.ReadyAt) { Complete-TestLaneWork $Work; $Work } }
function Start-StudioDisplayElevatedProcess {
    param([string]$Path, [string[]]$Arguments)
    if (-not $tray.UserAllows) { return @{ Process = $null; Error = ""; Refused = $true } }
    @{ Process = Start-StudioDisplayScript -Path $Path -Arguments $Arguments -Elevated; Error = ""; Refused = $false }
}
# Hours pass in a moment here, so the time of a file does not tell whether it has changed. What is written is counted.
$script:written = @{}
$writeStateFile = ${function:Write-StudioDisplayStateFile}
function Write-StudioDisplayStateFile { param([string]$Path, [object]$State, [int]$Depth = 6) $script:written[$Path]++; & $writeStateFile @PSBoundParameters }
function Get-StudioDisplayFileStamp {
    param([string]$Path)
    if (-not [IO.File]::Exists($Path)) { return -1 }
    if ($Path -like "*.json") { [int]$script:written[$Path] } else { (New-Object IO.FileInfo $Path).Length }
}
# Two parts have the real module for the levels, with stand-ins for what that needs from Windows. The others only need its
# answer whether the backlight can be read.
$realLevels = $Part -in "After", "Ended"
if ($realLevels) {
    . ([scriptblock]::Create((Get-FunctionSource -Path "$SourceRoot\StudioDisplayManager.ps1" -Name "Update-TrayLevels")))
    function Get-StudioDisplayPanelSeconds { ($pc.Now - [DateTime]"2026-01-01").TotalSeconds }
    function Initialize-StudioDisplayLane { param([string]$Name, [string[]]$Load) }
    function Close-StudioDisplayLane { param([string]$Name) }
    function Get-StudioDisplayLaneEventCount { param([string]$Name) 0 }
    function Initialize-StudioDisplayHdrSdrNative {}
    function Test-StudioDisplayLidPresent { $true }
    function Get-InternalPanelHoldPath { "$fixture\none.json" }
    function Invoke-StudioDisplaySdrWhiteOperation { param([scriptblock]$Operation) & $Operation }
    function Get-StudioDisplayHdrSdrBrightness { if ($pc.HdrActive) { [pscustomobject]@{ Percent = 40 } } }
    function Get-StudioDisplayScreenshotHold { param([string]$MonitorPath) }
    foreach ($name in "Register-WmiEvent", "Unregister-Event", "Get-EventSubscriber", "Get-Event") { Set-Item "function:$name" {} }
}
else {
    function Get-StudioDisplayLookBrightness { param([switch]$Fresh) @{ Ok = $pc.BacklightAnswers -and [bool]$(try { Get-StudioDisplayBrightnessPercent } catch { }) } }
}
function Invoke-TestTask {
    # The scheduled task, which does not know the tray.
    $ErrorActionPreference = "Continue" # as in the launcher
    $script:recordProgress = $false
    $script:studioRepairStatus = $null
    $Reason = "test"
    $logPath = "$reportsRoot\StudioDisplayAutoIntegratedRepair-$($pc.Now.ToString('yyyyMMdd-HHmmss')).log"
    if ($tray.Repairs.Count) { $tray.Pauses.Add($(if (($pc.Now - $tray.RepairEndedAt).TotalSeconds -ge 90) { "long" } else { "short" })) }
    $tray.Repairs.Add($pc.Now)
    if ($tray.Waiting) { $waiting = $tray.Waiting; Invoke-WaitingRepair -LogPath $logPath @waiting }
    elseif ($tray.TaskWorks) { $null = Invoke-AutoRepair }
    $tray.RepairEndedAt = $pc.Now
}

function Start-StudioDisplayScript {
    param([string]$Path, [string[]]$Arguments, [switch]$Sta, [switch]$Elevated)

    $name = Split-Path -Leaf $Path
    $process = [pscustomobject]@{ Name = $name; Arguments = $Arguments; HasExited = $false; ExitCode = 0; Id = 100000 + $tray.Processes.Count; StartTime = $pc.Now }
    $process | Add-Member -MemberType ScriptMethod -Name Dispose -Value {}
    $tray.Processes.Add($process)
    $tray.Started.Add("$name $Arguments".TrimEnd())
    $action = switch ($name) {
        "Watch-StudioDisplayHotplugAutomation.ps1" { {} }
        "Register-StudioDisplayAutoRepairTask.ps1" {
            if (-not $tray.UserAllows) { throw "The operation was canceled by the user." }
            { param($process) $tray.Task = "Ready"; $process.HasExited = $true }
        }
        "Repair-StudioDisplayIntegrated.ps1" {
            {
                param($process)
                if ($tray.Waiting) {
                    $waiting = $tray.Waiting
                    Invoke-WaitingRepair -LogPath $process.Arguments[[Array]::IndexOf($process.Arguments, "-LogPath") + 1].Trim('"') @waiting
                    $process.HasExited = $true
                    return
                }
                $script:recordProgress = $false
                $process.ExitCode = Invoke-TestWorker -Arguments $process.Arguments
                $process.HasExited = $true
            }
        }
        "Find-StudioDisplayXdr.ps1" {
            {
                param($process)
                $pc.Mutexes += "StudioDisplayXdrTargetRefresh"
                Step-TestPc -Seconds 8
                Set-TestPcState -Change $tray.AfterSearch
                Step-TestPc -Seconds 2
                $pc.Mutexes = @($pc.Mutexes | Where-Object { $_ -ne "StudioDisplayXdrTargetRefresh" })
                $process.ExitCode = if ($tray.AfterSearch.Count) { 0 } else { 2 }
                $process.HasExited = $true
            }
        }
        default {
            {
                param($process)
                if ($tray.ChildHangs) { return }
                $process.ExitCode = Invoke-TestScript -Path $process.Name -Arguments $process.Arguments
                $process.HasExited = $true
            }
        }
    }
    $null = Add-TestEvent -InSeconds 0.5 -Action $action -Argument $process
    return $process
}

# The switches that the user asks for. Without the display, the simple display mode ends with 4.
$repairTools = ${function:Invoke-TestScript}
function Invoke-TestScript {
    param([string]$Path, [object[]]$Arguments)

    switch (Split-Path -Leaf $Path) {
        "Set-StudioDisplayHdrState.ps1" {
            if ("-StudioDisplayOnly" -notin $Arguments) { break } # by the repair
            Step-TestPc -Seconds 3
            $on = "-Enable" -in $Arguments
            $pc.Actions.Add("HDR $(if ($on) { 'on' } else { 'off' })")
            if ($pc.DesktopCovered -or -not $pc.HdrSupported -or -not $pc.HdrSwitchWorks) { return $(if ($on) { 2 } else { 0 }) }
            $pc.HdrActive = $on
            return 0
        }
        "Repair-StudioDisplayExternalMode.ps1" {
            if ("Extend" -in $Arguments) {
                Step-TestPc -Seconds 4
                if ($pc.DesktopCovered -or -not $pc.ExternalModeWorks -or -not $pc.LidOpen -or -not (Get-StudioDisplayConnectionSnapshot).StudioAvailable) { return 4 }
                $pc.Actions.Add("both lit")
                $pc.Desktop = "Extended"
                Set-TestPcState -Change $pc.AfterExternalMode
                return 0
            }
            if ("-AllowLowResolutionFallback" -in $Arguments) {
                Step-TestPc -Seconds 6
                if (-not (Get-StudioDisplayConnectionSnapshot).StudioAvailable) { return 4 }
                if ($tray.SimpleCode) { return $tray.SimpleCode }
                $pc.Actions.Add("simple mode")
                Set-TestPcState -Change @{ Desktop = "External"; Mode = "2560x1440@60"; HdrActive = $false }
                return 0
            }
        }
    }
    & $repairTools -Path $Path -Arguments $Arguments
}
# How the user starts a repair. It chooses itself what it needs.
function Start-UserRepair { $null = Request-StudioDisplayRepair }

# --- time with a tray
function Start-Tray {
    # Starts the simulated tray, or starts it again. -Skip is the start after an update of the tool, and -GoOn that of a tray
    # that takes the place of one that got stuck.
    param([switch]$Skip, [switch]$GoOn, [switch]$Slept)

    $tray.Run++
    New-StudioDisplayAutomation -Root $fixture -TaskName "Test Task" -SkipStartup:$Skip -TrayBefore $(if ($GoOn) { $PID } else { 0 }) -Slept:$Slept
    if ($realLevels) { Initialize-StudioDisplayPanelData -Root $fixture }
    $tray.NextTick = Add-TestEvent -InSeconds 1 -Action { param($run) Invoke-TestTick -Run $run } -Argument $tray.Run
}
function Invoke-TestTick {
    param([int]$Run)

    if ($Run -ne $tray.Run) { return } # an earlier tray
    $ErrorActionPreference = "Stop"
    try { Invoke-StudioDisplayAutomation }
    catch { $tray.Errors.Add("$($_.Exception.Message) $($_.ScriptStackTrace)") }
    if ($automation.Notice) {
        # The one before the screen goes black is counted on its own.
        if ($automation.Notice -eq "AutoStart") { $tray.Announced++ } else { $tray.Notices.Add($automation.Notice) }
        $automation.Notice = ""
    }
    if ($tray.AfterTick) { & $tray.AfterTick }
    # The tray takes a step every second. Where nothing has happened for a minute, a step every ten seconds is enough
    # and makes the test quick.
    if ($automation.Decision -ne $tray.Decision -or $automation.Launch -or $automation.Child) { $tray.QuietAt = $pc.Now.AddSeconds(60) }
    $tray.Decision = $automation.Decision
    $seconds = if ($pc.Now -lt $tray.QuietAt) { 1 } else { 10 }
    $tray.NextTick = Add-TestEvent -InSeconds $seconds -Action { param($run) Invoke-TestTick -Run $run } -Argument $Run
}
function Wait-Tray {
    param([double]$Seconds, [double]$Minutes, [double]$Hours)

    $tray.QuietAt = $pc.Now.AddSeconds(60)
    if ($tray.NextTick -and $tray.NextTick.At -gt $pc.Now.AddSeconds(1)) { $tray.NextTick.At = $pc.Now.AddSeconds(1) }
    Step-TestPc -Seconds ($Seconds + 60 * $Minutes + 3600 * $Hours)
}
function Wait-TrayFor {
    # Lets the time pass until something has happened.
    param([scriptblock]$Happened)
    foreach ($second in 1..3600) {
        if (& $Happened) { return }
        Wait-Tray -Seconds 1
    }
    throw "Within an hour this has not happened: $Happened"
}
function Wait-RepairEnd {
    # Lets something happen in the second in which the tray notices the end of a repair, before it looks at the display.
    param([scriptblock]$Then)
    $tray.AtEnd = $Then
    $tray.AfterTick = { if ($automation.RepairEndedAt -ne [DateTime]::MinValue -and $tray.AtEnd) { & $tray.AtEnd; $tray.AtEnd = $null } }
    Wait-TrayFor { -not $tray.AtEnd }
    $tray.AfterTick = $null
}
function Suspend-Pc {
    # The PC sleeps, and with it the tray and everything else.
    param([double]$Hours = 8)
    $pc.Now = $pc.Now.AddHours($Hours)
    foreach ($planned in $pc.Events) { $planned.At = $planned.At.AddHours($Hours) }
}
function Start-TrayCase {
    param([hashtable]$With = @{}, [switch]$NoTray, [hashtable]$Settings = @{ LitDisplays = "One" })

    $answers = -not $With.ContainsKey("BacklightAnswers") -or $With.BacklightAnswers
    $With = $With.Clone()
    $With.Remove("BacklightAnswers")
    Start-Case -With $With
    $pc.BacklightAnswers = $answers
    foreach ($name in "Register-StudioDisplayAutoRepairTask.ps1", "Find-StudioDisplayXdr.ps1") { [IO.File]::WriteAllText("$fixture\$name", "") }
    if ($Settings.Count) { $null = Set-StudioDisplaySettings -Root $fixture -Change $Settings }
    $script:tray = @{
        Run = 0; NextTick = $null; QuietAt = [DateTime]::MinValue; Decision = ""; Task = "Ready"; TaskWorks = $true; UserAllows = $true; ChildHangs = $false; Killed = 0
        Admin = $false; AnswerAfter = 2; AfterSearch = @{}; SimpleCode = 0; Announced = 0; Seen = New-Object System.Collections.Generic.List[string]; Waiting = $null; Stopped = ""; AfterTick = $null; AtEnd = $null; Second = ""
        Log = New-Object System.Collections.Generic.List[string]
        Errors = New-Object System.Collections.Generic.List[string]
        Notices = New-Object System.Collections.Generic.List[string]
        Started = New-Object System.Collections.Generic.List[string]
        Processes = New-Object System.Collections.Generic.List[object]
        Repairs = New-Object System.Collections.Generic.List[DateTime]
        Pauses = New-Object System.Collections.Generic.List[string]
    }
    if (-not $NoTray) { Start-Tray }
}
function Disconnect-Xdr { param([double]$Seconds = 10, [hashtable]$Then = @{}) $pc.Plugged = $false; Wait-Tray -Seconds $Seconds; Set-TestPcState -Change (@{ Plugged = $true } + $Then) }
function Clear-Seen { foreach ($name in "Log", "Notices", "Started", "Repairs", "Pauses") { $tray[$name].Clear() }; $pc.Actions.Clear() }

# Compares what was seen since the start of the case, or since Clear-Seen. Stages are the tray's decisions in their order.
function Assert-Tray {
    param([string]$Name, [hashtable]$Expected)

    $stages = @($tray.Log | ForEach-Object { if ($_ -match 'Pipeline decision for .*: stage=(\w+) action=(\w+) ') { $Matches[1] } })
    $decision = Read-StudioDisplayStateFile -Path "$fixture\StudioDisplayHotplugPipelineDecision.json"
    $shown = Get-StudioDisplayRepairProgress -InstallRoot $fixture
    $actual = @{
        Stages = $stages -join ", "
        Stage = "$($decision.Stage) $($decision.Action)"
        Shown = "$($shown.Status) $($shown.Percent)"
        Repairs = $tray.Repairs.Count
        Actions = $pc.Actions -join ", "
        Notices = $tray.Notices -join ", "
        Children = @($tray.Started | Where-Object { $_ -notlike "Watch-*" } | ForEach-Object { ($_ -split " ")[0] }) -join ", "
        Observers = @($tray.Started -like "Watch-*").Count
        Reason = $decision.Reason
        Hdr = $pc.HdrActive; Mode = $pc.Mode; Desktop = $pc.Desktop
        Request = [bool](Get-StudioDisplayNativeHdrRequest -Root $fixture)
        Killed = $tray.Killed
        Errors = $tray.Errors -join " | "
        Pauses = $tray.Pauses -join ", " # between two repairs: long is 90 seconds or more
        Failure = [IO.File]::Exists("$fixture\StudioDisplayLastFailureState.json")
        Announced = $tray.Announced
        Accepted = $automation.Settings.Accepted; HdrOff = $automation.Settings.HdrOffByUser; Failed = $automation.Settings.FailedRepairs
        Tried = "$(if ($automation.Settings.TriedReplug) { 'replug' }) $(if ($automation.Settings.TriedReboot) { 'reboot' })".Trim()
        Trouble = $automation.Settings.TroubleSince -ne [DateTime]::MinValue
        Asked = @(foreach ($kind in "Repair", "Stop", "Hdr", "Layout", "Scan", "Permission", "Look") { $request = $automation.Requests[$kind]; if ($request) { "$kind $($request.State)" } }) -join ", "
    }
    if (-not $Expected.ContainsKey("Errors")) { $Expected.Errors = "" }
    Assert-Value -Name $Name -Expected $Expected -Actual $actual
}

# --- the display works, or a small switch is enough
function Test-Display {
    Start-TrayCase
    Wait-Tray -Seconds 60
    Assert-Tray "A display that works is confirmed and left alone" @{ Stages = "Checking, Healthy"; Actions = ""; Repairs = 0; Notices = ""; Observers = 1; Shown = "Succeeded 100" }

    $look = ${function:Get-StudioDisplayRuntimeState}
    function Get-StudioDisplayRuntimeState { param([switch]$SkipBrightness) $tray.Looks++; & $look -SkipBrightness }
    $looks = foreach ($hdr in $true, $false) { # As it was, then switched off by the user.
        $pc.HdrActive = $hdr
        Wait-Tray -Minutes 1
        $tray.Looks = 0
        Wait-Tray -Minutes 10
        $tray.Looks
    }
    Assert-Value "While there is nothing to do, it looks at the display about every 45 seconds" @{ Wrong = "" } @{ Wrong = "$($looks | Where-Object { $_ -notin 10..15 })" }

    Start-TrayCase -With @{ HdrActive = $false }
    Wait-Tray -Seconds 60
    Assert-Tray "HDR that is only switched off after the start is switched on" @{ Stages = "Checking, SwitchingHdrOn, Healthy"; Actions = "HDR on"; Repairs = 0 }

    Start-TrayCase -With @{ HdrActive = $false; HdrSwitchWorks = $false }
    Wait-Tray -Minutes 20
    Assert-Tray "HDR that Windows refuses is requested four times, not repaired" @{ Stages = "Checking, SwitchingHdrOn, HdrSwitchFailed"; Actions = "HDR on, HDR on, HDR on, HDR on"; Repairs = 0; Shown = "Failed 56" }

    foreach ($late in @{ Name = "HDR support"; Change = $hdrClosed; Then = @{ HdrSupported = $true; HdrActive = $true }; After = 12 },
        @{ Name = "5K60 mode"; Change = @{ FiveK60Listed = $false }; Then = @{ FiveK60Listed = $true }; After = 27 }) {
        Start-TrayCase
        Wait-Tray -Seconds 10
        Clear-Seen
        Disconnect-Xdr -Then $late.Change
        $null = Add-TestEvent -InSeconds $late.After -Action { param($Change) Set-TestPcState -Change $Change } -Argument $late.Then
        Wait-Tray -Minutes 3
        Assert-Tray "A late $($late.Name) after a new connection starts no repair" @{ Stages = "NotConnected, Checking, Settling, Healthy"; Repairs = 0; Actions = ""; Reason = "automatic Thunderbolt hot-plug restore" }
    }

    foreach ($unknown in "ModeKnown", "ColorKnown") {
        Start-TrayCase -With (@{ $unknown = $false } + $hdrClosed)
        Wait-Tray -Minutes 10
        Assert-Tray "Without an answer from Windows ($unknown) the tray waits" @{ Stages = "Checking, StateUnknown"; Repairs = 0; Actions = "" }
    }
    Start-TrayCase
    Wait-Tray -Seconds 60
    $pc.ColorKnown = $false
    Wait-Tray -Seconds 60
    $pc.ColorKnown = $true
    Wait-Tray -Seconds 60
    Assert-Tray "One missing answer changes nothing" @{ Stages = "Checking, Healthy"; Repairs = 0; Actions = "" }

    Start-TrayCase
    Wait-Tray -Seconds 60
    $pc.HdrActive = $false
    Wait-Tray -Minutes 10
    Assert-Tray "HDR that the user switches off stays off" @{ Stages = "Checking, Healthy, HdrOff"; Actions = ""; Shown = "Idle 56"; HdrOff = $true; Trouble = $false }
    $pc.HdrActive = $true
    $pc.Mode = "3840x2160@60"
    Wait-Tray -Minutes 10
    Assert-Tray "Another resolution that the user chooses stays" @{ Accepted = "Mode"; HdrOff = $false; Stages = "Checking, Healthy, HdrOff, ModeChanged"; Actions = ""; Repairs = 0; Mode = "3840x2160@60" }

    Start-TrayCase
    Disconnect-Xdr -Then $hdrClosed
    Wait-Tray -Minutes 40
    Clear-Seen
    $pc.Mode = "3840x2160@60"
    Wait-Tray -Hours 2
    Assert-Tray "It stays also while HDR is missing" @{ Stages = "ModeChanged"; Actions = ""; Repairs = 0; Mode = "3840x2160@60" }
    $pc.Mode = "5120x2880@60"
    Wait-Tray -Minutes 2
    Assert-Tray "Afterwards the missing HDR is reported again" @{ Stage = "HdrClosed Stop"; Repairs = 0 }
    Clear-Seen
    Set-TestPcState -Change @{ FiveK60Listed = $false; Mode = "3840x2160@60" }
    Wait-Tray -Minutes 5
    Assert-Tray "5K60 that Windows no longer offers is repaired" @{ Repairs = 1 }

    Start-TrayCase -With @{ BrightnessReadable = $false }
    Wait-Tray -Minutes 10
    Assert-Tray "Unreadable brightness alone is not worth a black screen" @{ Stages = "Checking, Settling, BrightnessUnreadable, BrightnessUnreadable"; Actions = ""; Repairs = 0; Shown = "Waiting 90" }
    $pc.BrightnessReadable = $true
    Wait-Tray -Minutes 1
    Assert-Tray "It is noticed when the brightness works again" @{ Stage = "Healthy Complete"; Actions = "" }

    # --- the desktop
    Start-TrayCase -With @{ LidOpen = $true; Desktop = "Extended" }
    Wait-Tray -Seconds 60
    Assert-Tray "An extended desktop is moved to the XDR alone" @{ Stages = "Checking, SwitchingLayout, Healthy"; Actions = "external desktop"; Desktop = "External" }
    foreach ($time in 1..5) {
        $pc.Desktop = "Extended"
        Wait-Tray -Seconds 20
    }
    Assert-Tray "If it is extended again and again, the tray gives in after four switches" @{ Desktop = "Extended"; Stage = "LayoutSwitchFailed Stop"; Shown = "Waiting 10" }
    Wait-Tray -Minutes 5
    Disconnect-Xdr
    Wait-Tray -Seconds 40
    Assert-Tray "A new connection allows it again" @{ Desktop = "External"; Stage = "Healthy Complete"; Repairs = 0 }

    Start-TrayCase -With @{ LidOpen = $true; Desktop = "Extended"; ExternalModeWorks = $false }
    Wait-Tray -Minutes 10
    Assert-Tray "A switch that fails is tried four times" @{ Stages = "Checking, SwitchingLayout, LayoutSwitchFailed"; Repairs = 0; Children = "Repair-StudioDisplayExternalMode.ps1, Repair-StudioDisplayExternalMode.ps1, Repair-StudioDisplayExternalMode.ps1, Repair-StudioDisplayExternalMode.ps1" }

    Start-TrayCase -With @{ LidOpen = $true; Desktop = "Extended" }
    $tray.ChildHangs = $true
    Wait-Tray -Seconds 30
    $tray.ChildHangs = $false
    Wait-Tray -Seconds 60
    Assert-Tray "A switch that hangs is ended and tried again" @{ Killed = 1; Desktop = "External"; Stage = "Healthy Complete" }

    Start-TrayCase -With (@{ OtherExternal = $true } + $hdrClosed)
    Wait-Tray -Minutes 5
    Assert-Tray "With a second external display nothing is changed" @{ Stages = "Checking, SeveralDisplays"; Actions = ""; Repairs = 0 }

    Start-TrayCase -With (@{ OtherDark = $true } + $hdrClosed)
    Wait-Tray -Minutes 30
    Assert-Tray "Nor is anything rebuilt for HDR if the second one is dark" @{ Stages = "Checking, Settling, SeveralDisplays"; Actions = ""; Repairs = 0; Request = $true }
    $pc.OtherDark = $false
    Wait-Tray -Minutes 5
    Assert-Tray "That happens when the second one is gone" @{ Stage = "HdrClosed Stop"; Repairs = 1 }

    Start-TrayCase -With @{ LayoutKnown = $false }
    Wait-Tray -Seconds 30
    Assert-Tray "Without a readable layout the tray waits" @{ Stages = "LayoutUnknown"; Actions = ""; Repairs = 0 }
}

# --- repairs and their results
function Test-Repair {
    # --- HDR
    Start-TrayCase -With @{ AfterRouterRestart = @($native) }
    Wait-Tray -Seconds 30
    Clear-Seen
    Disconnect-Xdr -Then $hdrClosed
    Wait-Tray -Minutes 3
    Assert-Tray "HDR that is missing after a new connection comes back with one repair" @{
        Stages = "NotConnected, Checking, Settling, RepairingHdr, Healthy"; Repairs = 1; Hdr = $true; Notices = "Healthy"; Request = $false; Observers = 2
    }
    Wait-Tray -Minutes 30
    Assert-Tray "The end of the repair is not taken for a new connection" @{ Repairs = 1; Stage = "Healthy Complete"; Observers = 2 }

    Start-TrayCase -With $hdrClosed
    Wait-TrayFor { $automation.Stage -eq "HdrClosed" }
    Set-TestPcState -Change @{ HdrSupported = $true; HdrActive = $true }
    Wait-Tray -Seconds 10
    Assert-Tray "HDR that comes back soon after a failed repair is noticed within seconds" @{ Stage = "Healthy Complete" }

    Start-TrayCase
    Wait-Tray -Seconds 30
    Disconnect-Xdr -Then $hdrClosed
    Wait-Tray -Hours 2
    Assert-Tray "HDR that does not come back is tried once and then left alone" @{ Repairs = 1; Stage = "HdrClosed Stop"; Notices = "HdrClosed"; Shown = "Waiting 56"; Request = $false }
    $look = ${function:Get-StudioDisplayRuntimeState}
    function Get-StudioDisplayRuntimeState { param([switch]$SkipBrightness) $tray.Looks++; & $look -SkipBrightness }
    $tray.Looks = 0
    Wait-Tray -Minutes 10
    Assert-Value "While it can only wait, it looks at the display about every 45 seconds" @{ Looks = $true } @{ Looks = $tray.Looks -in 10..15 }
    $pc.LidOpen = $true
    Wait-Tray -Minutes 10
    Assert-Tray "When the lid is opened, the round that needs the built-in panel is made up for" @{ Repairs = 2; Stage = "HdrClosed Stop"; Notices = "HdrClosed, HdrClosed" }
    Wait-Tray -Minutes 30
    Assert-Tray "That happens once" @{ Repairs = 2; Failure = $true }
    Set-TestPcState -Change @{ HdrSupported = $true; HdrActive = $true }
    Wait-Tray -Seconds 50
    Assert-Tray "HDR that comes back by itself is noticed" @{ Stage = "Healthy Complete"; Notices = "HdrClosed, HdrClosed"; Failure = $false }

    foreach ($fault in @{ Name = "HDR"; Change = $hdrClosed; Then = $native }, @{ Name = "5K60"; Change = $noFiveK; Then = $native + @{ FiveK60Listed = $true } }) {
        foreach ($seconds in 5, 40) {
            Start-TrayCase -With $fault.Change
            Wait-TrayFor { $tray.Notices.Count }
            Wait-Tray -Seconds $seconds
            $pc.AfterRouterRestart = @($fault.Then)
            Disconnect-Xdr -Seconds 6
            Wait-Tray -Minutes 5
            Assert-Tray "Whoever plugs the cable in again $seconds seconds after a repair without $($fault.Name) gets a new one" @{ Repairs = 2; Stage = "Healthy Complete"; Mode = "5120x2880@60"; Hdr = $true }
        }
    }

    Start-TrayCase -With $hdrClosed
    Wait-RepairEnd -Then { $pc.Link = $false }
    Wait-Tray -Seconds 40
    $pc.Link = $true
    Wait-Tray -Minutes 10
    Assert-Tray "A display that is back within a minute after the repair does not count as connected again" @{ Repairs = 1; Stage = "HdrClosed Stop" }
    Start-TrayCase -With $hdrClosed
    Wait-Tray -Minutes 5
    foreach ($night in 1..4) {
        Suspend-Pc
        Wait-Tray -Minutes 5
    }
    Assert-Tray "If it stays away, waking the PC allows one more try, not one every day" @{ Repairs = 2; Stage = "HdrClosed Stop"; Reason = "automatic display restore after power resume" }

    # --- 5K60
    Start-TrayCase -With $noFiveK
    Wait-Tray -Hours 2
    Assert-Tray "Without any 5K mode one repair is tried" @{ Repairs = 1; Stage = "VideoFailed Stop"; Notices = "VideoFailed"; Shown = "Failed 30" }

    Start-TrayCase -With @{ FiveK60Listed = $false; FiveK60Accepted = $false }
    Wait-Tray -Hours 2
    Assert-Tray "A display that shows 5K without listing 5K60 gets three repairs with pauses" @{ Repairs = 3; Stage = "VideoFailed Stop"; Notices = "VideoFailed"; Pauses = "long, long" }

    Start-TrayCase -With (@{ AfterRouterRestart = @(@{ FiveK60Listed = $true }, $native) } + $noFiveK)
    Wait-Tray -Minutes 10
    Assert-Tray "After 5K60, HDR is rebuilt in a second repair" @{ Repairs = 2; Pauses = "short"; Hdr = $true; Mode = "5120x2880@60"; Stage = "Healthy Complete"; Notices = "Healthy" }

    Start-TrayCase
    Wait-Tray -Seconds 30
    Disconnect-Xdr -Then @{ Mode = "3840x2160@60" }
    Wait-Tray -Minutes 3
    Assert-Tray "Another resolution after a new connection is put right" @{ Repairs = 1; Mode = "5120x2880@60"; Stage = "Healthy Complete" }

    Start-TrayCase -With $hdrClosed
    Wait-RepairEnd -Then { $pc.Mode = "3840x2160@60" }
    Wait-Tray -Minutes 5
    Assert-Tray "So is one that follows a repair" @{ Repairs = 2; Mode = "5120x2880@60"; Stage = "HdrClosed Stop" }

    # --- the simple mode that the progress window of the command line can switch on
    Start-TrayCase -With $noFiveK
    $null = Add-TestEvent -InSeconds 40 -Action { $null = Set-StudioDisplaySettings -Root $fixture -Change @{ Accepted = "Fallback"; AcceptedAt = $pc.Now } }
    $tray.TaskWorks = $false
    Wait-Tray -Hours 1
    Assert-Tray "A simple mode that another program has switched on for the user is left alone" @{ Repairs = 1; Stage = "ModeChanged None"; Notices = ""; Accepted = "Fallback" }
    $tray.TaskWorks = $true
    $pc.AfterRouterRestart = @($native + @{ FiveK60Listed = $true })
    Disconnect-Xdr
    Wait-Tray -Minutes 5
    Assert-Tray "A new connection ends it" @{ Repairs = 2; Hdr = $true; Accepted = ""; Trouble = $false }

    $simple = "$fixture\StudioDisplayFastVisibleFallbackState.json"
    foreach ($case in @{ Status = "Completed"; Accepted = "Fallback" }, @{ Status = "Failed"; Accepted = "" }) {
        Start-TrayCase -NoTray -With $noFiveK
        Write-StudioDisplayStateFile -Path $simple -State @{ Status = $case.Status; UpdatedAt = $pc.Now.ToString("o") }
        Start-Tray
        Assert-Value "What an earlier version has noted about it is taken over ($($case.Status))" @{ Accepted = $case.Accepted; Left = $false } @{ Accepted = $automation.Settings.Accepted; Left = [IO.File]::Exists($simple) }
    }
}

# --- how often a repair is tried at most
function Test-Limits {
    foreach ($fault in @{ Repairs = 3; Change = $hdrClosed }, @{ Repairs = 2; Change = $noFiveK }, @{ Repairs = 4; Change = @{ FiveK60Listed = $false; FiveK60Accepted = $false } }) {
        Start-TrayCase -With (@{ LinkSeconds = 300 } + $fault.Change)
        Wait-Tray -Hours 3
        Assert-Tray "A display that needs minutes after every repair is not repaired without end ($($fault.Repairs))" @{ Repairs = $fault.Repairs }
    }
    Start-TrayCase -With (@{ LinkSeconds = 300 } + $hdrClosed)
    Wait-Tray -Hours 2
    Disconnect-Xdr -Then ($hdrClosed + @{ LinkSeconds = 2 })
    Wait-Tray -Minutes 10
    Assert-Tray "After an ordinary connection, the late ones are counted from the beginning" @{ Repairs = 4; Stage = "HdrClosed Stop" }
    Start-TrayCase -With (@{ AfterRouterRestart = @(@{ NoPicture = $true }) } + $hdrClosed)
    foreach ($time in 1..3) {
        Wait-Tray -Minutes 10
        Disconnect-Xdr -Then @{ NoPicture = $false }
    }
    Wait-Tray -Minutes 10
    Assert-Tray "A picture that comes back after a rebuild only by plugging in again is not taken away without end" @{ Repairs = 3; Stage = "HdrClosed Stop" }
}

# --- a loose cable
function Test-Loose {
    foreach ($fault in @{ Repairs = 3; Change = $hdrClosed; In = 60; Away = 40 }, @{ Repairs = 2; Change = $noFiveK; In = 80; Away = 15 }) {
        Start-TrayCase -With $fault.Change
        foreach ($time in 1..6) {
            $ended = $tray.RepairEndedAt
            for ($second = 0; $second -lt 1200 -and $tray.RepairEndedAt -eq $ended; $second++) { Wait-Tray -Seconds 1 }
            if ($tray.RepairEndedAt -eq $ended) { break }
            Wait-Tray -Seconds $fault.In
            Disconnect-Xdr -Seconds $fault.Away -Then $fault.Change
        }
        Assert-Tray "A loose plug that drops out $($fault.In) seconds after every repair does not lead to repairs without end" @{ Repairs = $fault.Repairs }
    }

    Start-TrayCase
    Wait-Tray -Seconds 30
    foreach ($time in 1..9) {
        Disconnect-Xdr -Seconds 70 -Then ($hdrClosed + @{ LinkSeconds = 2 })
        Wait-Tray -Minutes 5
    }
    Assert-Tray "A loose cable does not start repairs without end" @{ Repairs = 8; Stage = "RepairLimit Stop" }

    Start-TrayCase -With $noFiveK
    $tray.TaskWorks = $false
    Wait-Tray -Hours 1
    Assert-Tray "A repair that did nothing does not count, but eight in an hour are the limit" @{ Repairs = 8; Stage = "RepairLimit Stop"; Notices = ""; Actions = "" }

    Start-TrayCase -With $noFiveK
    Wait-TrayFor { $automation.Stage -eq "RepairingVideo" }
    $pc.ModeKnown = $false
    Wait-Tray -Seconds 40
    $pc.ModeKnown = $true
    Wait-Tray -Minutes 15
    Assert-Tray "Nor does one that Windows gave no answer about the display" @{ Repairs = 2; Stage = "VideoFailed Stop" }

    Start-TrayCase -With (@{ LidOpen = $true } + $hdrClosed)
    Wait-TrayFor { $automation.Stage -eq "HdrClosed" }
    Clear-Seen
    foreach ($comesBack in $true, $false) {
        Set-TestPcState -Change ($noFiveK + @{ Adapter = "00000000:00017$(if ($comesBack) { 'A' } else { 'B' })00" })
        for ($second = 0; $second -lt 60 -and -not $automation.Launch; $second++) { Wait-Tray -Seconds 1 }
        if ($comesBack) { Set-TestPcState -Change @{ FiveK60Listed = $true; Mode = "5120x2880@60" } }
        Wait-Tray -Minutes 5
    }
    Assert-Tray "Nor does one of 5K60 that found it working again, while HDR is still missing" @{ Repairs = 2; Stage = "VideoFailed Stop" }

    Start-TrayCase -With (@{ RepairCrash = $true } + $hdrClosed)
    Wait-Tray -Hours 1
    Assert-Tray "A repair that ends with an error is not repeated" @{ Repairs = 1; Stage = "HdrClosed None"; Request = $false; Failed = 1 }

    $write = ${function:Write-StudioDisplayStateFile}
    function Write-StudioDisplayStateFile {
        param([string]$Path, [object]$State)
        if ($Path -like "*RepairRun.json") { throw "There is not enough space on the disk." }
        & $write @PSBoundParameters
    }
    Start-TrayCase -With $noFiveK
    Wait-Tray -Hours 1
    Assert-Tray "One whose record cannot be written counts as well" @{ Repairs = 1; Stage = "VideoFailed Stop" }
}

# --- sleep, the scheduled task, the user and the tray itself
function Test-Tray {
    # --- the PC sleeps, the screen is off
    Start-TrayCase
    Wait-Tray -Seconds 30
    Clear-Seen
    $pc.ScreenLit = $false
    Suspend-Pc
    Set-TestPcState -Change (@{ AfterRouterRestart = @($native) } + $hdrClosed)
    Wait-Tray -Hours 2
    Assert-Tray "While the screen is off nothing is repaired" @{ Stages = ""; Repairs = 0; Actions = "" }
    $pc.ScreenLit = $true
    Wait-Tray -Minutes 3
    Assert-Tray "It is repaired when the screen is lit again" @{ Stages = "Checking, Settling, RepairingHdr, Healthy"; Repairs = 1; Hdr = $true; Reason = "automatic display restore after power resume" }

    Start-TrayCase
    Wait-Tray -Seconds 30
    Disconnect-Xdr -Then @{ FiveK60Listed = $false }
    Wait-TrayFor { $automation.Stage -eq "Settling" }
    $pc.ScreenLit = $false
    Wait-Tray -Minutes 10
    $pc.ScreenLit = $true
    $null = Add-TestEvent -InSeconds 10 -Action { Set-TestPcState -Change @{ FiveK60Listed = $true } }
    Wait-Tray -Minutes 3
    Assert-Tray "Windows gets its time to settle again after the screen was off" @{ Repairs = 0; Actions = ""; Stage = "Healthy Complete" }

    # --- the PIN page or a UAC prompt is open, and Windows refuses every change of the display
    foreach ($case in @{ Name = "The layout"; With = @{ LidOpen = $true; Desktop = "Extended" }; Repairs = 0; Seconds = 15 },
        @{ Name = "HDR"; With = @{ HdrActive = $false }; Repairs = 0; Seconds = 15 },
        @{ Name = "The 5K mode"; With = @{ Mode = "3840x2160@60" }; Repairs = 1; Seconds = 60 },
        @{ Name = "The rebuild"; With = @{ AfterRouterRestart = @($native) } + $hdrClosed; Repairs = 1; Seconds = 150 }) {
        Start-TrayCase -With ($case.With + @{ DesktopCovered = $true })
        Wait-Tray -Minutes 13
        Assert-Tray "$($case.Name) waits while the PIN page is open" @{ Actions = ""; Children = ""; Repairs = 0; Notices = "" }
        $pc.DesktopCovered = $false
        Wait-Tray -Seconds $case.Seconds
        Assert-Tray "$($case.Name) is put right soon after the user has signed in" @{ Stage = "Healthy Complete"; Desktop = "External"; Hdr = $true; Mode = "5120x2880@60"; Repairs = $case.Repairs }
    }

    # --- the session is locked, but only the lock screen is shown
    Start-TrayCase -With @{ Locked = $true; LidOpen = $true; Desktop = "Extended"; HdrActive = $false }
    Wait-Tray -Seconds 30
    Assert-Tray "Behind the lock screen, the display is put right without waiting for the user" @{ Stage = "Healthy Complete"; Desktop = "External"; Hdr = $true }
    Start-TrayCase -With (@{ Locked = $true; AfterRouterRestart = @($native) } + $hdrClosed)
    $tray.Task = "Missing"
    Wait-Tray -Minutes 13
    $pc.Locked = $false
    Wait-Tray -Minutes 7
    Assert-Tray "Windows never asks for the permission by itself" @{ Children = ""; Repairs = 0; Stage = "TaskUnavailable Stop"; Notices = "" }
    Start-TrayCase -With (@{ AfterRouterRestart = @($native) } + $hdrClosed)
    $tray.Task = "Old"
    Wait-Tray -Minutes 13
    Assert-Tray "Whoever has refused the permission at an update gets no repair by the task of the earlier version" @{ Repairs = 0; Announced = 0; Stage = "TaskUnavailable Stop" }
    Start-TrayCase -With $hdrClosed
    Wait-Tray -Minutes 5
    Suspend-Pc
    Wait-Tray -Minutes 5
    Clear-Seen
    Suspend-Pc
    $pc.Plugged = $false
    $null = Add-TestEvent -InSeconds 8 -Action { $pc.Plugged = $true }
    Wait-Tray -Minutes 5
    Assert-Tray "A display that needs a moment after waking does not count as unplugged" @{ Repairs = 0; Stage = "HdrClosed Stop" }

    Start-TrayCase
    Wait-Tray -Seconds 30
    Clear-Seen
    $pc.Now = $pc.Now.AddHours(-1)
    foreach ($planned in $pc.Events) { $planned.At = $planned.At.AddHours(-1) }
    $pc.HdrActive = $false
    Wait-Tray -Seconds 60
    Assert-Tray "A clock that is set back does not stop the checks" @{ Stage = "Healthy Complete"; Hdr = $true }

    Start-TrayCase -With @{ LidOpen = $true; Desktop = "Extended" }
    $tray.ChildHangs = $true
    Wait-TrayFor { $automation.Child }
    $pc.Now = $pc.Now.AddHours(-3)
    foreach ($planned in $pc.Events) { $planned.At = $planned.At.AddHours(-3) }
    Wait-Tray -Seconds 40
    $tray.ChildHangs = $false
    Wait-Tray -Seconds 60
    Assert-Tray "Nor does it keep a step waiting that hangs" @{ Killed = 1; Desktop = "External"; Stage = "Healthy Complete" }
    Start-TrayCase -With $hdrClosed
    $tray.TaskWorks = $false
    Wait-TrayFor { $automation.Launch }
    $pc.Now = $pc.Now.AddHours(-3)
    foreach ($planned in $pc.Events) { $planned.At = $planned.At.AddHours(-3) }
    Wait-Tray -Seconds 3
    $tray.TaskWorks = $true
    Wait-Tray -Minutes 10
    Assert-Tray "Nor a repair that Windows did not start" @{ Repairs = 2; Stage = "HdrClosed Stop" }

    # --- unplugged at a bad moment
    Start-TrayCase -With (@{ AfterRouterRestart = @($native) } + $hdrClosed)
    $null = Add-TestEvent -InSeconds 24 -Action { $pc.Plugged = $false }
    Wait-Tray -Minutes 5
    Assert-Tray "Unplugged during a repair" @{ Repairs = 1; Stage = "NotConnected None"; Hdr = $false; Shown = "Idle 0" }
    $pc.Plugged = $true
    Wait-Tray -Minutes 5
    Assert-Tray "The repair is made up for when the display is back" @{ Repairs = 2; Stage = "Healthy Complete"; Hdr = $true }
    Start-TrayCase -With $hdrClosed
    foreach ($day in 1..4) {
        $null = Add-TestEvent -InSeconds 24 -Action { $pc.Plugged = $false }
        Wait-Tray -Minutes 5
        Suspend-Pc
        Wait-Tray -Minutes 2
        Set-TestPcState -Change (@{ Plugged = $true } + $hdrClosed)
    }
    Wait-Tray -Minutes 5
    Assert-Tray "That also holds day after day if the PC sleeps in between" @{ Repairs = 5; Stage = "HdrClosed Stop" }

    # --- repairs that stop the automatic part
    Start-TrayCase -With (@{ BrightnessReadable = $false; UsbRepairExitCode = 3010 } + $hdrClosed)
    Wait-Tray -Minutes 30
    Assert-Tray "After code 3010 the tray asks for a restart and repairs no more" @{ Repairs = 1; Stage = "RestartRequired Stop"; Notices = "RestartRequired"; Shown = "Waiting 56" }
    $pc.StartTime = $pc.BootTime = $pc.Now
    Set-TestPcState -Change (@{ BrightnessReadable = $true; AfterRouterRestart = @($native) })
    Start-Tray
    Wait-Tray -Minutes 5
    Assert-Tray "After the restart it goes on" @{ Repairs = 2; Stage = "Healthy Complete"; Hdr = $true }

    Start-TrayCase -NoTray -With $hdrClosed
    Set-StudioDisplayRepairRun -Root $fixture -New -Change @{ Disruptive = $true; Step = "native HDR recovery" }
    Step-TestPc -Seconds 60
    $pc.StartTime = $pc.BootTime = $pc.Now
    Step-TestPc -Seconds 60
    Start-Tray
    Wait-Tray -Minutes 20
    Assert-Tray "A repair that Windows did not survive is not repeated after the start" @{ Repairs = 0; Actions = ""; Shown = "Waiting 30" }
    Disconnect-Xdr
    Wait-Tray -Minutes 5
    Assert-Tray "A new connection allows it again" @{ Repairs = 1; Stage = "HdrClosed Stop" }

    # --- the scheduled task
    Start-TrayCase -With (@{ AfterRouterRestart = @($native) } + $hdrClosed)
    $tray.Task = "Missing"
    Wait-Tray -Minutes 10
    $permission = $automation.Permission
    $null = Request-StudioDisplayPermission
    Wait-Tray -Minutes 5
    Assert-Tray "When the user gives the permission, the missing task is registered and the repair runs at once" @{
        Repairs = 1; Stage = "Healthy Complete"; Children = "Register-StudioDisplayAutoRepairTask.ps1"; Notices = "Healthy"; Asked = "Permission Done"
    }
    Assert-Value "The panel knows whether the task can run" @{ Before = $false; After = $true } @{ Before = $permission; After = $automation.Permission }
    Start-TrayCase -With $hdrClosed
    $tray.Task = "Missing"
    $tray.UserAllows = $false
    Wait-Tray -Minutes 2
    $null = Request-StudioDisplayPermission
    Wait-Tray -Hours 1
    Assert-Tray "If the user declines, nothing has changed" @{ Repairs = 0; Stage = "TaskUnavailable Stop"; Children = ""; Notices = ""; Asked = "Permission Refused" }

    Start-TrayCase -With $hdrClosed
    $tray.Task = "Disabled"
    Wait-Tray -Hours 1
    Assert-Tray "A task that was disabled stays disabled" @{ Repairs = 0; Stage = "TaskDisabled Stop"; Children = "" }

}

# --- the tray gets stuck and is started again: everything has to go on as if nothing had happened
function Restart-Tray { param([double]$InSeconds, [double]$Gap = 3) $null = Add-TestEvent -InSeconds $InSeconds -Argument $Gap -Action { param($Gap) $tray.Run++; $null = Add-TestEvent -InSeconds $Gap -Action { Start-Tray -GoOn } } }
function Test-Again {
    foreach ($again in $false, $true) {
        $how = if ($again) { "also when the tray is started again meanwhile" } else { "while the tray goes on" }

        Start-TrayCase
        Wait-Tray -Seconds 60
        Clear-Seen
        $null = Request-StudioDisplayHdr -On $false
        if ($again) { Restart-Tray -InSeconds 4 }
        Wait-Tray -Minutes 5
        Assert-Tray "HDR that the user switches off stays off, $how" @{ Hdr = $false; HdrOff = $true; Actions = "HDR off" }
        Clear-Seen
        $null = Request-StudioDisplayHdr -On $true
        if ($again) { Restart-Tray -InSeconds 4 }
        Wait-Tray -Minutes 5
        Assert-Tray "and is switched on, $how" @{ Hdr = $true; HdrOff = $false; Actions = "HDR on"; Stage = "Healthy Complete" }

        Start-LitCase One
        Set-Lit Extended
        Wait-Tray -Minutes 3
        Clear-Seen
        if ($again) { Restart-Tray -InSeconds 4 }
        Wait-Tray -Minutes 5
        Assert-Tray "The panel that the user has lit stays lit, $how" @{ Desktop = "Extended"; Actions = "" }

        # The user ends a repair, or it fails: no automatic one follows.
        Start-TrayCase -With $noFiveK
        Wait-Tray -Seconds 5
        $tray.Waiting = @{ Mode = "Manual" }
        Start-UserRepair
        if ($again) { Restart-Tray -InSeconds 15 }
        Add-Stop -InSeconds 12
        Wait-Tray -Minutes 10
        Assert-Tray "Nothing follows a repair that the user has ended, $how" @{ Repairs = 0; Notices = "Ended" }
        if ($again) { Restart-Tray -InSeconds 1 }
        Wait-Tray -Minutes 10
        Assert-Tray "nor does it ten minutes later, $how" @{ Repairs = 0; Announced = 0 }

        Start-TrayCase -With $noFiveK
        Wait-Tray -Seconds 5
        Start-UserRepair
        if ($again) { Restart-Tray -InSeconds 20 }
        Wait-Tray -Minutes 30
        Assert-Tray "Nothing follows a repair by the user that has failed, $how" @{ Repairs = 0; Announced = 0; Failed = 1; Notices = "VideoFailed" }

        Start-TrayCase -With $noFiveK
        Wait-Tray -Seconds 5
        $tray.Waiting = @{ Mode = "Manual" }
        Start-UserRepair
        Add-Stop -InSeconds 12 -Then Fallback
        if ($again) { Restart-Tray -InSeconds 14 }
        Wait-Tray -Minutes 10
        Assert-Tray "The simple display mode comes that the user has asked for, $how" @{ Accepted = "Fallback"; Actions = "simple mode"; Repairs = 0; Notices = "Soft" }

        # What a repair has to put back, and that the user hears of its end
        Start-LitCase Both (@{ LidOpen = $true; Desktop = "Extended"; AfterRouterRestart = @($native) } + $hdrClosed)
        Start-UserRepair
        if ($again) { Restart-Tray -InSeconds 20 }
        Wait-Tray -Minutes 10
        Assert-Tray "Both displays are lit again after a repair, $how" @{ Desktop = "Extended"; Hdr = $true; Notices = "Healthy" }

        Start-TrayCase -With (@{ AfterRouterRestart = @($native) } + $hdrClosed)
        if ($again) { Restart-Tray -InSeconds 25 }
        Wait-Tray -Minutes 8
        Assert-Tray "The end of an automatic repair is told, $how" @{ Repairs = 1; Notices = "Healthy"; Stage = "Healthy Complete" }

        # The switch to the simple display mode is over before the next tray is there.
        Start-TrayCase -With $noFiveK
        Wait-Tray -Seconds 5
        $tray.Waiting = @{ Mode = "Manual" }
        Start-UserRepair
        Add-Stop -InSeconds 12 -Then Fallback
        if ($again) { Restart-Tray -InSeconds 22 -Gap 9 }
        Wait-Tray -Minutes 10
        Assert-Tray "nor does the next tray ask twice for the simple display mode, $how" @{ Accepted = "Fallback"; Actions = "simple mode"; Notices = "Soft" }

        # The PC wakes up, and the tray is stuck before it has looked.
        Start-TrayCase
        Wait-Tray -Seconds 60
        Clear-Seen
        Suspend-Pc
        $pc.HdrActive = $false
        if ($again) { $tray.Run++; $null = Add-TestEvent -InSeconds 50 -Action { Start-Tray -GoOn -Slept } }
        Wait-Tray -Minutes 5
        Assert-Tray "HDR is switched on after the PC has slept, $how" @{ Hdr = $true; Stage = "Healthy Complete" }

        # A check that is under way
        Start-TrayCase
        Wait-Tray -Seconds 60
        $pc.Plugged = $false
        Wait-Tray -Seconds 10
        Clear-Seen
        Set-TestPcState -Change @{ Plugged = $true; HdrActive = $false }
        if ($again) { Restart-Tray -InSeconds 1.2 }
        Wait-Tray -Minutes 5
        Assert-Tray "HDR is switched on after a new connection, $how" @{ Hdr = $true; Stage = "Healthy Complete"; Children = "Set-StudioDisplayHdrState.ps1" }
    }

    # --- what is written down is only of use for the next tray
    Start-TrayCase
    Wait-Tray -Minutes 2
    $path = "$fixture\StudioDisplayTrayMemory.xml"
    $good = [IO.File]::ReadAllText($path)
    $stamp = [DateTime]"2026-01-01"
    [IO.File]::SetLastWriteTimeUtc($path, $stamp)
    Wait-Tray -Minutes 30
    Assert-Value "While nothing happens, nothing is written down" @{ Same = $true } @{ Same = [IO.File]::GetLastWriteTimeUtc($path) -eq $stamp }
    foreach ($case in @("of another tray", $good.Replace(">$PID<", ">1<")), @("damaged", $good.Substring(0, 2000)), @("empty", ""), @("incomplete", $good.Replace(">LapByUser<", ">Other<")), @("missing", $null)) {
        if ($null -eq $case[1]) { [IO.File]::Delete($path) } else { [IO.File]::WriteAllText($path, $case[1]) }
        Clear-Seen
        Start-Tray -GoOn
        Wait-Tray -Seconds 40
        $told = @($tray.Log -like "*What the tray before this one had in hand is not known*").Count
        Assert-Tray "A tray begins anew if what the one before has written down is $($case[0]) (told: $told)" @{ Stages = "Checking, Healthy"; Stage = "Healthy Complete" }
    }
}

# --- the user, and a tray that starts again
function Test-User {
    # --- started by the user
    Start-TrayCase -With (@{ AfterRouterRestart = @($native) } + $hdrClosed)
    Wait-Tray -Seconds 5
    Start-UserRepair
    Wait-Tray -Minutes 5
    Assert-Tray "While the user repairs, the tray does not" @{ Repairs = 0; Hdr = $true; Stage = "Healthy Complete"; Notices = "Healthy" }

    foreach ($lit in "Extended", "Internal") {
        Start-TrayCase -With (@{ LidOpen = $true; Desktop = $lit; ExternalModeWorks = $false; AfterRouterRestart = @($native) } + $hdrClosed)
        Wait-Tray -Minutes 10
        $pc.ExternalModeWorks = $true
        Start-UserRepair
        Wait-Tray -Minutes 5
        Assert-Tray "A repair by the user makes the XDR the only lit display itself (was: $lit)" @{ Repairs = 0; Desktop = "External"; Hdr = $true; Stage = "Healthy Complete" }
    }

    Start-TrayCase -With (@{ BrightnessReadable = $false; UsbRepairExitCode = 3010 } + $hdrClosed)
    Wait-Tray -Seconds 5
    Start-UserRepair
    Wait-Tray -Minutes 10
    Suspend-Pc
    Wait-Tray -Minutes 10
    Assert-Tray "Code 3010 of a repair by the user also holds the automatic one" @{ Repairs = 0; Stage = "RestartRequired Stop" }

    Start-TrayCase -With $hdrClosed
    Wait-Tray -Seconds 5
    Start-UserRepair
    Wait-Tray -Minutes 30
    Assert-Tray "A repair by the user that fails is not followed by an automatic one" @{ Repairs = 0; Hdr = $false; Stage = "HdrClosed None"; Notices = "HdrClosed" }
    Start-TrayCase -With (@{ AfterRouterRestart = @(@{ FiveK60Listed = $true; Mode = "3840x2160@60" }); ExternalModeWorks = $false } + $noFiveK)
    Wait-Tray -Seconds 5
    Start-UserRepair
    Wait-Tray -Minutes 30
    Assert-Tray "Another resolution after it is not called missing 5K60" @{ Repairs = 0; Stage = "ModeChanged None"; Mode = "3840x2160@60" }
    foreach ($fault in @{ Stage = "VideoFailed"; Change = $noFiveK }, @{ Stage = "SeveralDisplays"; Change = @{ OtherDark = $true } + $hdrClosed }) {
        Start-TrayCase -With $fault.Change
        Wait-Tray -Seconds 5
        Start-UserRepair
        Wait-Tray -Minutes 30
        Assert-Tray "Afterwards the tray names what is still missing ($($fault.Stage))" @{ Repairs = 0; Stage = "$($fault.Stage) None" }
    }

    Start-TrayCase
    Wait-Tray -Seconds 30
    $pc.LidOpen = $true
    $tray.Waiting = @{ Seconds = 10; Reason = "PartReady"; ExitCode = 0 }
    Start-UserRepair
    $null = Add-TestEvent -InSeconds 8 -Action { $pc.Desktop = "Extended" }
    Wait-Tray -Minutes 2
    Assert-Tray "If the desktop is extended while the user repairs, it is put right afterwards" @{ Desktop = "External"; Stage = "Healthy Complete"; Repairs = 0 }

    Start-TrayCase -With @{ LidOpen = $true; Desktop = "Extended" }
    foreach ($time in 1..5) {
        $pc.Desktop = "Extended"
        Wait-Tray -Seconds 20
    }
    Wait-Tray -Minutes 8
    Assert-Tray "A desktop that the user has insisted on stays extended" @{ Desktop = "Extended"; Stage = "LayoutSwitchFailed Stop" }

    # --- the tray is started again
    foreach ($comesBack in $true, $false) {
        Start-TrayCase -With $hdrClosed
        if ($comesBack) { $pc.AfterRouterRestart = @($native) }
        $null = Add-TestEvent -InSeconds 25 -Action { Start-Tray }
        Wait-Tray -Minutes 8
        $end = if ($comesBack) { "Healthy Complete" } else { "HdrClosed Stop" }
        Assert-Tray "A tray that starts during a repair waits for it and then checks the display ($end)" @{ Repairs = 1; Stage = $end; Hdr = $comesBack }
    }

    Start-TrayCase -With @{ FiveK60Listed = $false; FiveK60Accepted = $false }
    foreach ($time in 1..4) {
        Wait-Tray -Minutes 15
        Start-Tray
    }
    Wait-Tray -Minutes 15
    Assert-Tray "Starting the tray again does not start the count again" @{ Repairs = 3; Stage = "VideoFailed Stop" }

    Start-TrayCase -With $hdrClosed
    Wait-Tray -Minutes 5
    Start-Tray
    Wait-Tray -Minutes 10
    Assert-Tray "The link is rebuilt for the first tray after switching the PC on, not for the next" @{ Repairs = 1; Stage = "HdrClosed Stop" }

    Start-TrayCase -NoTray -With (@{ LidOpen = $true; Desktop = "Extended" } + $hdrClosed)
    Start-Tray -Skip
    Wait-Tray -Minutes 10
    Assert-Tray "After an update of the tool the tray changes nothing" @{ Stages = "HdrClosed"; Actions = ""; Repairs = 0 }

    # --- texts
    $source = [IO.File]::ReadAllText((Join-Path $SourceRoot "StudioDisplayAutomation.ps1"))
    $decided = @([regex]::Matches($source, '-Stage "(\w+)"') | ForEach-Object { $_.Groups[1].Value }) + "ModeChanged", "HdrOff", "Healthy", "RepairingVideo", "RepairingHdr"
    $told = $decided | Sort-Object -Unique
    $incomplete = $told | Where-Object { $text = Get-StudioDisplayDecisionText -Stage $_; -not ($text.Status -and $text.Stage -and $text.Description) }
    Assert-Value "Every decision has a text, and every text a decision" @{ Incomplete = ""; Unused = ""; Enough = $true } @{
        Incomplete = $incomplete -join ","; Unused = @($studioDisplayDecisionText.Keys | Where-Object { $_ -notin $told }) -join ","; Enough = $told.Count -ge 20
    }
    $panel = [IO.File]::ReadAllText((Join-Path $SourceRoot "StudioDisplayPanel.strings.json"))
    $windows = "屏幕", "StudioDisplay" # in the settings of Windows
    $named = "StudioDisplayRepairStatus.ps1", "Show-StudioDisplayRepairProgress.ps1", "Test-StudioDisplayHotplugAutomation.ps1" |
        ForEach-Object { [regex]::Matches([IO.File]::ReadAllText((Join-Path $SourceRoot $_)), "「([^」]+)」") } | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique
    Assert-Value "Every button and row that a text names exists in the panel" @{ Missing = ""; Enough = $true } @{ Missing = @($named | Where-Object { $_ -notin $windows -and -not $panel.Contains("`"$_`"") }) -join ","; Enough = @($named).Count -ge 3 }
}

# --- which displays stay lit
function Test-Lit {
    # 1. "One": what the user lights stays, until the XDR was away, the PC slept, or a repair ran.
    foreach ($desktop in "Extended", "Internal") {
        Start-LitCase One
        Clear-Seen
        Set-Lit $desktop
        Wait-Tray -Minutes 10
        Assert-Tray "One: the user lights the panel, it stays ($desktop)" @{ Desktop = $desktop; Actions = ""; Repairs = 0 }
    }
    Set-Lit Extended
    Wait-Tray -Minutes 3
    Assert-Tray "One: from the panel alone to both, still the user's choice" @{ Desktop = "Extended"; Actions = ""; Stage = "Healthy Complete" }
    Suspend-Pc
    Wait-Tray -Minutes 2
    Assert-Tray "One: after sleep only the XDR is lit" @{ Desktop = "External"; Stage = "Healthy Complete" }

    Start-LitCase One
    Set-Lit Extended
    Wait-Tray -Minutes 3
    Disconnect-Xdr -Then @{ Desktop = "Extended" }
    Wait-Tray -Minutes 2
    Assert-Tray "One: after a new connection only the XDR is lit" @{ Desktop = "External"; Stage = "Healthy Complete" }

    Start-LitCase One
    Set-Lit Extended
    Wait-Tray -Minutes 3
    Start-UserRepair
    $null = Add-TestEvent -InSeconds 2 -Action { $pc.Desktop = "Extended" }
    Wait-Tray -Minutes 5
    Assert-Tray "One: after a repair only the XDR is lit" @{ Desktop = "External"; Stage = "Healthy Complete" }

    Start-LitCase One
    Set-Lit Extended
    Wait-Tray -Minutes 3
    Start-Tray
    Wait-Tray -Minutes 2
    Assert-Tray "One: after a start of the tray only the XDR is lit" @{ Desktop = "External"; Stage = "Healthy Complete" }

    # 2. "One": the XDR was away and comes back next to a lit panel. Nobody wanted that.
    Start-LitCase One @{ LidOpen = $true }
    $pc.ScreenLit = $false
    $pc.Link = $false
    Wait-Tray -Minutes 30
    $pc.ScreenLit = $true
    Set-TestPcState -Change @{ Link = $true; Desktop = "Extended" }
    Wait-Tray -Minutes 2
    Assert-Tray "One: the XDR was away while the screen was off (no sleep)" @{ Desktop = "External"; Stage = "Healthy Complete" }
    foreach ($seconds in 1, 2, 3, 8, 40) {
        foreach ($what in "Link", "NoPicture") {
            Start-LitCase One @{ LidOpen = $true }
            $pc.$what = $what -eq "NoPicture"
            Wait-Tray -Seconds $seconds
            Set-TestPcState -Change @{ $what = $what -ne "NoPicture"; Desktop = "Extended" }
            Wait-Tray -Minutes 2
            Assert-Tray "One: the picture was away for $seconds s ($what)" @{ Desktop = "External"; Stage = "Healthy Complete" }
        }
    }
    Start-LitCase One @{ LidOpen = $true; Desktop = "Extended"; NoPicture = $true }
    Wait-Tray -Minutes 5
    $pc.NoPicture = $false
    Wait-Tray -Minutes 2
    Assert-Tray "One: a picture that comes minutes late" @{ Desktop = "External"; Stage = "Healthy Complete" }

    # 3. "One": the automatic repair stopped because the lid was closed. The panel says: open the lid.
    foreach ($desktop in "External", "Extended") {
        Start-LitCase One
        Disconnect-Xdr -Then $hdrClosed
        Wait-Tray -Hours 1
        $first = $tray.Repairs.Count
        Set-Lit $desktop
        Wait-Tray -Minutes 10
        Assert-Tray "One: opening the lid makes up for the repair ($desktop)" @{ Repairs = $first + 1; Desktop = "External"; Stage = "HdrClosed Stop" }
    }

}

function Start-LitCase { param([string]$Lit, [hashtable]$With = @{}) Start-TrayCase -With $With -Settings @{ LitDisplays = $Lit }; Wait-Tray -Minutes 2 }
function Set-Lit { param([string]$Desktop) $pc.LidOpen = $true; $pc.Desktop = $Desktop }
function Test-Switch {
    $both = @{ LidOpen = $true; Desktop = "Extended" }
    # 4. "One": switching fails. That is not the user's wish, and it stays on show.
    Start-LitCase One @{ LidOpen = $true; Desktop = "Extended"; ExternalModeWorks = $false }
    Wait-Tray -Minutes 30
    Assert-Tray "One: four switches failed, that stays on show" @{ Desktop = "Extended"; Stage = "LayoutSwitchFailed Stop" }
    Clear-Seen
    $null = Request-StudioDisplayLayout -Lit One
    Wait-Tray -Minutes 30
    Assert-Tray "One: try again makes four new tries" @{ Desktop = "Extended"; Stage = "LayoutSwitchFailed Stop"; Children = (@("Repair-StudioDisplayExternalMode.ps1") * 4) -join ", " }
    Clear-Seen
    $pc.ExternalModeWorks = $true
    $pc.AfterExternalMode = @{ HdrActive = $false }
    $null = Request-StudioDisplayLayout -Lit One
    Wait-Tray -Minutes 2
    Assert-Tray "One: try again works, and HDR is switched on afterwards" @{ Desktop = "External"; Stage = "Healthy Complete"; Hdr = $true; Repairs = 0 }

    # 5. Not asked yet: nothing is switched, HDR is still switched on, nothing is repaired.
    foreach ($lit in "", "Both") {
        Start-LitCase $lit ($both + @{ HdrActive = $false })
        Wait-Tray -Minutes 5
        Assert-Tray "'$lit': both stay lit, HDR is switched on" @{ Desktop = "Extended"; Stage = "Healthy Complete"; Hdr = $true; Actions = "HDR on"; Repairs = 0 }
        Start-LitCase $lit ($both + $noFiveK)
        Wait-Tray -Minutes 10
        Assert-Tray "'$lit': 5K60 is missing, nothing is repaired" @{ Stages = "Checking, Settling, RepairOff, VideoFailed"; Desktop = "Extended"; Actions = ""; Repairs = 0 }
        Start-LitCase $lit ($both + $hdrClosed)
        Wait-Tray -Minutes 10
        Assert-Tray "'$lit': HDR is missing, nothing is repaired" @{ Stages = "Checking, Settling, RepairOff, HdrClosed"; Desktop = "Extended"; Actions = ""; Repairs = 0 }
        Start-LitCase $lit @{ LidOpen = $true; Desktop = "Internal" }
        Wait-Tray -Minutes 10
        Assert-Tray "'$lit': only the panel is lit, that stays" @{ Desktop = "Internal"; Actions = ""; Repairs = 0; Stage = "RepairOff None" }
    }

    # 6. The user picks in the panel. The first switch fails, HDR is off after the second.
    Start-LitCase "" $both
    $pc.ExternalModeWorks = $false
    $pc.AfterExternalMode = @{ HdrActive = $false }
    Clear-Seen
    $null = Request-StudioDisplayLayout -Lit One
    $null = Add-TestEvent -InSeconds 7 -Action { $pc.ExternalModeWorks = $true }
    Wait-Tray -Minutes 2
    Assert-Tray "Asked: only the XDR, the second try works, HDR is switched on" @{ Desktop = "External"; Hdr = $true; Stage = "Healthy Complete"; Actions = "external desktop, HDR on" }
    Clear-Seen
    $null = Request-StudioDisplayLayout -Lit Both
    Wait-Tray -Minutes 2
    Assert-Tray "Switched off again: both are lit, HDR is switched on" @{ Desktop = "Extended"; Hdr = $true; Stage = "Healthy Complete"; Actions = "both lit, HDR on" }
    Clear-Seen
    $null = Request-StudioDisplayLayout -Lit One
    Wait-Tray -Minutes 2
    Assert-Tray "Switched on again" @{ Desktop = "External"; Hdr = $true; Stage = "Healthy Complete" }

    Start-LitCase One
    Set-Lit Internal
    Wait-Tray -Minutes 5
    Clear-Seen
    $null = Request-StudioDisplayLayout -Lit One
    Wait-Tray -Minutes 2
    Assert-Tray "Only the panel is lit; the user picks the XDR" @{ Desktop = "External"; Stage = "Healthy Complete"; Actions = "external desktop" }

    # 7. Lit again within a minute after a switch: switched off again, at most four times, as today.
    Start-TrayCase -With $both
    foreach ($time in 1..8) { $pc.Desktop = "Extended"; Wait-Tray -Seconds 15 }
    Wait-Tray -Minutes 10
    Assert-Tray "One: insisting four times within a minute each ends the switching" @{ Desktop = "Extended"; Stage = "LayoutSwitchFailed Stop" }
    Start-TrayCase -With $both
    Wait-Tray -Seconds 40
    $pc.Desktop = "Extended"
    Wait-Tray -Seconds 40
    Assert-Tray "One: lit again 40 s after the switch, it is switched off once more" @{ Desktop = "External"; Stage = "Healthy Complete" }

    # 8. The automatic repair has given up and waits for the user, who lights the panel meanwhile.
    foreach ($fault in @{ Name = "HdrClosed"; Change = $hdrClosed }, @{ Name = "VideoFailed"; Change = $noFiveK }) {
        Start-LitCase One @{ LidOpen = $true }
        Disconnect-Xdr -Then ($fault.Change + @{ Desktop = "External" })
        Wait-Tray -Hours 1
        Assert-Tray "One: the repair has given up ($($fault.Name))" @{ Stage = "$($fault.Name) Stop"; Desktop = "External" }
        Clear-Seen
        Set-Lit Extended
        Wait-Tray -Minutes 30
        Assert-Tray "One: then the panel stays lit and nothing is repaired ($($fault.Name))" @{ Desktop = "Extended"; Actions = ""; Repairs = 0; Stage = "$($fault.Name) None" }
        Clear-Seen
        Disconnect-Xdr -Then @{ Desktop = "Extended"; FiveK60Listed = $true; Mode = "5120x2880@60"; HdrSupported = $true; HdrActive = $true }
        Wait-Tray -Minutes 3
        Assert-Tray "One: the user plugs in again ($($fault.Name))" @{ Desktop = "External"; Stage = "Healthy Complete" }
    }

    # 9. The user lit the panel, then picks "only the XDR now"; then a repair by the user with the panel lit.
    Start-LitCase One
    Set-Lit Extended
    Wait-Tray -Minutes 5
    Clear-Seen
    $null = Request-StudioDisplayLayout -Lit One
    Wait-Tray -Minutes 2
    Assert-Tray "One: 'only the XDR now' switches the panel off" @{ Desktop = "External"; Stage = "Healthy Complete"; Actions = "external desktop" }
    Set-Lit Extended
    Wait-Tray -Minutes 5
    Assert-Tray "One: and it can be lit again" @{ Desktop = "Extended"; Stage = "Healthy Complete" }
    $pc.HdrActive = $false
    Wait-Tray -Minutes 5
    Assert-Tray "One: HDR that is switched off beside the lit panel stays off" @{ Desktop = "Extended"; Hdr = $false; Stage = "HdrOff Complete" }

    # 10. Only the panel is lit by choice: the round is closed at once, so the panel does not say that it is still checking.
    Start-LitCase One
    Clear-Seen
    Set-Lit Internal
    Wait-Tray -Seconds 6
    Assert-Tray "One: only the panel is lit, and the round is closed within seconds" @{ Desktop = "Internal"; Stage = "RepairOff None"; Actions = "" }
}

# --- what the user asks for in the panel

# A repair that only waits. It looks every second for the request to end and writes the files of a real one.
function Invoke-WaitingRepair {
    param([string]$LogPath, [string]$Mode = "Manual", [double]$Seconds = 120, [string]$Reason = "Hdr", [int]$ExitCode = 3, [string]$AfterStop = "Cancelled")

    $pc.Mutexes += "StudioDisplayXdrTargetRefresh"
    Set-StudioDisplayRepairRun -Root $fixture -New -Change @{ LogPath = $LogPath; Disruptive = $true; Rounds = 1 }
    [IO.File]::WriteAllText($LogPath, "")
    $progress = @{ Version = 1; Status = "Running"; ProcessId = 1; Mode = $Mode; LogPath = $LogPath; StartedAt = $pc.Now.ToString("o"); UpdatedAt = $pc.Now.ToString("o"); Stage = "x"; Description = "x"; Percent = 5; StageId = "link"; Round = 1; History = @(@{ UpdatedAt = $pc.Now.ToString("o"); StageId = "link"; Round = 1 }) }
    Write-StudioDisplayStateFile -Path ([IO.Path]::ChangeExtension($LogPath, ".progress.json")) -State $progress
    for ($second = 0; $second -lt $Seconds; $second++) {
        Step-TestPc -Seconds 1
        $stop = Get-StudioDisplayRepairStop -Root $fixture -LogPath $LogPath
        if (-not $stop) { continue }
        $tray.Stopped = "$($stop.Then)!"
        Step-TestPc -Seconds 5
        $Reason = $AfterStop
        $ExitCode = 8
        break
    }
    Set-StudioDisplayRepairRun -Root $fixture -Change @{ State = "Finished"; Reason = $Reason; ExitCode = $ExitCode }
    $pc.Mutexes = @($pc.Mutexes | Where-Object { $_ -ne "StudioDisplayXdrTargetRefresh" })
}

function Get-Shown {
    # The state that the panel would show, in one word, with what is under way or has failed.
    $facts = Get-StudioDisplayAutomationFacts
    $facts.Services = $true
    $state = Get-StudioDisplayPanelState -Facts $facts -Ui $script:ui
    "$(Get-StudioDisplayPanelWordKey $state)$(if ($state.busy) { " $($state.busy)..." })$(if ($state.miss) { " !$($state.miss)" })"
}
function Start-AskedCase { param([hashtable]$With = @{}, [hashtable]$Settings = @{ LitDisplays = "One" }) Start-TrayCase -With $With -Settings $Settings; $script:ui = New-StudioDisplayPanelUi; Wait-Tray -Minutes 1; Clear-Seen }

# A repair is one event here, so what happens during it has to be planned before: a click, or a look at the panel.
function Add-Look { param([double]$InSeconds) $null = Add-TestEvent -InSeconds $InSeconds -Action { $tray.Seen.Add((Get-Shown)) } }
function Add-Stop { param([double]$InSeconds, [string]$Then = "") $null = Add-TestEvent -InSeconds $InSeconds -Argument $Then -Action { param($Then) $null = Request-StudioDisplayRepairStop -Then $Then } }

function Test-Asked {
    # --- repairs
    Start-AskedCase -With $hdrClosed -Settings @{ LitDisplays = "One"; AutoRepair = $false }
    $pc.AfterRouterRestart = @($native)
    $before = Get-Shown
    $null = Request-StudioDisplayRepair
    $asked = Get-Shown
    $null = Add-TestEvent -InSeconds 6 -Action { $facts = Get-StudioDisplayAutomationFacts; $tray.Seen.Add("$(Get-Shown) $($facts.Repair.ByUser) $($facts.Repair.Missing) $($facts.Repair.Foreign)") }
    Wait-Tray -Minutes 5
    Assert-Tray "A repair that the user asks for runs in the background, and its end is told" @{ Repairs = 0; Hdr = $true; Stage = "Healthy Complete"; Notices = "Healthy"; Asked = "Repair Done"; Announced = 0; Trouble = $false }
    Assert-Value "The panel follows it" @{ Before = "lost"; Asked = "lost"; During = "run True Hdr False"; After = "ok" } @{ Before = $before; Asked = $asked; During = $tray.Seen[0]; After = Get-Shown }
    $line = [string]@($tray.Started | Where-Object { $_ -like "Repair-StudioDisplayIntegrated.ps1*" })[0]
    Assert-Value "It rebuilds the link for HDR and writes its log where the panel looks for it" @{ Arguments = "True True True False" } @{
        Arguments = "$($line -like '*-Apply -RestartAppleUsb4Router*') $($line -like '*-LogPath "*\reports\StudioDisplayIntegratedRepair-2*.log"*') $($line -like '*-RecoverXdrNativeHdr*') $($line -like '*-SkipHdr*')"
    }

    Start-AskedCase -With $hdrClosed -Settings @{ LitDisplays = "One"; AutoRepair = $false }
    $tray.UserAllows = $false
    $script:ui.ask = "repair"
    $null = Request-StudioDisplayRepair
    Wait-Tray -Seconds 5
    Assert-Value "Without the permission of Windows, the question says so" @{ Shown = "lost !uac"; Started = 0 } @{ Shown = Get-Shown; Started = $tray.Started.Count }
    [IO.File]::Delete("$fixture\Repair-StudioDisplayIntegrated.ps1")
    $null = Request-StudioDisplayRepair
    Assert-Value "It also says that the script is missing" @{ Shown = "lost !gone" } @{ Shown = Get-Shown }
    [IO.File]::WriteAllText("$fixture\Repair-StudioDisplayIntegrated.ps1", "")

    Start-TrayCase -With $hdrClosed
    $null = Add-TestEvent -InSeconds 30 -Action { $tray.Second = "$([bool]$automation.RepairSeen) $((Request-StudioDisplayRepair).State)" }
    Wait-Tray -Minutes 5
    Assert-Value "A second repair does not begin while one runs" @{ State = "True Foreign" } @{ State = $tray.Second }

    # Until Windows has its answer, further clicks change nothing.
    Start-AskedCase -With $hdrClosed -Settings @{ LitDisplays = "One"; AutoRepair = $false }
    $pc.AfterRouterRestart = @($native)
    $tray.AnswerAfter = 20
    $first = Request-StudioDisplayRepair
    Wait-Tray -Seconds 5
    $again = Request-StudioDisplayRepair
    $others = "$((Request-StudioDisplayScan).State) $((Request-StudioDisplayPermission).State)"
    $waiting = Get-Shown
    Wait-Tray -Minutes 5
    Assert-Value "While Windows asks, a second click on the repair is the same request, and nothing else begins" @{ Same = "True Running"; Others = "Foreign Foreign"; Shown = "lost"; Started = 1; After = "ok" } @{
        Same = "$($first.Id -eq $again.Id) Running"; Others = $others; Shown = $waiting; Started = @($tray.Started | Where-Object { $_ -like "Repair-StudioDisplayIntegrated.ps1*" }).Count; After = Get-Shown
    }

    # --- ended by the user
    foreach ($case in @{ Name = "The user ends a repair"; AfterStop = "Cancelled"; Shown = "lost" }, @{ Name = "Its settings could not be written back"; AfterStop = "RestoreIncomplete"; Shown = "broken" }) {
        Start-AskedCase -With $hdrClosed -Settings @{ LitDisplays = "One"; AutoRepair = $false }
        $tray.Waiting = @{ AfterStop = $case.AfterStop }
        $null = Request-StudioDisplayRepair
        Add-Stop -InSeconds 20
        Add-Look -InSeconds 22
        Wait-Tray -Minutes 30
        Assert-Tray "$($case.Name): nothing follows by itself" @{ Repairs = 0; Notices = "Ended"; Asked = "Repair Done, Stop Done"; Failed = $(if ($case.AfterStop -eq "Cancelled") { 0 } else { 0 }) }
        Assert-Value "$($case.Name): what the panel shows" @{ During = "ending"; After = $case.Shown; Marker = $false; Told = "!" } @{ During = $tray.Seen[0]; After = Get-Shown; Marker = [IO.File]::Exists("$fixture\StudioDisplayRepairStop.json"); Told = $tray.Stopped }
    }
    Start-TrayCase -With $hdrClosed
    $tray.Waiting = @{ Mode = "Automatic" }
    Add-Stop -InSeconds 40
    Wait-Tray -Hours 1
    Assert-Tray "An automatic repair that the user has ended does not come back" @{ Repairs = 1; Stage = "HdrClosed None"; Announced = 1; Notices = "Ended"; Request = $false }
    $tray.Waiting = $null
    Disconnect-Xdr
    Wait-Tray -Minutes 10
    Assert-Tray "Until the display is connected again" @{ Repairs = 2 }

    Start-TrayCase -With @{ FiveK60Listed = $false; FiveK60Accepted = $false }
    Wait-TrayFor { $automation.Series -and -not $automation.Launch }
    $null = Request-StudioDisplayRepairStop
    Wait-Tray -Hours 1
    Assert-Tray "Between two automatic repairs, the next one is called off" @{ Repairs = 1; Announced = 1; Notices = "Ended" }

    # --- the simple display mode
    foreach ($case in @{ Name = "at once"; Away = 0; Accepted = "Fallback"; Notices = "Soft"; Shown = "soft" }, @{ Name = "when the display is back"; Away = 30; Accepted = "Fallback"; Notices = "Soft"; Shown = "soft" },
        @{ Name = "not without the display"; Away = 200; Accepted = ""; Notices = "SoftBad"; Shown = "nodisplay !soft" }, @{ Name = "not where Windows refuses it"; Away = 0; Code = 5; Accepted = ""; Notices = ""; Shown = "low" }) {
        Start-AskedCase -With $noFiveK -Settings @{ LitDisplays = "One"; AutoRepair = $false }
        $tray.Waiting = @{}
        $tray.SimpleCode = [int]$case.Code
        $null = Request-StudioDisplayRepair
        Add-Stop -InSeconds 20 -Then Fallback
        if ($case.Away) { $null = Add-TestEvent -InSeconds 20 -Action { $pc.Plugged = $false }; $null = Add-TestEvent -InSeconds (20 + $case.Away) -Action { $pc.Plugged = $true } }
        Add-Look -InSeconds 28
        Wait-Tray -Seconds 118
        Assert-Tray "The simple display mode comes $($case.Name)" @{ Accepted = $case.Accepted; Notices = $case.Notices; Repairs = 0 }
        Assert-Value "The simple display mode comes $($case.Name): what the panel shows" @{ During = "softing"; After = $case.Shown; Told = "Fallback!" } @{ During = $tray.Seen[0]; After = Get-Shown; Told = $tray.Stopped }
    }

    # --- a repair that finds the cable unplugged, or that stops itself
    Start-TrayCase -With $hdrClosed
    $tray.Waiting = @{ Mode = "Automatic"; Seconds = 20; Reason = "Unplugged"; ExitCode = 8 }
    $null = Add-TestEvent -InSeconds 25 -Action { $pc.Plugged = $false }
    Wait-TrayFor { $tray.Repairs.Count -and -not $automation.RepairSeen -and -not $automation.Launch }
    $tray.Waiting = $null
    $pc.AfterRouterRestart = @($native)
    $pc.Plugged = $true
    Wait-Tray -Minutes 5
    Assert-Tray "A repair that ends because the cable is out goes on when it is back, even at once" @{ Repairs = 2; Hdr = $true; Stage = "Healthy Complete" }
    Start-TrayCase -With $noFiveK
    $tray.Waiting = @{ Mode = "Automatic"; Seconds = 180; Reason = "Stopped"; ExitCode = 1 }
    Wait-Tray -Hours 2
    Assert-Tray "One that has ended itself because the screen stayed black is not repeated" @{ Repairs = 1; Stage = "VideoFailed None"; Notices = "VideoFailed"; Failed = 1 }

}

function Test-Known {
    # --- HDR
    Start-AskedCase
    $null = Request-StudioDisplayHdr -On $false
    Add-Look -InSeconds 2
    Wait-Tray -Minutes 1
    Assert-Tray "HDR is switched off for the user" @{ Hdr = $false; HdrOff = $true; Actions = "HDR off"; Asked = "Hdr Done"; Trouble = $false; Stage = "HdrOff Complete" }
    # What the row says every second: the old state must not come back for a moment.
    $states = foreach ($on in $true, $false) {
        $tray.Rows = New-Object Collections.Generic.List[string]
        $tray.AfterTick = {
            $facts = Get-StudioDisplayAutomationFacts
            $facts.Services = $true
            $state = Get-StudioDisplayPanelState -Facts $facts -Ui $script:ui
            $row = "$($state.hdr)$(if ($state.busy -eq 'hdr') { ' waits' })"
            if (-not $tray.Rows.Count -or $tray.Rows[$tray.Rows.Count - 1] -ne $row) { $tray.Rows.Add($row) }
        }
        $null = Request-StudioDisplayHdr -On $on
        Wait-Tray -Seconds 20
        $tray.AfterTick = $null
        $tray.Rows -join " > "
    }
    Assert-Value "The switch does not spring back before it shows the new state" @{ Rows = "off waits > on | on waits > off" } @{ Rows = $states -join " | " }
    $pc.Actions.Clear()
    $pc.Actions.Add("HDR off")
    Assert-Value "The panel follows the switch" @{ During = "ok hdr..."; After = "ok" } @{ During = $tray.Seen[0]; After = Get-Shown }
    Disconnect-Xdr
    Wait-Tray -Minutes 2
    Suspend-Pc
    Wait-Tray -Minutes 2
    Start-Tray
    Wait-Tray -Minutes 2
    Assert-Tray "It stays off after a new connection, sleep and a start of the tray" @{ Hdr = $false; HdrOff = $true; Actions = "HDR off" }
    $pc.HdrSwitchWorks = $false
    $null = Request-StudioDisplayHdr -On $true
    Wait-Tray -Minutes 1
    Assert-Tray "Windows does not switch it on: it still counts as switched off by the user" @{ HdrOff = $true; Asked = "Hdr Failed"; Trouble = $false }
    $pc.HdrSupported = $false
    $null = Request-StudioDisplayHdr -On $true
    Wait-Tray -Minutes 1
    Assert-Tray "Windows no longer offers it: then it is missing" @{ HdrOff = $false; Asked = "Hdr Failed"; Trouble = $true }
    Set-TestPcState -Change @{ HdrSupported = $true; HdrSwitchWorks = $true }
    $null = Request-StudioDisplayHdr -On $true
    Wait-Tray -Minutes 1
    Assert-Tray "Switched on again" @{ Hdr = $true; HdrOff = $false; Asked = "Hdr Done"; Trouble = $false }

    Start-TrayCase -With @{ HdrActive = $false } -Settings @{ LitDisplays = "One"; HdrOffByUser = $true }
    $pc.AfterRouterRestart = @(@{ FiveK60Listed = $true; HdrSupported = $true; HdrActive = $false })
    Wait-Tray -Seconds 30
    Disconnect-Xdr -Then @{ FiveK60Listed = $false; Mode = "2560x1440@60"; HdrSupported = $false }
    Wait-Tray -Minutes 10
    Assert-Tray "5K60 is repaired without switching HDR on" @{ Repairs = 1; Mode = "5120x2880@60"; Hdr = $false; HdrOff = $true; Stage = "HdrOff Complete" }

    # --- what the user puts up with
    Start-TrayCase -With $hdrClosed
    Wait-Tray -Minutes 10
    Set-StudioDisplayAccepted -Reason Hdr
    Disconnect-Xdr
    Wait-Tray -Minutes 10
    Suspend-Pc
    Wait-Tray -Minutes 10
    Assert-Tray "Once the user puts up with a missing HDR, nothing is repaired for it any more" @{ Repairs = 1; Accepted = "Hdr"; Stage = "HdrClosed None" }
    Set-TestPcState -Change @{ HdrSupported = $true; HdrActive = $true }
    Wait-Tray -Minutes 1
    Assert-Tray "It is over when HDR is back" @{ Accepted = ""; Trouble = $false; Stage = "Healthy Complete" }
    Start-TrayCase -With $hdrClosed
    Wait-Tray -Minutes 10
    Set-StudioDisplayAccepted -Reason Hdr
    Set-TestPcState -Change $noFiveK
    Wait-Tray -Minutes 2
    Assert-Tray "It is over as well when 5K60 breaks, too" @{ Accepted = "" }
    Start-TrayCase -With @{ HdrActive = $false } -Settings @{ LitDisplays = "One"; AutoRepair = $false }
    Wait-Tray -Minutes 10
    Assert-Tray "Without the automatic repair, HDR is not switched on either" @{ Actions = ""; Hdr = $false; HdrOff = $false; Stage = "HdrOff None" }

    Start-TrayCase -With $hdrClosed -NoTray
    [IO.File]::WriteAllText("$fixture\StudioDisplaySettings.json", "{ broken")
    Start-Tray
    Wait-Tray -Minutes 10
    Assert-Tray "While nobody knows what the user has chosen, nothing starts by itself" @{ Repairs = 0; Actions = "" }
    Set-StudioDisplayAutomationSetting -ByUser -Change @{ AutoRepair = $true }
    Disconnect-Xdr
    Wait-Tray -Minutes 10
    Assert-Value "The first choice of the user ends that, and the broken file is kept" @{ Repairs = 1; Kept = $true } @{ Repairs = $tray.Repairs.Count; Kept = [IO.File]::Exists("$fixture\StudioDisplaySettings.unreadable.json") }

    # --- the displays
    Start-TrayCase -With ($hdrClosed + @{ LidOpen = $true; Desktop = "Extended"; AfterRouterRestart = @($native) }) -Settings @{ LitDisplays = "Both" }
    Wait-Tray -Minutes 1
    Clear-Seen
    Start-UserRepair
    Wait-Tray -Minutes 5
    Assert-Tray "Whoever wants both displays gets the built-in panel back after a repair" @{ Desktop = "Extended"; Hdr = $true; Stage = "Healthy Complete"; Notices = "Healthy" }

    # --- looking for the display
    foreach ($found in $true, $false) {
        Start-AskedCase
        $pc.NoPicture = $true
        Wait-Tray -Seconds 20
        $tray.AfterSearch = if ($found) { @{ NoPicture = $false; HdrActive = $false } } else { @{} }
        $null = Request-StudioDisplayScan
        Add-Look -InSeconds 5
        Wait-Tray -Seconds 30
        Assert-Value "Windows looks for the display again (found: $found)" @{ During = "nopic find..."; After = $(if ($found) { "ok" } else { "nopic" }); Hdr = $true; Repairs = 0; Ended = [DateTime]::MinValue } @{
            During = $tray.Seen[0]; After = (Get-Shown) -replace " !.*"; Hdr = $pc.HdrActive -or -not $found; Repairs = $tray.Repairs.Count; Ended = $automation.RepairEndedAt
        }
    }

    # --- the search
    Start-AskedCase
    $pc.NoPicture = $true
    Wait-Tray -Seconds 20
    $tray.AfterSearch = @{ NoPicture = $false }
    $null = Request-StudioDisplayScan
    Wait-Tray -Seconds 1
    $null = Request-StudioDisplayScan
    $null = Add-TestEvent -InSeconds 6 -Action { $tray.Second = "$((Request-StudioDisplayRepair).State)" }
    Wait-Tray -Seconds 30
    Assert-Value "A second click on it does not begin another search, and a repair waits for its end" @{ Started = 1; Repair = "Foreign"; After = "ok !found" } @{
        Started = @($tray.Started | Where-Object { $_ -like "Find-StudioDisplayXdr.ps1*" }).Count; Repair = $tray.Second; After = Get-Shown
    }
    Start-AskedCase
    $pc.NoPicture = $true
    Wait-Tray -Seconds 20
    $tray.UserAllows = $false
    $null = Request-StudioDisplayScan
    Wait-Tray -Seconds 10
    Assert-Value "Where the user does not allow the search, nobody says that nothing was found" @{ Shown = "nopic" } @{ Shown = Get-Shown }

    # --- two wishes at once
    Start-AskedCase -With @{ LidOpen = $true }
    $null = Request-StudioDisplayHdr -On $false
    $null = Request-StudioDisplayLayout -Lit Both
    Wait-Tray -Minutes 1
    Assert-Tray "HDR and the displays can be switched one right after the other" @{ Hdr = $false; Desktop = "Extended"; Actions = "HDR off, both lit"; Asked = "Hdr Done, Layout Done" }
    Start-AskedCase -With @{ LidOpen = $true }
    $null = Request-StudioDisplayHdr -On $false
    $null = Request-StudioDisplayLayout -Lit Both
    $null = Request-StudioDisplayLayout -Lit One
    Wait-Tray -Minutes 1
    Assert-Tray "What the user has taken back meanwhile does not happen" @{ Hdr = $false; Desktop = "External"; Actions = "HDR off"; Asked = "Hdr Done, Layout Done" }
    Start-AskedCase -With @{ LidOpen = $true; Desktop = "Extended"; OtherExternal = $true } -Settings @{ LitDisplays = "Both" }
    $null = Request-StudioDisplayLayout -Lit One
    Wait-Tray -Seconds 5
    Assert-Value "With a further external display nothing is switched, and the panel does not wait for it" @{ Shown = "ok" } @{ Shown = Get-Shown }

    # --- the rest of what the panel has to know
    Start-AskedCase -With $hdrClosed -Settings @{ LitDisplays = "One"; AutoRepair = $false }
    $tray.Waiting = @{ Seconds = 900 }
    $null = Request-StudioDisplayRepair
    foreach ($second in 230, 260, 264) { Add-Look -InSeconds $second }
    $null = Add-TestEvent -InSeconds 262 -Action { [IO.File]::AppendAllText($automation.View.LogPath, "a new line") }
    Wait-Tray -Minutes 20
    Assert-Value "A repair whose files have not moved for four minutes is stuck, until they do" @{ Shown = "run, stuck, run" } @{ Shown = $tray.Seen -join ", " }

    Start-AskedCase
    Set-TestPcState -Change $hdrClosed
    Wait-Tray -Minutes 3
    Set-StudioDisplayAutomationSetting -ByUser -Change @{ AutoRepair = $false }
    Disconnect-Xdr -Then @{ HdrSupported = $true; HdrActive = $true }
    Wait-Tray -Minutes 2
    Assert-Tray "HDR that comes back with a new connection is worth a notice" @{ Notices = "Back"; Trouble = $false; Tried = "" }
    Disconnect-Xdr
    Wait-Tray -Minutes 2
    Assert-Tray "A new connection that changes nothing is not" @{ Notices = "Back" }

    Start-TrayCase -With $hdrClosed
    Wait-Tray -Minutes 10
    Assert-Tray "One repair has failed" @{ Failed = 1; Tried = ""; Trouble = $true }
    Disconnect-Xdr
    Wait-Tray -Minutes 10
    Assert-Tray "Then one after connecting the cable again" @{ Failed = 2; Tried = "replug" }
    $pc.StartTime = $pc.BootTime = $pc.Now
    Start-Tray
    Wait-Tray -Minutes 10
    Assert-Tray "And one after a restart; all of that is remembered" @{ Failed = 3; Tried = "replug reboot" }
    Set-TestPcState -Change @{ HdrSupported = $true; HdrActive = $true }
    Wait-Tray -Minutes 1
    Assert-Tray "When everything works, all of it is forgotten" @{ Failed = 0; Tried = ""; Trouble = $false }

    Start-AskedCase -With @{ BacklightAnswers = $true }
    $answer = ${function:Get-StudioDisplayLookBrightness}
    function Get-StudioDisplayLookBrightness { param([switch]$Fresh) @{ Ok = $null } }
    Clear-Seen
    $null = Request-StudioDisplayLook
    Wait-Tray -Seconds 20
    $waiting = "$(Get-Shown) $($automation.Stage)"
    ${function:Get-StudioDisplayLookBrightness} = $answer
    Wait-Tray -Seconds 5
    Assert-Value "A backlight that has not answered yet leads to no conclusion" @{ Waiting = "ok Healthy"; After = "ok" } @{ Waiting = $waiting; After = Get-Shown }
}

# --- after a repair
# Starts a repair and notes what the panel shows every second. -Then changes the PC some seconds after its end.
function Start-After {
    param([hashtable]$With, [hashtable]$Then = @{}, [double]$Seconds, [string]$Lit = "One", [switch]$ByUser)

    Start-Course -With $With -NoTray -Lit $Lit -Memory $(if ($ByUser) { @{ AutoRepair = $false } } else { @{} })
    $tray.Then = $Then
    $tray.ThenIn = $Seconds
    $tray.AfterTick = {
        $tray.QuietAt = [DateTime]::MaxValue # The real tray takes a step every second in any case.
        Update-TrayLevels
        Watch-Course
        $facts = Get-StudioDisplayAutomationFacts
        if ($facts.Repair -and $script:state.run) {
            try { $null = Get-StudioDisplayRepairLive -State $script:state -Progress $facts.Repair.Progress -Run $facts.Repair.Run -Now $facts.Now }
            catch { $tray.Errors.Add($_.Exception.Message) }
        }
        if ($automation.RepairEndedAt -eq [DateTime]::MinValue -or -not $tray.Then) { return }
        Mark "ended"
        if ($tray.Then.Count) { $null = Add-TestEvent -InSeconds $tray.ThenIn -Argument $tray.Then -Action { param($Then) Mark "then"; Set-TestPcState -Change $Then } }
        $tray.Then = $null
    }
    Start-Tray
}
function Assert-After {
    param([string]$Name, [hashtable]$Expected)
    $actual = @{ Shown = $course.Seen -join " > "; Notices = $tray.Notices -join ", "; Errors = $tray.Errors -join " | "; Repairs = $tray.Repairs.Count }
    $actual.Shown = Get-SameCourse $actual.Shown $Expected.Shown
    if (-not $Expected.ContainsKey("Errors")) { $Expected.Errors = "" }

    Assert-Value -Name $Name -Expected $Expected -Actual $actual
}
$lid = @{ LidOpen = $true }
$partly = @{ FiveK60Listed = $false; FiveK60Accepted = $false; HdrSupported = $false; HdrActive = $false } # repaired up to three times
function Test-After {
    # In the pause before the next repair the display gets well, or only the backlight stays unreadable.
    Start-After -With ($hdrClosed + $lid) -Then @{ HdrSupported = $true; HdrActive = $false } -Seconds 5
    Wait-Tray -Minutes 8
    Assert-After "HDR can be switched on again a moment after an automatic repair" @{ Shown = "1s check > 17s run > [ended] > [then] > 7s ok"; Notices = "Healthy"; Repairs = 1 }
    Start-After -With ($hdrClosed + $lid + @{ AfterRouterRestart = @($native); BrightnessReadable = $false })
    Wait-Tray -Minutes 8
    Assert-After "After the repair only the backlight cannot be read" @{ Shown = "1s check > 17s run > [ended] > 1s ok"; Notices = "BrightnessUnreadable"; Repairs = 1 }
    Start-After -With $partly -Then @{ FiveK60Listed = $true; FiveK60Accepted = $true; Mode = "5120x2880@60"; HdrSupported = $true; HdrActive = $true } -Seconds 40
    Wait-Tray -Minutes 8
    Assert-After "5K60 comes back in the pause between two repairs" @{ Shown = "1s check > 17s run > [ended] > [then] > 1s ok"; Notices = "Healthy"; Repairs = 1 }
    Start-After -With ($hdrClosed + $lid + @{ AfterRouterRestart = @(@{ NoPicture = $true }) })
    Wait-Tray -Minutes 8
    Assert-After "After an automatic repair the picture stays away" @{ Shown = "1s check > 17s run > [ended] > 1s nopic"; Notices = "HdrClosed"; Repairs = 1 }

    # Between two repairs the screen goes off. The next one waits for it, and the panel can be drawn meanwhile.
    Start-After -With $partly -Then @{ ScreenLit = $false } -Seconds 20
    Wait-Tray -Minutes 10
    Mark "screen on"
    Set-TestPcState -Change @{ ScreenLit = $true }
    Wait-Tray -Minutes 3
    Assert-After "The screen goes off between two repairs" @{ Shown = "1s check > 17s run > [ended] > [then] > [screen on]"; Notices = ""; Repairs = 2 }

    # A repair of the user cannot switch the built-in panel off. How it has ended is told all the same.
    Start-After -With ($hdrClosed + $lid + @{ Desktop = "Extended"; ExternalModeWorks = $false }) -ByUser
    Wait-Tray -Seconds 30
    Mark repair
    Start-UserRepair
    Wait-Tray -Minutes 5
    Mark well
    Set-TestPcState -Change @{ HdrSupported = $true; HdrActive = $true }
    Wait-Tray -Minutes 2
    Assert-After "A repair that cannot switch the built-in panel off is told as well, and what has changed since is seen" @{ Shown = "1s check > [repair] > 2s run > [ended] > 10s both:now > 25s result:bothAgain > [well] > 15s both:again"; Notices = "LayoutSwitchFailed"; Repairs = 0 }

}
function Test-Ended {
    # The user ends a repair: nothing starts by itself, and the panel knows how things are.
    foreach ($case in @{ Name = "while both displays are lit"; With = $hdrClosed + $lid; First = "lost"; Change = @{ Desktop = "Extended"; LidOpen = $true }; Back = @{}; Shown = "lost" }, @{ Name = "while there is no picture"; With = $partly + $lid; First = "low"; Change = @{ NoPicture = $true; Desktop = "Internal" }; Back = @{ NoPicture = $false; Desktop = "Extended" }; Shown = "nopic > [then] > 1s low" }) {
        foreach ($byUser in $true, $false) {
            Start-After -With $case.With -Then $case.Back -Seconds 40 -ByUser:$byUser
            $tray.Waiting = @{ Mode = $(if ($byUser) { "Manual" } else { "Automatic" }) }
            if ($byUser) { Wait-Tray -Seconds 30; Mark repair; Start-UserRepair }
            $start = if ($byUser) { 3 } else { 18 }
            $null = Add-TestEvent -InSeconds ($start + 10) -Argument $case.Change -Action { param($Change) Set-TestPcState -Change $Change }
            Add-Stop -InSeconds ($start + 20)
            Wait-Tray -Minutes 8
            Assert-After "The user ends a repair $($case.Name) (started by the user: $byUser)" @{ Shown = "1s check > $(if ($byUser) { "17s $($case.First) > [repair] > 1s run > 29s" } else { "17s run > 44s" }) check > [ended] > 1s $($case.Shown)"; Notices = "Ended"; Repairs = [int](-not $byUser) }
        }
    }
}

# --- what the panel shows while things happen
# What the panel would show, as a short name.
function Get-CourseName {
    $facts = Get-StudioDisplayAutomationFacts
    $facts.Services = $facts.LidPresent = $true
    $state = $script:state = Get-StudioDisplayPanelState -Facts $facts -Ui $script:ui
    $kind = Get-StudioDisplayPanelKind $state
    $more = if ($state.busy -eq "only") { ":now" } elseif ($state.miss -eq "only") { ":again" }
    switch ($kind) {
        "boot" { "check"; break }
        "plain" { if ($state.calm) { "calm:Hdr" } else { "lost" } }
        "low" { if ($state.calm -or $state.pic -eq "mode") { "calm:$($facts.Accepted)" } else { "low" } }
        "nopic" { if ($state.miss -eq "nopic") { "failed:gone" } else { "nopic" } }
        { $_ -in "dark", "both" } { "$kind$more" }
        { $_ -in "multi", "turnon" } { $kind; break }
        { $_ -in $studioDisplayPanelResults } { "result:$(Get-StudioDisplayPanelNeedKey $state)" }
        default { $kind }
    }
}
# Notes when that changes, and marks what was on show for only a moment.
function Watch-Course {
    $name = Get-CourseName
    $course = $script:course
    if ($name -ne $course.State) {
        $flash = if ($course.State -and $course.State -ne "check" -and ($pc.Now - $course.StateAt).TotalSeconds -le 2.5) { " (flash)" }
        $course.Seen.Add("$([int]($pc.Now - $course.SeenAt).TotalSeconds)s $name$flash")
        $course.State = $name
        $course.StateAt = $pc.Now
        $course.Long = $false
    }
    elseif ($name -eq "check" -and ($pc.Now - $course.StateAt).TotalSeconds -gt 46 -and $automation.Stage -ne "SwitchingHdrOn" -and -not $course.Long) { $course.Long = $true; $course.Seen.Add("CHECK TOO LONG at $($automation.Stage)") }
}
# Starts a tray whose panel is looked at every second.
function Start-Course {
    param([hashtable]$With = @{}, [hashtable]$Memory = @{}, [string]$Lit = "One", [switch]$NoTray)
    $settings = @{ LitDisplays = $Lit }
    if ($Memory.ContainsKey("AutoRepair")) { $settings.AutoRepair = $Memory.AutoRepair }
    Start-TrayCase -With $With -NoTray -Settings $settings
    $script:ui = New-StudioDisplayPanelUi
    $script:course = @{ Seen = New-Object Collections.Generic.List[string]; SeenAt = $pc.Now; State = ""; StateAt = [DateTime]::MinValue; Long = $false }
    $tray.AfterTick = { Watch-Course }
    if (-not $NoTray) { Start-Tray }
}
function Mark { param([string]$What) $script:course.Seen.Add("[$What]"); $script:course.SeenAt = $pc.Now }

# How long a step of the repair takes can change by a second or two. Such a course counts as the expected one.
function Get-SameCourse {
    param([string]$Seen, [string]$Expected)

    $number = '\b(\d+)s '
    if (($Seen -replace $number, "s ") -ne ($Expected -replace $number, "s ")) { return $Seen }
    $one, $other = foreach ($text in $Seen, $Expected) { , @([regex]::Matches($text, $number) | ForEach-Object { [int]$_.Groups[1].Value }) }
    for ($index = 0; $index -lt $one.Count; $index++) { if ([Math]::Abs($one[$index] - $other[$index]) -gt 2) { return $Seen } }
    $Expected
}

# The seconds count from the start, or from the last thing that has happened, which stands in brackets.
function Test-Panel1 { Test-Panel -Rest 0 }
function Test-Panel2 { Test-Panel -Rest 1 }
function Test-Panel3 { Test-Panel -Rest 2 }
function Test-Panel {
    param([int]$Rest)

    for ($number = $Rest; $number -lt $courses.Count; $number += 3) {
        $case = $courses[$number]
        . $case.Run
        Assert-Value "Panel: $($case.Name)" @{ Shown = $case.Shown; Errors = "" } @{ Shown = (Get-SameCourse ($course.Seen -join " > ") $case.Shown); Errors = $tray.Errors -join " | " }
    }
}
$courses = @(
    @{ Name = "start, all good"; Run = { Start-Course; Wait-Tray -Minutes 3 }; Shown = "1s check > 2s ok" }
    @{ Name = "start, HDR refuses"; Run = { Start-Course @{ HdrActive = $false; HdrSwitchWorks = $false }; Wait-Tray -Minutes 10 }; Shown = "1s check > 192s turnon" }
    @{ Name = "start, HDR gone, one repair helps"; Run = { Start-Course ($hdrClosed + @{ AfterRouterRestart = @($native) }); Wait-Tray -Minutes 20 }; Shown = "1s check > 17s run > 49s ok" }
    @{ Name = "5K60 gone, nothing listed"; Run = { Start-Course $noFiveK; Wait-Tray -Minutes 40 }; Shown = "1s check > 17s run > 149s result:no5k" }
    @{ Name = "user switches HDR off in Windows, on again"; Run = { Start-Course; Wait-Tray -Minutes 3; Mark off; $pc.HdrActive = $false; Wait-Tray -Minutes 5; Mark on; $pc.HdrActive = $true; Wait-Tray -Minutes 3 }; Shown = "1s check > 2s ok > [off] > [on]" }
    @{ Name = "user picks another resolution, back"; Run = { Start-Course; Wait-Tray -Minutes 3; Mark mode; $pc.Mode = "3840x2160@60"; Wait-Tray -Minutes 5; Mark back; $pc.Mode = "5120x2880@60"; Wait-Tray -Minutes 3 }; Shown = "1s check > 2s ok > [mode] > 8s calm:Mode > [back] > 44s ok" }
    @{ Name = "plug in, the picture comes late"; Run = { Start-Course; Wait-Tray -Minutes 2; Mark out; $pc.Plugged = $false; Wait-Tray -Minutes 1; Mark "in without picture"; Set-TestPcState -Change @{ Plugged = $true; NoPicture = $true }; Wait-Tray -Seconds 40; Mark picture; $pc.NoPicture = $false; Wait-Tray -Minutes 2 }; Shown = "1s check > 2s ok > [out] > 2s nodisplay > [in without picture] > 1s nopic > [picture] > 2s ok" }
    @{ Name = "sleep, PIN page, HDR off afterwards"; Run = { Start-Course; Wait-Tray -Minutes 2; Mark sleep; Suspend-Pc; $pc.HdrActive = $false; $pc.DesktopCovered = $true; Wait-Tray -Seconds 90; Mark unlocked; $pc.DesktopCovered = $false; Wait-Tray -Minutes 2 }; Shown = "1s check > 2s ok > [sleep] > 28802s check > 28847s ok > [unlocked] > 1s check > 6s ok" }
    @{ Name = "not asked, both lit"; Run = { Start-Course @{ LidOpen = $true; Desktop = "Extended" } @{} ""; Wait-Tray -Minutes 3; Mark "picks one"; $null = Request-StudioDisplayLayout -Lit One; Wait-Tray -Minutes 2 }; Shown = "1s check > 2s both > [picks one] > 1s both:now > 7s ok" }
    @{ Name = "One, the user picks only the panel"; Run = { Start-Course; Wait-Tray -Minutes 3; Mark "panel only"; Set-TestPcState -Change @{ LidOpen = $true; Desktop = "Internal" }; Wait-Tray -Minutes 3; Mark "only the XDR"; $null = Request-StudioDisplayLayout -Lit One; Wait-Tray -Minutes 2 }; Shown = "1s check > 2s ok > [panel only] > 2s dark > [only the XDR] > 1s dark:now > 7s ok" }
    @{ Name = "One, switching fails, again, works"; Run = { Start-Course @{ LidOpen = $true; Desktop = "Extended"; ExternalModeWorks = $false }; Wait-Tray -Minutes 5; Mark again; $null = Request-StudioDisplayLayout -Lit One; Wait-Tray -Minutes 5; Mark again; $pc.ExternalModeWorks = $true; $null = Request-StudioDisplayLayout -Lit One; Wait-Tray -Minutes 2 }; Shown = "1s check > 47s both:now > 69s both:again > [again] > 1s both:now > 68s both:again > [again] > 1s both:now > 7s ok" }
    @{ Name = "dark, switching on fails, then works"; Run = { Start-Course @{ LidOpen = $true; Desktop = "Internal" } @{} ""; Wait-Tray -Minutes 2; Mark "picks one, fails"; $pc.ExternalModeWorks = $false; $null = Request-StudioDisplayLayout -Lit One; Wait-Tray -Minutes 5; Mark works; $pc.ExternalModeWorks = $true; $null = Request-StudioDisplayLayout -Lit One; Wait-Tray -Minutes 2 }; Shown = "1s check > 2s dark > [picks one, fails] > 1s dark:now > 68s dark:again > [works] > 1s dark:now > 7s ok" }
    @{ Name = "repair by the user, HDR fails twice, then replug"; Run = { Start-Course ($hdrClosed + @{ LidOpen = $true }) @{ AutoRepair = $false }; Wait-Tray -Minutes 3; foreach ($n in 1, 2) { Mark repair; Start-UserRepair; Wait-Tray -Minutes 15 }; Mark replug; Disconnect-Xdr -Seconds 10; Wait-Tray -Minutes 10 }; Shown = "1s check > 17s lost > [repair] > 2s run > 136s result:failed > [repair] > 2s run > 136s result:replug3 > [replug] > 2s nodisplay > 11s check > 26s result:reboot2" }
    @{ Name = "repair by the user, the display does not come back"; Run = { Start-Course ($hdrClosed + @{ AfterRouterRestart = @(@{ NoPicture = $true }) }) @{ AutoRepair = $false }; Wait-Tray -Minutes 3; Mark repair; Start-UserRepair; Wait-Tray -Minutes 15; Mark "picture back"; $pc.NoPicture = $false; Wait-Tray -Minutes 3 }; Shown = "1s check > 17s lost > [repair] > 2s run > 271s failed:gone > [picture back] > 2s result:broken" }
    @{ Name = "repair by the user, both lit, cannot switch"; Run = { Start-Course ($hdrClosed + @{ LidOpen = $true; Desktop = "Extended"; ExternalModeWorks = $false }) @{} ""; Wait-Tray -Minutes 3; Mark repair; Start-UserRepair; Wait-Tray -Minutes 15 }; Shown = "1s check > 17s lost > [repair] > 1s run > 16s result:bothAgain" }
    @{ Name = "auto off, 5K60 gone, plug in"; Run = { Start-Course $noFiveK @{ AutoRepair = $false }; Wait-Tray -Minutes 5; Mark replug; Disconnect-Xdr; Wait-Tray -Minutes 5 }; Shown = "1s check > 17s low > [replug] > 2s nodisplay > 11s check > 26s low" }
    @{ Name = "accepted without HDR, plug in, sleep"; Run = { Start-Course ($hdrClosed + @{ LidOpen = $true }); Wait-Tray -Minutes 15; Mark accept; Set-StudioDisplayAccepted -Reason Hdr; Wait-Tray -Minutes 2; Mark replug; Disconnect-Xdr; Wait-Tray -Minutes 5; Mark sleep; Suspend-Pc; Wait-Tray -Minutes 3; Mark "HDR is back"; Set-TestPcState -Change @{ HdrSupported = $true; HdrActive = $true }; Wait-Tray -Minutes 3 }; Shown = "1s check > 17s run > 166s result:failed > [accept] > 1s calm:Hdr > [replug] > 2s nodisplay > 11s check > 26s calm:Hdr > [sleep] > 28802s check > 28817s calm:Hdr > [HDR is back] > 19s ok" }
    @{ Name = "another display, lit, HDR gone"; Run = { Start-Course ($hdrClosed + @{ OtherExternal = $true }); Wait-Tray -Minutes 5; Mark "unplugs it"; $pc.OtherExternal = $false; Wait-Tray -Minutes 15 }; Shown = "1s check > 32s multi > [unplugs it] > 2s check > 17s run > 162s result:failed" }
    @{ Name = "3010, replug"; Run = { Start-Course ($hdrClosed + @{ LidOpen = $true; UsbRepairExitCode = 3010; BrightnessReadable = $false }); Wait-Tray -Minutes 20; Mark replug; Disconnect-Xdr -Seconds 10; Wait-Tray -Minutes 20 }; Shown = "1s check > 17s run > 275s result:replugUsb > [replug] > 2s nodisplay > 11s check > 26s run > 285s result:reboot" }
    @{ Name = "backlight unreadable, HDR switched off by the user"; Run = { Start-Course @{ BrightnessReadable = $false }; Wait-Tray -Minutes 5; Mark off; $pc.HdrActive = $false; Wait-Tray -Minutes 5 }; Shown = "1s check > 17s ok > [off] > 10s nolum" }
    @{ Name = "tray starts again during a repair"; Run = { Start-Course ($hdrClosed + @{ LidOpen = $true }); $null = Add-TestEvent -InSeconds 25 -Action { Mark "tray again"; Start-Tray }; Wait-Tray -Minutes 20 }; Shown = "1s check > 17s run > [tray again] > 141s check > 156s result:failed" }
    @{ Name = "simple mode, sleep, then replug"; Run = { Start-Course $noFiveK; Wait-Tray -Minutes 15; Mark simple; Set-StudioDisplayAccepted -Reason Fallback; $pc.FiveK60Listed = $true; $pc.FiveK60Accepted = $true; $pc.Mode = "2560x1440@60"; Wait-Tray -Minutes 3; Mark sleep; Suspend-Pc; Wait-Tray -Minutes 3; Mark replug; Disconnect-Xdr -Then @{ AfterRouterRestart = @(@{ Mode = "5120x2880@60" } + $native) }; Wait-Tray -Minutes 20 }; Shown = "1s check > 17s run > 149s result:no5k > [simple] > 1s calm:Fallback > [sleep] > [replug] > 2s nodisplay > 11s check > 26s run > 121s ok" }
    @{ Name = "HDR gone, both lit, picks one"; Run = { Start-Course ($hdrClosed + @{ LidOpen = $true; Desktop = "Extended" }) @{} ""; Wait-Tray -Minutes 3; Mark "picks one"; $pc.AfterRouterRestart = @($native); $null = Request-StudioDisplayLayout -Lit One; Wait-Tray -Minutes 10 }; Shown = "1s check > 17s lost > [picks one] > 1s both:now > 7s check > 22s run > 54s ok" }
    @{ Name = "failed, then Windows gets well by itself, breaks a week later"; Run = { Start-Course ($hdrClosed + @{ LidOpen = $true }) @{ AutoRepair = $false }; Wait-Tray -Minutes 3; Mark repair; Start-UserRepair; Wait-Tray -Minutes 10; Mark well; Set-TestPcState -Change $native; Wait-Tray -Minutes 5; Mark breaks; Set-TestPcState -Change $hdrClosed; Wait-Tray -Minutes 5 }; Shown = "1s check > 17s lost > [repair] > 2s run > 136s result:failed > [well] > 2s ok > [breaks] > 38s lost" }
)

$null = Initialize-StudioDisplayPanelText -Path (Join-Path $SourceRoot "StudioDisplayPanel.strings.json")
try {
    & "Test-$Part"
    $results
}
finally {
    $testHive.Dispose()
    # A virus scanner, or a program that has just ended, can hold a file for a moment.
    foreach ($try in 1..20) { try { [IO.Directory]::Delete($fixture, $true); break } catch { [Threading.Thread]::Sleep(250) } }
}
