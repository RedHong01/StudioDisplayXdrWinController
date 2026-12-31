# Slow work next to the tray's thread. That thread draws the panel, so it must not wait for a device, for WMI, for a
# program to end or for the user's answer to Windows. Work runs in lanes. A lane does one thing at a time, so what
# blocks one of them, such as the brightness of the built-in panel, does not hold up the others.

$script:studioDisplayLanes = @{}

# Prepares a lane. -Load names the scripts whose functions its work needs; its first work reads them.
function Initialize-StudioDisplayLane {
    param([Parameter(Mandatory = $true)][string]$Name, [string[]]$Load = @())

    $read = foreach ($path in $Load) { "    . '$($path.Replace("'", "''"))'" }
    $script:studioDisplayLanes[$Name] = @{
        Runspace = $null
        Handle = $null
        # All of it runs in the global scope of the lane, where the functions stay for the next work.
        Begin = (@('param($LaneParameter)', 'if (-not $laneReady) {', '    $ErrorActionPreference = "Stop"') + $read + '    $laneReady = $true', '}') -join "`n"
    }
}

function Test-StudioDisplayLaneFree {
    param([Parameter(Mandatory = $true)][string]$Name)

    $handle = $script:studioDisplayLanes[$Name].Handle
    -not $handle -or $handle.IsCompleted
}

# Starts work in a free lane and returns it. The script block runs in another runspace: it sees its parameters and the
# functions that -Load has read, but no variable of the caller, and it must not touch what the tray's thread owns.
function Start-StudioDisplayLaneWork {
    param(
        [Parameter(Mandatory = $true)][string]$Name,
        [Parameter(Mandatory = $true)][scriptblock]$Script,
        [hashtable]$Parameter = @{}
    )

    $lane = $script:studioDisplayLanes[$Name]
    if (-not $lane) { throw "There is no lane $Name." }
    if (-not (Test-StudioDisplayLaneFree -Name $Name)) { throw "The lane $Name is still at work." }
    if (-not $lane.Runspace) {
        $lane.Runspace = [RunspaceFactory]::CreateRunspace()
        $lane.Runspace.ApartmentState = "STA" # as Windows wants it from a program that asks for approval
        $lane.Runspace.ThreadOptions = "ReuseThread"
        $lane.Runspace.Open()
    }
    $shell = [PowerShell]::Create()
    $shell.Runspace = $lane.Runspace
    [void]$shell.AddScript("$($lane.Begin)`n& {$Script} @LaneParameter", $false).AddArgument($Parameter)
    $lane.Handle = $shell.BeginInvoke()
    [pscustomobject]@{ Lane = $Name; StartedAt = (Get-Date); Shell = $shell; Handle = $lane.Handle }
}

# Returns nothing while the work goes on. After that it returns, once, the Value of the work and the Error that ended
# it, or $null.
function Receive-StudioDisplayLaneWork {
    param([Parameter(Mandatory = $true)][object]$Work)

    if (-not $Work.Handle.IsCompleted) { return }
    $value = $problem = $null
    try {
        $value = @($Work.Shell.EndInvoke($Work.Handle))
        if ($value.Count -le 1) { $value = $value[0] }
    }
    catch {
        # PowerShell wraps the error of the work, that of a method which the work called, and that of a cmdlet.
        $problem = $_.Exception
        while ($problem -is [System.Management.Automation.RuntimeException]) {
            $cause = if ($problem -is [System.Management.Automation.ActionPreferenceStopException]) { $problem.ErrorRecord.Exception } else { $problem.InnerException }
            if (-not $cause) { break }
            $problem = $cause
        }
    }
    $Work.Shell.Dispose()
    [pscustomobject]@{ Value = $value; Error = $problem }
}

# Tells how many events wait in a lane. Its work can subscribe to events of Windows, which then arrive while the lane is
# idle. To ask for their number does not wait for the lane and takes nothing away.
function Get-StudioDisplayLaneEventCount {
    param([Parameter(Mandatory = $true)][string]$Name)

    $runspace = $script:studioDisplayLanes[$Name].Runspace
    if ($runspace) { $runspace.Events.ReceivedEvents.Count } else { 0 }
}

# Closes a lane, which also ends what its work has subscribed to. Nothing can break off work that waits for a device, and
# such a lane keeps the whole process alive. Whoever wants to end asks Test-StudioDisplayLaneFree first.
function Close-StudioDisplayLane {
    param([Parameter(Mandatory = $true)][string]$Name)

    $lane = $script:studioDisplayLanes[$Name]
    if (-not $lane) { return }
    if ($lane.Runspace -and (Test-StudioDisplayLaneFree -Name $Name)) { $lane.Runspace.Dispose() }
    $script:studioDisplayLanes.Remove($Name)
}
