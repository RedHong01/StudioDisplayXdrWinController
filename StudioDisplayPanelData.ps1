# The brightness of both displays for the panel, and for the automatic part whether that of the XDR can be read. The XDR
# answers over USB, which has no time limit, and the built-in panel over WMI, which once was silent for 20 minutes. So
# each display has a lane of its own, and nothing on the tray's thread waits for an answer. The tray calls
# Update-StudioDisplayPanelData every second, and every 250 ms while the panel is open.
#
# The displays share nothing: each has its own table, lane and functions, and no level ever goes from one to the other.
# Nothing here changes a level by itself, except that the built-in panel gets its own one back.
#
# Needs StudioDisplayBackground.ps1, StudioDisplayProcess.ps1 and StudioDisplayHid.ps1. The lanes load the last two and
# this file too. Test-StudioDisplayLidPresent comes from StudioDisplayShell.ps1.

$studioDisplayAnswerSeconds = 10       # a display that has not answered for so long counts as unreadable
$studioDisplaySettleSeconds = 4        # after the lid or the power plan has changed, Windows can report the level late
$studioDisplayPanelEvent = "StudioDisplayPanelBrightness"
$studioDisplayUnknownPanelPercent = 70 # near which SystemBrightnessMirror.ps1 rests a dark panel whose level it does not know
$script:studioDisplayPanelData = $null

# --- what runs in the lanes

# Returns the level of SDR content that the slider shows. A snipping capture lowers it for some seconds. The slider keeps
# the level that comes back afterwards, together with what the brightness keys have changed meanwhile.
function Get-StudioDisplayLastingSdrPercent {
    param([Parameter(Mandatory = $true)][int]$Percent, [AllowEmptyString()][string]$MonitorPath)

    $hold = Get-StudioDisplayScreenshotHold -MonitorPath $MonitorPath
    if (-not $hold -or -not (Test-StudioDisplayWorker -Name HdrScreenshotGuard)) { return $Percent }
    [Math]::Max(0, [Math]::Min(100, $hold.Own + $Percent - $hold.Lowered))
}

# Reads what the slider of the XDR sets now. Its Source is "sdr", the level of SDR content, while HDR is on, otherwise
# "back", the backlight. These are two levels of their own. Backlight tells whether the XDR answered over USB. It is null
# if nobody asked, which only happens with HDR on and without -Backlight.
function Read-StudioDisplayExternalLevel {
    param([AllowEmptyString()][string]$MonitorPath, [switch]$Backlight)

    $level = @{ Source = ""; Percent = $null; Backlight = $null; Problem = "" }
    try {
        # The screenshot guard changes the level and its note about it under this lock. USB can hang, so it is left out.
        $sdr = Invoke-StudioDisplaySdrWhiteOperation -Operation {
            $hdr = Get-StudioDisplayHdrSdrBrightness
            if ($null -ne $hdr) { Get-StudioDisplayLastingSdrPercent -Percent $hdr.Percent -MonitorPath $MonitorPath }
        }
        $level.Source = if ($null -ne $sdr) { "sdr" } else { "back" }
        $level.Percent = $sdr
    }
    catch { $level.Problem = $_.Exception.Message }
    if (-not $Backlight -and $level.Source -ne "back") { return $level }

    try {
        $percent = Get-StudioDisplayBrightnessPercent
        $level.Backlight = $true
        if ($level.Source -eq "back") { $level.Percent = $percent }
    }
    catch {
        $level.Backlight = $false
        if ($level.Source -eq "back") { $level.Problem = $_.Exception.Message }
    }
    $level
}

# Sets the XDR to the level that the user has chosen, but only if the slider still sets what it did when the user moved
# it. HDR can go on or off at any moment, and 70% of the one level says nothing about the other. Returns whether it was
# Written or has Failed. If it was not written, the rest tells what the slider shows now.
function Write-StudioDisplayExternalLevel {
    param([int]$Percent, [string]$Source, [AllowEmptyString()][string]$MonitorPath)

    $written = $false
    $problem = ""
    try {
        if ($Source -eq "sdr") {
            if ($null -ne (Get-StudioDisplayHdrSdrBrightness)) {
                Set-StudioDisplayChosenBrightness -Percent $Percent
                $written = $true
            }
        }
        else {
            # The brightness keys read and write under this lock, so neither undoes the other.
            $written = [bool](Invoke-StudioDisplaySdrWhiteOperation -Operation {
                if ($null -eq (Get-StudioDisplayHdrSdrBrightness)) {
                    Set-StudioDisplayBrightnessPercent -Percent $Percent
                    $true
                }
            })
        }
    }
    catch { $problem = $_.Exception.Message }
    if ($written) { return @{ Written = $true; Failed = $false; Source = $Source; Percent = $Percent; Backlight = if ($Source -eq "back") { $true } else { $null }; Problem = "" } }

    $level = Read-StudioDisplayExternalLevel -MonitorPath $MonitorPath
    $level.Written = $false
    # An error on the way counts only if HDR has not changed.
    $level.Failed = [bool]($problem -and $level.Source -in "", $Source)
    if ($level.Failed) { $level.Problem = $problem }
    $level
}

# Reads the level of the built-in panel, together with the power plan that it belongs to and with whether the panel is
# lit, because a dark one may report something else. -Listen has Windows report every change from now on. These reports
# wait in the lane until the next reading, which takes them away.
function Read-StudioDisplayInternalLevel {
    param([switch]$Listen)

    $level = @{ Percent = $null; Levels = @(); Plan = ""; Lit = $null; Listening = $false; Problem = "" }
    if ($Listen) {
        try {
            if (-not (Get-EventSubscriber -SourceIdentifier $studioDisplayPanelEvent -ErrorAction SilentlyContinue)) {
                Register-WmiEvent -Namespace root\wmi -Class WmiMonitorBrightnessEvent -SourceIdentifier $studioDisplayPanelEvent | Out-Null
            }
            $level.Listening = $true
        }
        catch { $level.Problem = $_.Exception.Message }
    }
    Get-Event -SourceIdentifier $studioDisplayPanelEvent -ErrorAction SilentlyContinue | Remove-Event -ErrorAction SilentlyContinue
    try {
        $panel = Get-InternalPanelBrightness
        if ($panel) {
            $level.Percent = [int]$panel.Percent
            $level.Levels = @($panel.Levels)
        }
        $connection = Get-StudioDisplayConnectionSnapshot
        if ($connection.Known) { $level.Lit = [bool]$connection.InternalActive }
        $level.Plan = Get-ActivePowerPlan
    }
    catch { $level.Problem = $_.Exception.Message }
    $level
}

# Sets the level of the built-in panel, but only while the panel is lit and has its own level. Windows and
# SystemBrightnessMirror.ps1 take a change of a dark panel for a brightness key, and that would change the XDR.
function Write-StudioDisplayInternalLevel {
    param([int]$Percent)

    $result = @{ Written = $false; Failed = $false; Problem = "" }
    try {
        $connection = Get-StudioDisplayConnectionSnapshot
        if (-not ($connection.Known -and $connection.InternalActive)) { return $result }
        for ($try = 1; $true; $try++) {
            $held = Read-InternalPanelHold
            # The file is there only while it says something, so an empty one is just being written.
            if ($held.Count -or $try -eq 3 -or -not [IO.File]::Exists((Get-InternalPanelHoldPath))) { break }
            Start-Sleep -Milliseconds 40
        }
        if ($held[(Get-ActivePowerPlan)]) { return $result }
        Set-InternalPanelBrightness -Percent $Percent
        $result.Written = $true
    }
    catch {
        $result.Failed = $true
        $result.Problem = $_.Exception.Message
    }
    $result
}

# --- the tray's side

# Opens the lanes. The first work of a lane takes a while, because it reads the scripts, so the lanes do that right away.
function Initialize-StudioDisplayPanelData {
    param([Parameter(Mandatory = $true)][string]$Root)

    Initialize-StudioDisplayHdrSdrNative # Otherwise both lanes would compile the same type at the same time.
    $script:studioDisplayPanelData = @{
        Clock = [Diagnostics.Stopwatch]::StartNew()
        Connection = $null    # the last one that Windows could tell
        Round = 0             # goes up when the displays change and when a repair begins; earlier answers do not count then
        Shown = $false; Repairing = $false
        HdrSeen = $null       # what the last look of the automatic part said about HDR
        LidPresent = [bool](Test-StudioDisplayLidPresent)
        External = @{
            Work = $null      # what the lane does now: Handle, Kind, StartedAt, Round, Late
            Source = ""; Percent = $null; Readable = $null; Failed = $false
            SetAt = 0         # when the level was last set here or by a key; a reading that began earlier is out of date
            Choice = $null    # the level that the user has chosen, until it is written: Percent, Source, At, Sent
            Slide = $null     # the movement of the slider that is going on: Source, At, Void
            ReadAt = 0
        }
        # What the automatic part wants to know: whether the backlight of the XDR can be read.
        Look = @{ Ok = $null; At = [DateTime]::MinValue; Asked = $false; AskedAt = 0; Since = 0; AnsweredAt = -100; Late = $false }
        Request = $null; RequestAt = 0; Requests = 0
        Internal = @{
            Work = $null
            Reading = $null   # the last answer: Percent, Levels, Plan, Lit; Guess is where the mirror rests an unknown level
            EverRead = $false
            LitPercent = @{}  # power plan -> the last level that was read while the panel was lit
            Failed = $false; SetAt = 0
            Choice = $null
            Due = @(0)        # when the next readings are due
            Listening = $false; Reported = $false
            Lit = $null; LitAt = 0
            Plan = ""; PlanAt = 0
            Held = @{}; HeldStamp = $null; Hold = $null # what the mirror has noted, and what of it is for this power plan
            RestoreAt = 0
        }
    }
    foreach ($name in "External", "Internal") {
        Initialize-StudioDisplayLane -Name $name -Load @("StudioDisplayProcess.ps1", "StudioDisplayHid.ps1", "StudioDisplayPanelData.ps1" | ForEach-Object { Join-Path $Root $_ })
        Start-StudioDisplayPanelWork -Name $name -Kind "Open" -Script { }
    }
}

# Ends the reports of Windows and the lanes.
function Close-StudioDisplayPanelData {
    foreach ($name in "External", "Internal") { Close-StudioDisplayLane -Name $name }
    $script:studioDisplayPanelData = $null
}

# Seconds that no change of the clock can turn back.
function Get-StudioDisplayPanelSeconds { $script:studioDisplayPanelData.Clock.Elapsed.TotalSeconds }

function Start-StudioDisplayPanelWork {
    param(
        [Parameter(Mandatory = $true)][ValidateSet("External", "Internal")][string]$Name,
        [Parameter(Mandatory = $true)][string]$Kind,
        [Parameter(Mandatory = $true)][scriptblock]$Script,
        [hashtable]$Parameter = @{}
    )

    $data = $script:studioDisplayPanelData
    $data[$Name].Work = @{
        Kind = $Kind; StartedAt = Get-StudioDisplayPanelSeconds; Round = $data.Round; Late = $false; Parameter = $Parameter
        Handle = Start-StudioDisplayLaneWork -Name $Name -Script $Script -Parameter $Parameter
    }
}

# Takes in what the tray knows, collects answers and gives the lanes their next work. Connection is the last snapshot of
# the displays and Display the last look at the XDR; both may be missing.
function Update-StudioDisplayPanelData {
    param([AllowNull()][object]$Connection, [AllowNull()][object]$Display, [bool]$PanelShown, [bool]$Repairing)

    $data = $script:studioDisplayPanelData
    if (-not $data) { return }
    $external = $data.External
    $internal = $data.Internal
    $now = Get-StudioDisplayPanelSeconds

    if ($Repairing -ne $data.Repairing) {
        $data.Repairing = $Repairing
        if ($Repairing) {
            $data.Round++
            Clear-StudioDisplayLook
            if ($data.Request.State -eq "Running") { $data.Request.State = "Failed" }
        }
        $external.Choice = $external.Slide = $internal.Choice = $null
        $external.Failed = $internal.Failed = $false
        $external.ReadAt = 0
        $internal.Due += $now
    }
    if ($PanelShown -ne $data.Shown) {
        $data.Shown = $PanelShown
        $external.Failed = $internal.Failed = $false
        $external.ReadAt = 0
        $internal.Due = @(if ($PanelShown -or -not $internal.Reading) { $now })
    }

    if ($Connection.Known) {
        $before = $data.Connection
        $data.Connection = $Connection
        if ($Connection.Signature -ne $before.Signature) {
            $data.Round++
            $external.ReadAt = 0
            if (-not $Connection.StudioActive -or $Connection.StudioTargetKey -ne $before.StudioTargetKey) {
                # The XDR is dark, gone or another one, so nothing that was read counts any more.
                $external.Source = ""
                $external.Percent = $external.Readable = $external.Choice = $external.Slide = $null
                $external.Failed = $false
                Clear-StudioDisplayLook
            }
        }
        $lit = [bool]$Connection.InternalActive
        if ($lit -ne $internal.Lit) {
            if ($null -ne $internal.Lit) { $internal.Due += $now, ($now + $studioDisplaySettleSeconds) }
            $internal.Lit = $lit
            $internal.LitAt = $now
            $internal.Choice = $null
        }
    }
    # The tray switches HDR as well. The slider then sets something else, so there is no need to wait for the next second.
    if ($Display.HdrKnown -and $Display.HdrActive -ne $data.HdrSeen) {
        $data.HdrSeen = [bool]$Display.HdrActive
        $external.ReadAt = 0
    }

    Update-StudioDisplayInternalHold
    Step-StudioDisplayExternalLane
    Step-StudioDisplayInternalLane
}

# Returns copies of both levels for the panel. Percent is null where there is no number to show. Held means that the
# mirror has not put the panel back to its own level yet, and Unread that a lit panel does not tell its level.
function Get-StudioDisplayPanelLevels {
    $data = $script:studioDisplayPanelData
    if (-not $data) { return }
    $external = $data.External
    $shown = if ($external.Choice) { $external.Choice } else { $external }
    $own = Get-StudioDisplayInternalOwnLevel
    @{
        External = @{ Percent = $shown.Percent; Source = $shown.Source; Readable = $external.Readable; Failed = $external.Failed }
        Internal = @{
            # A lid proves that there is a panel, also while Windows does not show it. Without one, only its answer does.
            Exists = if ($data.LidPresent -or $data.Internal.EverRead) { $true } elseif ($data.Internal.Reading) { $false } else { $null }
            Percent = $own.Percent; Known = $null -ne $own.Percent; Failed = $data.Internal.Failed
            Held = [bool]$data.Internal.Hold; Unread = $own.Unread
            Levels = @($data.Internal.Reading.Levels) # the only ones that it has
        }
    }
}

# --- the XDR

# Sets the XDR to a level that the user chooses with the slider. Source is what the panel says the slider sets, "sdr" or
# "back". Only the latest level counts, and nothing waits for it. All levels up to the one with -End, or up to a pause of a
# second, belong to one movement of the slider. If HDR changes during it, the rest of the movement is dropped.
function Set-StudioDisplayExternalLevel {
    param(
        [Parameter(Mandatory = $true)][int]$Percent,
        [Parameter(Mandatory = $true)][ValidateSet("sdr", "back")][string]$Source,
        [switch]$End
    )

    $data = $script:studioDisplayPanelData
    if (-not $data -or $data.Repairing -or -not $data.Connection.StudioActive) { return }
    $external = $data.External
    $now = Get-StudioDisplayPanelSeconds
    if (-not $external.Slide -or $now - $external.Slide.At -gt 1) { $external.Slide = @{ Source = $Source; Void = $false } }
    $slide = $external.Slide
    $slide.At = $now
    if ($slide.Source -ne $Source) {
        $slide.Void = $true
        if ($external.Choice -and -not $external.Choice.Sent) { $external.Choice = $null }
    }
    if ($End) { $external.Slide = $null }
    if (-not $slide.Void) {
        $level = [Math]::Max(0, [Math]::Min(100, $Percent))
        if (-not $external.Choice -or $external.Choice.Percent -ne $level -or $external.Choice.Source -ne $Source) {
            $external.Choice = @{ Percent = $level; Source = $Source; At = $now; Sent = $false }
        }
        $external.Failed = $false
        $external.SetAt = $now
    }
    Step-StudioDisplayExternalLane
}

# Takes in what a key program reports about the XDR: To and Control as Send-StudioDisplayKeyNotice sends them. Returns the
# level to show, or -1 if the key could not set it.
function Receive-StudioDisplayKeyNotice {
    param([Parameter(Mandatory = $true)][int]$To, [int]$Control)

    $data = $script:studioDisplayPanelData
    $percent = $To
    if ($Control -eq 1 -and $To -ge 0) {
        try { $percent = Get-StudioDisplayLastingSdrPercent -Percent $To -MonitorPath "$($data.Connection.StudioMonitorDevicePath)" }
        catch { Write-Verbose "The note about a capture could not be read: $($_.Exception.Message)" }
    }
    if ($data) {
        $external = $data.External
        if ($To -lt 0) { $external.ReadAt = 0 }
        elseif (-not $external.Choice) {
            $external.Source = if ($Control -eq 1) { "sdr" } else { "back" }
            $external.Percent = $percent
            $external.Readable = $true
            $external.Failed = $false
            $external.SetAt = Get-StudioDisplayPanelSeconds
        }
    }
    $percent
}

# Tells whether the backlight of the XDR can be read. Ok is null while nobody knows, and false also when no answer has come
# for ten seconds. At is when that became known. Each call has it read again in the background, unless the answer is only
# two seconds old, and returns the last answer until then. -Fresh forgets that one, because the connection has changed.
function Get-StudioDisplayLookBrightness {
    param([switch]$Fresh)

    $data = $script:studioDisplayPanelData
    if (-not $data) { return @{ Ok = $null; At = [DateTime]::MinValue } }
    $look = $data.Look
    Step-StudioDisplayExternalLane
    if (-not $data.Repairing) {
        $now = Get-StudioDisplayPanelSeconds
        if ($Fresh) { Clear-StudioDisplayLook }
        if (-not $look.Asked -and $now - $look.AnsweredAt -ge 2) {
            $look.Asked = $true
            $look.AskedAt = $now
            $look.Late = $false
            Step-StudioDisplayExternalLane
        }
    }
    @{ Ok = $look.Ok; At = $look.At }
}

# Forgets what is known about the backlight. Whoever needs it has to ask again.
function Clear-StudioDisplayLook {
    $look = $script:studioDisplayPanelData.Look
    $look.Ok = $null
    $look.Asked = $false
    $look.AnsweredAt = -100
    $look.Since = Get-StudioDisplayPanelSeconds
}

# Has the level of the XDR read again, because the user has asked for it, and returns the record of that request.
function Request-StudioDisplayLum {
    $data = $script:studioDisplayPanelData
    if (-not $data) { return }
    if ($data.Request.State -eq "Running") { return $data.Request }
    $data.Requests++
    $possible = -not $data.Repairing -and $data.Connection.StudioActive
    $data.Request = @{ Id = $data.Requests; Goal = ""; State = if ($possible) { "Running" } else { "Failed" }; Reason = ""; At = Get-Date }
    $data.RequestAt = Get-StudioDisplayPanelSeconds
    $data.External.ReadAt = 0
    Step-StudioDisplayExternalLane
    $data.Request
}

# Collects the answer of the lane, if there is one, and gives it its next work: the level that the user has chosen, or a
# reading for whoever wants one. While the lane waits for the XDR, nothing else is sent.
function Step-StudioDisplayExternalLane {
    $data = $script:studioDisplayPanelData
    $external = $data.External
    $look = $data.Look
    $now = Get-StudioDisplayPanelSeconds

    if ($look.Asked -and -not $look.Late -and $now - $look.AskedAt -ge $studioDisplayAnswerSeconds) {
        $look.Late = $true
        $look.Ok = $false
        $look.At = Get-Date
    }
    if ($data.Request.State -eq "Running" -and $now - $data.RequestAt -ge $studioDisplayAnswerSeconds) { $data.Request.State = "Failed" }

    $work = $external.Work
    if ($work) {
        $answer = Receive-StudioDisplayLaneWork -Work $work.Handle
        if (-not $answer) {
            if ($now - $work.StartedAt -ge $studioDisplayAnswerSeconds) {
                if (-not $work.Late -and $work.Round -eq $data.Round) {
                    $external.Percent = $null
                    $external.Readable = $false
                }
                $work.Late = $true
                if ($external.Choice -and $now - $external.Choice.At -ge $studioDisplayAnswerSeconds) {
                    $external.Choice = $null
                    $external.Failed = $true
                }
            }
            return
        }
        $external.Work = $null
        if ($work.Round -ne $data.Round) { $external.ReadAt = 0 }
        elseif ($work.Kind -ne "Open") { Complete-StudioDisplayExternalWork -Work $work -Answer $answer }
    }

    if ($data.Repairing) { return } # An open USB interface can keep Windows from restarting the devices of the display.
    $lit = [bool]$data.Connection.StudioActive
    $monitor = "$($data.Connection.StudioMonitorDevicePath)"
    if ($external.Choice -and $lit) {
        $external.Choice.Sent = $true
        Start-StudioDisplayPanelWork -Name External -Kind "Write" -Parameter @{ Percent = $external.Choice.Percent; Source = $external.Choice.Source; Monitor = $monitor } -Script {
            param($Percent, $Source, $Monitor)
            Write-StudioDisplayExternalLevel -Percent $Percent -Source $Source -MonitorPath $Monitor
        }
    }
    elseif ($look.Asked -or ($lit -and (($data.Shown -and $now -ge $external.ReadAt) -or $data.Request.State -eq "Running"))) {
        $external.ReadAt = $now + 1
        Start-StudioDisplayPanelWork -Name External -Kind "Read" -Parameter @{ Monitor = $monitor; Backlight = [bool]$look.Asked } -Script {
            param($Monitor, $Backlight)
            Read-StudioDisplayExternalLevel -MonitorPath $Monitor -Backlight:$Backlight
        }
    }
}

function Complete-StudioDisplayExternalWork {
    param([Parameter(Mandatory = $true)][hashtable]$Work, [Parameter(Mandatory = $true)][object]$Answer)

    $data = $script:studioDisplayPanelData
    $external = $data.External
    $look = $data.Look
    $now = Get-StudioDisplayPanelSeconds
    # An error comes from the lane itself, for example because a script is damaged.
    $level = if ($Answer.Error) { @{ Source = ""; Percent = $null; Backlight = $false; Written = $false; Failed = $true; Problem = $Answer.Error.Message } } else { $Answer.Value }

    if ($null -ne $level.Backlight -and $Work.StartedAt -ge $look.Since) {
        $look.Ok = $level.Backlight
        $look.At = Get-Date
        $look.AnsweredAt = $now
        $look.Asked = $false
    }
    if ($Work.Kind -eq "Read" -and $data.Request.State -eq "Running" -and $Work.StartedAt -ge $data.RequestAt) {
        $data.Request.State = if ($null -ne $level.Percent) { "Done" } else { "Failed" }
        $data.Request.Reason = $level.Problem
    }

    if ($Work.Kind -eq "Write") {
        $source = $Work.Parameter.Source
        if (-not $level.Written -and -not $level.Failed) {
            # HDR has gone on or off, so what is left of this movement of the slider means nothing any more.
            if ($external.Slide.Source -eq $source) { $external.Slide.Void = $true }
            if ($external.Choice.Source -eq $source) { $external.Choice = $null }
        }
        elseif ($external.Choice.Sent) { $external.Choice = $null }
        if ($external.Choice) { return } # The user has chosen another level meanwhile, and that is written next.
        $external.Failed = [bool]$level.Failed
        $external.ReadAt = $now + 1
    }
    elseif ($external.Choice -or $Work.StartedAt -lt $external.SetAt) { return } # The level was set after this reading had begun.
    if ($level.Source) { $external.Source = $level.Source }
    $external.Percent = $level.Percent
    $external.Readable = $null -ne $level.Percent
}

# --- the built-in panel

# Sets the built-in panel to a level that the user chooses with its slider. A panel has its own steps, so the nearest one
# counts. Nothing is set while the panel is dark, while the mirror has not put it back yet or during a repair.
# The slider was let go, or it has changed under the hand of the user. What was set last stays, and what comes next belongs
# to another movement.
function Complete-StudioDisplayExternalSlide {
    $data = $script:studioDisplayPanelData
    if ($data) { $data.External.Slide = $null }
}

function Set-StudioDisplayInternalLevel {
    param([Parameter(Mandatory = $true)][int]$Percent)

    $data = $script:studioDisplayPanelData
    $internal = $data.Internal
    if (-not $data -or $data.Repairing -or -not $internal.Lit -or $internal.Hold -or $null -eq $internal.Reading.Percent) { return }
    $level = [Math]::Max(0, [Math]::Min(100, $Percent))
    $steps = $internal.Reading.Levels
    if ($steps -and $level -notin $steps) { $level = $steps | Sort-Object { [Math]::Abs($_ - $level) } | Select-Object -First 1 }
    $now = Get-StudioDisplayPanelSeconds
    if (-not $internal.Choice -or $internal.Choice.Percent -ne $level) { $internal.Choice = @{ Percent = $level; At = $now; Sent = $false } }
    $internal.Failed = $false
    $internal.SetAt = $now
    Step-StudioDisplayInternalLane
}

# Returns the level that the panel itself has, or null where nobody knows it. While only the XDR is lit, the mirror may
# rest the dark panel a little away from 0% and 100% and note its own level.
function Get-StudioDisplayInternalOwnLevel {
    $internal = $script:studioDisplayPanelData.Internal
    $reading = $internal.Reading
    $hold = $internal.Hold
    $percent = $reading.Percent
    $unread = $false
    if ($internal.Choice) { $percent = $internal.Choice.Percent }
    elseif ($internal.Lit -and $hold) { $percent = $hold.Own }
    elseif ($reading -and $null -eq $percent) {
        if ($internal.Lit) { $unread = $true } elseif ($hold) { $percent = $hold.Own }
    }
    elseif ($hold) {
        # Any other level was chosen while the panel was dark.
        if (-not $reading -or $reading.Lit -or $percent -in 0, $hold.Resting) { $percent = $hold.Own }
    }
    elseif ($reading -and -not $reading.Lit) {
        # A panel can report 0% on going dark. And if the mirror does not know the level, it rests the panel at a guess.
        if ($percent -eq 0) { $percent = $null }
        elseif ($percent -eq $reading.Guess) { $percent = $internal.LitPercent[$reading.Plan] }
    }
    @{ Percent = $percent; Unread = $unread }
}

# Returns the level at which SystemBrightnessMirror.ps1 rests a dark panel whose own level it does not know.
function Get-StudioDisplayGuessedLevel {
    param([int[]]$Levels)

    $margin = [Math]::Max(15, [Math]::Ceiling(100 / [Math]::Max(1, $Levels.Count - 1)))
    $Levels | Where-Object { $_ -ge $margin -and $_ -le 100 - $margin } |
        Sort-Object { [Math]::Abs($_ - $studioDisplayUnknownPanelPercent) } | Select-Object -First 1
}

# Follows what the mirror has noted and the power plan that decides which note counts. If the mirror does not run, nobody
# puts a lit panel back to its own level, so that is done here, once the level has settled.
function Update-StudioDisplayInternalHold {
    $data = $script:studioDisplayPanelData
    $internal = $data.Internal
    $now = Get-StudioDisplayPanelSeconds
    try {
        $path = Get-InternalPanelHoldPath
        $stamp = [IO.File]::GetLastWriteTimeUtc($path) # a time long ago if there is no file
        if ($stamp -ne $internal.HeldStamp) {
            $internal.Held = Read-InternalPanelHold
            # The file is there only while it says something. An empty one is just being written, so it is read again.
            $internal.HeldStamp = if ($internal.Held.Count -or -not [IO.File]::Exists($path)) { $stamp } else { $null }
        }
        if (-not $data.Shown -and -not ($internal.Lit -and $internal.Held.Count)) {
            $internal.Hold = $null
            return
        }
        $plan = Get-ActivePowerPlan
    }
    catch { return } # The next call finds out.

    if ($plan -ne $internal.Plan) {
        if ($internal.Plan) { $internal.Due += $now, ($now + $studioDisplaySettleSeconds) }
        $internal.Plan = $plan
        $internal.PlanAt = $now
    }
    $hold = $internal.Held[$plan]
    if ($internal.Hold -and -not $hold) { $internal.Due += $now } # The mirror has just put the level back.
    $internal.Hold = $hold
    if ($hold -and $internal.Lit) { $internal.Choice = $null }
}

# Collects the answer of the lane, if there is one, and gives it its next work: the level that the user has chosen, the
# panel's own level that nobody else puts back, or a reading.
function Step-StudioDisplayInternalLane {
    $data = $script:studioDisplayPanelData
    $internal = $data.Internal
    $now = Get-StudioDisplayPanelSeconds

    $work = $internal.Work
    if ($work) {
        $answer = Receive-StudioDisplayLaneWork -Work $work.Handle
        if (-not $answer) {
            if ($now - $work.StartedAt -ge $studioDisplayAnswerSeconds) {
                if (-not $work.Late) { $internal.Reading = @{ Percent = $null; Levels = @(); Plan = $internal.Plan; Lit = $internal.Lit } }
                $work.Late = $true
                if ($internal.Choice -and $now - $internal.Choice.At -ge $studioDisplayAnswerSeconds) {
                    $internal.Choice = $null
                    $internal.Failed = $true
                }
            }
            return
        }
        $internal.Work = $null
        Complete-StudioDisplayInternalWork -Work $work -Answer $answer
    }

    if ($data.Repairing) { return }
    if ($data.Shown -and $internal.Listening -and -not $internal.Reported -and (Get-StudioDisplayLaneEventCount -Name Internal)) {
        # A brightness key moves a dark panel for a moment, and the mirror puts it back.
        $internal.Reported = $true
        $internal.Due += $now + $(if ($internal.Lit) { 0 } else { 1 })
    }

    $held = $internal.Hold -and $internal.Lit -and $now -ge $internal.RestoreAt -and
        $now - $internal.LitAt -ge $studioDisplaySettleSeconds -and $now - $internal.PlanAt -ge $studioDisplaySettleSeconds
    $isDue = @($internal.Due | Where-Object { $_ -le $now }).Count -gt 0
    if ($internal.Choice) {
        $internal.Choice.Sent = $true
        Start-StudioDisplayPanelWork -Name Internal -Kind "Write" -Parameter @{ Percent = $internal.Choice.Percent } -Script {
            param($Percent)
            Write-StudioDisplayInternalLevel -Percent $Percent
        }
    }
    elseif ($held -and -not (Test-StudioDisplayWorker -Name SystemBrightnessMirror)) {
        $internal.RestoreAt = $now + 30
        Start-StudioDisplayPanelWork -Name Internal -Kind "Restore" -Script { Restore-InternalPanelBrightness }
    }
    elseif ($isDue -and ($data.Shown -or -not $internal.Reading)) {
        $internal.Due = @($internal.Due | Where-Object { $_ -gt $now })
        $internal.Reported = $false
        Start-StudioDisplayPanelWork -Name Internal -Kind "Read" -Parameter @{ Listen = $data.Shown } -Script {
            param($Listen)
            Read-StudioDisplayInternalLevel -Listen:$Listen
        }
    }
    elseif (-not $data.Shown -and $internal.Listening) {
        $internal.Listening = $false
        Start-StudioDisplayPanelWork -Name Internal -Kind "Quiet" -Script {
            Unregister-Event -SourceIdentifier $studioDisplayPanelEvent -ErrorAction SilentlyContinue
            Get-Event -SourceIdentifier $studioDisplayPanelEvent -ErrorAction SilentlyContinue | Remove-Event -ErrorAction SilentlyContinue
        }
    }
}

function Complete-StudioDisplayInternalWork {
    param([Parameter(Mandatory = $true)][hashtable]$Work, [Parameter(Mandatory = $true)][object]$Answer)

    $data = $script:studioDisplayPanelData
    $internal = $data.Internal
    $now = Get-StudioDisplayPanelSeconds
    $value = $Answer.Value
    switch ($Work.Kind) {
        "Write" {
            if ($internal.Choice -and -not $internal.Choice.Sent) { return } # The user has moved on, and that is written next.
            $internal.Choice = $null
            $internal.Failed = [bool]($Answer.Error -or $value.Failed)
            if ($value.Written) {
                $internal.Reading = @{ Percent = $Work.Parameter.Percent; Levels = $internal.Reading.Levels; Plan = $internal.Plan; Lit = $true }
                $internal.LitPercent[$internal.Plan] = $Work.Parameter.Percent
                $internal.Due += $now + 1
            }
            else { $internal.Due += $now }
        }
        "Restore" { $internal.Due += $now }
        "Read" {
            if ($Answer.Error) { $value = @{ Percent = $null; Levels = @(); Plan = $internal.Plan; Lit = $internal.Lit; Listening = $false } }
            $internal.Listening = [bool]$value.Listening
            if ($Work.Round -ne $data.Round) {
                $internal.Due += $now
                return
            }
            if ($internal.Choice -or $Work.StartedAt -lt $internal.SetAt) { return }
            $internal.Reading = $value
            if ($null -ne $value.Percent) {
                $internal.EverRead = $true
                $value.Guess = Get-StudioDisplayGuessedLevel -Levels $value.Levels
                if ($value.Lit -and -not $internal.Hold) { $internal.LitPercent[$value.Plan] = $value.Percent }
            }
            # Without its reports, and while it does not tell its level, a lit panel is asked again from time to time.
            if ($internal.Lit -and ($null -eq $value.Percent -or -not $value.Listening)) { $internal.Due += $now + 5 }
        }
    }
}
