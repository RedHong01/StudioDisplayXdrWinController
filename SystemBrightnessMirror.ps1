[CmdletBinding()]
param(
    [switch]$EnableLogging,
    [ValidateRange(0,100)]
    [int]$StepPercent # 0: as the user has set it in the panel
)

# Turns the built-in keyboard's brightness keys into XDR brightness steps while only the XDR is lit.
# Windows reports those keys solely as a change of the built-in panel's level. This worker takes the
# direction of the change, puts the panel's level back and steps the XDR. It never copies one display's
# level to the other, and it leaves the XDR alone while the built-in panel is lit.
# The tray keeps this worker running, and this worker the tray: one that is gone without having left is started again.

$ErrorActionPreference = "Stop"

$mirrorRoot = $PSScriptRoot
$pidFile = Join-Path $mirrorRoot "SystemBrightnessMirror.pid"
$logPath = Join-Path $mirrorRoot "SystemBrightnessMirror.log"
$mutexName = "StudioDisplaySystemBrightnessMirror"
$coordinationRoot = Join-Path $env:LOCALAPPDATA "StudioDisplayTools\Shared"
$suppressionFile = Join-Path $coordinationRoot "BrightnessKeySuppression.txt"
$pollIntervalMilliseconds = 300
$rawInputGraceMilliseconds = 100
$settleSeconds = 3
$planLevelMilliseconds = 100
$panelSearchSeconds = 30
$unknownPanelPercent = 70
$brightnessEventSource = 'StudioDisplayInternalBrightness'
$reportedProblems = @{}
$traySeconds = 5
$traySeen = @{}

Add-Type -AssemblyName System.Management
. (Join-Path $mirrorRoot "StudioDisplayProcess.ps1")
. (Join-Path $mirrorRoot "StudioDisplayState.ps1")
. (Join-Path $mirrorRoot "StudioDisplaySettings.ps1")
. (Join-Path $mirrorRoot "StudioDisplayHid.ps1")

function Write-Log {
    param([string]$Message)
    if ($EnableLogging) { Add-StudioDisplayLogLine -Path $logPath -Line "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff') $Message" }
}

# A problem that repeats every second is one log line, not one per attempt.
function Write-Problem {
    param([string]$Topic, [string]$Message)

    if ($reportedProblems[$Topic] -ne $Message) {
        $reportedProblems[$Topic] = $Message
        Write-Log $Message
    }
}

# Direction of a key press that the key bridge has just applied itself, or nothing.
function Get-SuppressedDirection {
    if (-not (Test-Path -LiteralPath $suppressionFile)) { return }
    try {
        $stamp, $direction = [string](Get-Content -LiteralPath $suppressionFile -TotalCount 1) -split '\|', 2
        $age = [DateTime]::UtcNow - [DateTime]::Parse($stamp, $null, [System.Globalization.DateTimeStyles]::RoundtripKind)
        if ($direction -and $age.TotalMilliseconds -le 1200) { return $direction.Trim() }
    }
    catch { Write-Problem "marker" "The key bridge's marker could not be read: $($_.Exception.Message)" }
}

# Signed number of key presses that explains a change to $Level from one of the previous levels, or 0. If two of
# them explain it equally well, the later one in the list counts.
# Windows moves a panel with 1% levels by 10 per press, less only on reaching 0 or 100, and a coarser
# panel by one level. A slider or a power plan switch gives other sizes.
function Get-BrightnessKeyStep {
    param([int]$Level, [object[]]$Previous, [int]$LevelCount)

    $best = 0
    foreach ($from in $Previous) {
        if ($null -eq $from) { continue }
        $change = $Level - [int]$from
        $size = [Math]::Abs($change)
        $presses = 0
        if ($LevelCount -gt 1 -and $LevelCount -lt 100) {
            if ($size -le [Math]::Max(10, [Math]::Ceiling(100 / ($LevelCount - 1)))) { $presses = 1 }
        }
        elseif ($size % 10 -eq 0 -and $size -le 30) { $presses = $size / 10 }
        elseif ($size -lt 10 -and $Level -in 0, 100) { $presses = 1 }

        $step = [Math]::Sign($change) * $presses
        if ($step -ne 0 -and ($best -eq 0 -or [Math]::Abs($step) -le [Math]::Abs($best))) { $best = $step }
    }
    $best
}

function New-BrightnessState {
    @{
        Plan = $null              # active power plan
        XdrOwnsKeys = $null
        Instance = $null          # WMI instance name and levels of the built-in panel
        Levels = @()
        Rest = $null              # level that the built-in panel returns to after a key press
        Seen = $null              # last level that Windows reported or this worker wrote
        Replaced = $null          # level that the last write replaced, until Windows reports that write
        SettledAt = [DateTime]::MinValue
        PanelWasLit = $false
        Held = Read-InternalPanelHold
    }
}

function Read-PanelLevel {
    param([Parameter(Mandatory = $true)][hashtable]$State)

    try {
        $panel = Get-InternalPanelBrightness
        $reportedProblems.Remove("panel read")
    }
    catch {
        Write-Problem "panel read" "Built-in panel brightness is not available: $($_.Exception.Message)"
        return
    }
    if (-not $panel) { return }
    $State.Instance = $panel.InstanceName
    $State.Levels = @($panel.Levels)
    $panel.Percent
}

function Set-PanelRest {
    param([Parameter(Mandatory = $true)][hashtable]$State, [Parameter(Mandatory = $true)][int]$Percent)

    try {
        Set-InternalPanelBrightness -Percent $Percent
        $reportedProblems.Remove("panel write")
        $State.Replaced = $State.Seen
        $State.Seen = $Percent
        $State.Rest = $Percent
        return $true
    }
    catch {
        Write-Problem "panel write" "Could not set the built-in panel to $Percent%: $($_.Exception.Message)"
        # The next press then starts from wherever Windows left the level.
        $State.Rest = $State.Seen
        return $false
    }
}

# Keeps a dark built-in panel at a level from which a key press can still move it both ways.
function Update-PanelHold {
    param([Parameter(Mandatory = $true)][hashtable]$State)

    # One press moves the level by 10. With 15 points to go, a level that Windows itself puts back to 0% or 100%
    # does not look like a press.
    $margin = [Math]::Max(15, [Math]::Ceiling(100 / [Math]::Max(1, $State.Levels.Count - 1)))
    if ($State.Rest -ge $margin -and $State.Rest -le 100 - $margin) { return }

    # At 0% with the panel dark since this worker started, nobody can have chosen the level by looking at it, unless
    # an earlier worker has saved it as the panel's own. A guess is not saved, because putting it back would replace
    # the level that Windows itself gives the panel when it is lit.
    $unknown = $State.Rest -eq 0 -and -not $State.PanelWasLit -and $State.Held[$State.Plan].Own -ne 0
    $own = if ($unknown) { $unknownPanelPercent } else { $State.Rest }
    $resting = $State.Levels | Where-Object { $_ -ge $margin -and $_ -le 100 - $margin } |
        Sort-Object { [Math]::Abs($_ - $own) } | Select-Object -First 1
    if ($null -eq $resting) { return }

    # Saved first, so that a crash after the write cannot lose the panel's own level.
    if ($unknown) { $State.Held.Remove($State.Plan) }
    else { $State.Held[$State.Plan] = @{ Own = $own; Resting = $resting } }
    Save-InternalPanelHold -Held $State.Held
    if (Set-PanelRest -State $State -Percent $resting) {
        Write-Log "Built-in panel is dark; it rests at $resting%. Its own level is $(if ($unknown) { "not known" } else { "$own%" })."
    }
    else {
        $State.Held.Remove($State.Plan)
        Save-InternalPanelHold -Held $State.Held
        $State.SettledAt = [DateTime]::UtcNow.AddSeconds($panelSearchSeconds)
    }
}

function Invoke-XdrBrightnessStep {
    param([Parameter(Mandatory = $true)][int]$Presses)

    # Give the Raw Input worker first chance to pair this press with its WMI event.
    Start-Sleep -Milliseconds $rawInputGraceMilliseconds
    $direct = Get-SuppressedDirection
    if (($Presses -gt 0 -and $direct -eq "up") -or ($Presses -lt 0 -and $direct -eq "down")) {
        Write-Log "Brightness key ignored because a direct key step already handled this direction."
        return
    }

    try {
        $step = Step-StudioDisplayBrightness -Change ($Presses * $(if ($StepPercent) { $StepPercent } else { Get-StudioDisplayKeyStep -Root $mirrorRoot }))
        $reportedProblems.Remove("xdr")
        if ($step.To -ne $step.From) {
            Write-Log "Studio Display $($step.Control) brightness changed from $($step.From)% to $($step.To)% by a brightness key."
        }
    }
    catch {
        Write-Problem "xdr" "Studio Display brightness key step failed: $($_.Exception.Message)"
    }
}

# One pass over the levels that Windows reported since the last one.
function Invoke-BrightnessCycle {
    param(
        [Parameter(Mandatory = $true)][hashtable]$State,
        [int[]]$Levels = @()
    )

    $now = [DateTime]::UtcNow
    $plan = Get-ActivePowerPlan
    $xdrOwnsKeys = Test-StudioDisplayOwnsBrightnessKeys -Previous ([bool]$State.XdrOwnsKeys)
    $samePlan = $plan -eq $State.Plan
    $goesDark = $xdrOwnsKeys -and -not $State.XdrOwnsKeys
    $reported = $true
    if (-not $samePlan -or $xdrOwnsKeys -ne $State.XdrOwnsKeys) {
        if ($xdrOwnsKeys -ne $State.XdrOwnsKeys) {
            Write-Log $(if ($xdrOwnsKeys) { "Brightness keys control the Studio Display XDR." }
                else { "Brightness keys control the built-in panel; the Studio Display XDR keeps its own level." })
        }
        $State.Plan = $plan
        $State.XdrOwnsKeys = $xdrOwnsKeys
        # Some programs switch the power plan for a fraction of a second, and a panel that lights up can get its
        # stored level late. Let the level settle before judging it. The level of a panel that goes dark is known.
        if (-not $samePlan -or -not $xdrOwnsKeys) { $State.SettledAt = $now.AddSeconds($settleSeconds) }
        if ($Levels.Count -eq 0) {
            if (-not $samePlan) {
                # The level follows the power plan a moment later. Its event is not a key press.
                Start-Sleep -Milliseconds $planLevelMilliseconds
                Receive-PanelLevels -State $State | Out-Null
            }
            # Nor is a change that nobody has reported.
            $Levels = @(Read-PanelLevel -State $State)
            $reported = $false
        }
    }

    $presses = 0
    foreach ($level in $Levels) {
        if ($null -ne $State.Replaced -and $level -eq $State.Rest) {
            $State.Replaced = $null
            $State.Seen = $level
            continue
        }
        if ($level -eq $State.Seen) { continue }

        $step = 0
        # A panel can report 0% on going dark. From 10%, 20% or 30%, that looks like a key.
        if ($xdrOwnsKeys -and $samePlan -and $reported -and -not ($goesDark -and $level -eq 0)) {
            $step = Get-BrightnessKeyStep -Level $level -Previous @($State.Seen, $State.Replaced) -LevelCount $State.Levels.Count
        }
        $known = $null -ne $State.Seen
        $State.Seen = $level
        if ($step -ne 0) {
            $presses += $step
            continue
        }

        $State.Replaced = $null
        # A panel that reports 0% on going dark has not been set to 0%.
        if ($level -eq 0 -and $known -and $xdrOwnsKeys -and $samePlan) { continue }
        if ($known -and $xdrOwnsKeys) { Write-Log "Built-in panel went to $level% without a brightness key; the Studio Display XDR keeps its level." }
        $State.Rest = $level
        $State.SettledAt = $now.AddSeconds($settleSeconds)
    }

    if (-not $xdrOwnsKeys) {
        $State.PanelWasLit = $true
        $hold = $State.Held[$plan]
        # Windows has already put it back to its own level, so there is nothing to wait for.
        if ($hold -and $State.Rest -eq $hold.Own) { $State.SettledAt = $now }
        if ($hold -and $null -ne $State.Rest -and ($State.Rest -eq $hold.Resting -or $now -ge $State.SettledAt)) {
            $restored = Restore-InternalPanelBrightness
            $State.Held = Read-InternalPanelHold
            if ($null -ne $restored) {
                # Windows reports nothing if it had put the level back itself just before.
                $State.Rest = $State.Seen = $restored
                Write-Log "Built-in panel is back at its own $restored%."
            }
        }
        # Windows can give a lit panel its stored level without an event, so look once when the level has settled.
        if ($State.SettledAt -ne [DateTime]::MinValue -and $now -ge $State.SettledAt) {
            $State.SettledAt = [DateTime]::MinValue
            $level = Read-PanelLevel -State $State
            if ($null -ne $level) { $State.Rest = $State.Seen = $level }
        }
        return
    }

    # The panel comes first, so that a held key keeps finding room to move the level. It gets one write at most: from
    # 5% or 95%, the reports of two would look like a key. Its own level is known if it is the saved one, so there is
    # nothing to wait for then.
    if ($null -ne $State.Rest -and ($now -ge $State.SettledAt -or $State.Rest -eq $State.Held[$plan].Own)) { Update-PanelHold -State $State }
    if ($State.Seen -ne $State.Rest) { Set-PanelRest -State $State -Percent $State.Rest | Out-Null }
    if ($presses -ne 0) { Invoke-XdrBrightnessStep -Presses $presses }
}

function Receive-PanelLevels {
    param([Parameter(Mandatory = $true)][hashtable]$State)

    # Every queued change counts: several presses can arrive together.
    foreach ($queued in @(Get-Event -SourceIdentifier $brightnessEventSource -ErrorAction SilentlyContinue | Sort-Object EventIdentifier)) {
        Remove-Event -EventIdentifier $queued.EventIdentifier -ErrorAction SilentlyContinue
        $change = $queued.SourceEventArgs.NewEvent
        if (-not $change.Active) { continue }
        if ($change.InstanceName -ne $State.Instance) { Read-PanelLevel -State $State | Out-Null }
        if ($change.InstanceName -eq $State.Instance) { [int]$change.Brightness }
    }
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
    try {
        Register-WmiEvent -Namespace root\wmi -Class WmiMonitorBrightnessEvent -SourceIdentifier $brightnessEventSource | Out-Null
        $registeredBrightnessEvents = $true
    }
    catch {
        Write-Log "Windows brightness event subscription failed; falling back to polling: $($_.Exception.Message)"
    }

    $state = New-BrightnessState
    $nextPanelSearch = [DateTime]::UtcNow.AddSeconds($panelSearchSeconds)
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $nextTrayLook = 0
    Write-Log "System brightness mirror started; one brightness key press is $(if ($StepPercent) { $StepPercent } else { Get-StudioDisplayKeyStep -Root $mirrorRoot })% on the Studio Display XDR."
    while ($true) {
        try {
            $levels = @(if ($registeredBrightnessEvents) {
                Receive-PanelLevels -State $state
            }
            elseif ($state.Instance) {
                Read-PanelLevel -State $state
            })
            if (-not $state.Instance -and [DateTime]::UtcNow -ge $nextPanelSearch) {
                $nextPanelSearch = [DateTime]::UtcNow.AddSeconds($panelSearchSeconds)
                $levels = @(Read-PanelLevel -State $state)
            }
            Invoke-BrightnessCycle -State $state -Levels $levels
            $reportedProblems.Remove("cycle")
        }
        catch {
            Write-Problem "cycle" "Brightness key handling failed: $($_.Exception.Message)"
        }
        try {
            if ($clock.Elapsed.TotalSeconds -ge $nextTrayLook) {
                $nextTrayLook = $clock.Elapsed.TotalSeconds + $traySeconds
                if (Restore-StudioDisplayTray -Root $mirrorRoot -Seen $traySeen) { Write-Log "The tray was gone without having left. It is started again." }
            }
        }
        catch {
            Write-Problem "tray" "The tray could not be started again: $($_.Exception.Message)"
        }

        if ($registeredBrightnessEvents) {
            # A key press ends the wait at once. The time limit is for the lid and the power plan.
            Wait-Event -SourceIdentifier $brightnessEventSource -Timeout 2 | Out-Null
        }
        else {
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
