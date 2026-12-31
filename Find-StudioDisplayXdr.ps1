[CmdletBinding()]
param([string]$LogPath)

# Has Windows look for the XDR again, for 45 seconds at most. It changes neither the layout nor the display. This can help
# when the cable is in and no picture comes, or when Windows no longer shows the display at all.
# There are two ways to look. The graphics drivers can be asked by everybody. A search for new devices, which also finds
# a display whose USB4 router got lost, needs administrator rights and is left out without them.
# The search holds the mutex of the repairs, so that no repair changes meanwhile what it is looking for.
# Exit codes: 0 Windows shows the display, 2 it still does not, 8 a repair or another search is under way.

$scriptRoot = $PSScriptRoot
. (Join-Path $scriptRoot "StudioDisplayProcess.ps1")
. (Join-Path $scriptRoot "StudioDisplayState.ps1")
. (Join-Path $scriptRoot "StudioDisplayHid.ps1")
$ErrorActionPreference = "Continue" # StudioDisplayHid.ps1 sets it to Stop.
$limitSeconds = 45

if (-not $LogPath) {
    New-Item -ItemType Directory -Force -Path (Join-Path $scriptRoot "reports") -ErrorAction SilentlyContinue | Out-Null
    $LogPath = Join-Path $scriptRoot "reports\StudioDisplayXdrSearch.log"
}

function Write-SearchLog {
    param([string]$Message)

    $line = "{0} {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"), $Message
    Write-Host $line
    Add-StudioDisplayLogLine -Path $LogPath -Line $line
}

# Asks every graphics driver which displays are connected. It returns before the drivers have answered.
function Invoke-DisplayPoll {
    if (-not ("StudioDisplay.DisplayPoll" -as [type])) {
        Add-Type -Namespace StudioDisplay -Name DisplayPoll -MemberDefinition @"
[StructLayout(LayoutKind.Sequential)]
public struct Request { public uint Adapter; public uint Flags; }

[DllImport("gdi32.dll")]
public static extern int D3DKMTPollDisplayChildren(ref Request request);
"@
    }
    $request = New-Object StudioDisplay.DisplayPoll+Request
    # Only ways that a lit display does not notice (1), all adapters (8), and also the connectors that report a new display
    # by themselves (16): such a report is what may have got lost.
    $request.Flags = 1 + 8 + 16
    return [StudioDisplay.DisplayPoll]::D3DKMTPollDisplayChildren([ref]$request)
}

function Start-DisplaySearch {
    try { Write-SearchLog ("Asked the graphics drivers for their displays: 0x{0:X8}." -f (Invoke-DisplayPoll)) }
    catch { Write-SearchLog "The graphics drivers could not be asked: $($_.Exception.Message)" }
    if (-not (Test-IsAdministrator)) { return }
    try {
        $result = Invoke-StudioDisplayPnpUtil -Arguments "/scan-devices" -TimeoutSeconds 15
        Write-SearchLog "Searched for new devices: $($result.ExitCode). $($result.Output -join ' ')"
    }
    catch { Write-SearchLog "The search for new devices could not start: $($_.Exception.Message)" }
}

$mutex = [Threading.Mutex]::new($false, "StudioDisplayXdrTargetRefresh")
try { $owned = $mutex.WaitOne(500) }
catch [Threading.AbandonedMutexException] { $owned = $true }
if (-not $owned) {
    $mutex.Dispose()
    Write-SearchLog "A repair or another search is under way."
    exit 8
}
$exitCode = 2
try {
    $connection = Get-StudioDisplayConnectionSnapshot
    Write-SearchLog "The search begins. picture=$($connection.StudioAvailable) usb=$($connection.UsbPresent) displays=$($connection.Signature)"
    $since = $lookedAt = Get-Date
    Start-DisplaySearch
    $samples = 0
    $again = $false
    while ($true) {
        $now = Get-Date
        if ([Math]::Abs(($now - $lookedAt).TotalSeconds) -gt 30) { $since = $now } # The PC has slept.
        $lookedAt = $now
        $connection = Get-StudioDisplayConnectionSnapshot
        # Windows reports a display piece by piece, so it has to be there twice.
        $samples = if ($connection.StudioAvailable) { $samples + 1 } else { 0 }
        if ($samples -ge 2) { $exitCode = 0; break }
        $seconds = ($now - $since).TotalSeconds
        if ($seconds -ge $limitSeconds) { break }
        if ($seconds -ge 25 -and $samples -eq 0 -and -not $again) {
            # The display itself may have needed a while. The rest of the time is enough for a second search.
            $again = $true
            Start-DisplaySearch
        }
        Start-Sleep -Seconds 1
    }
    Write-SearchLog "The search ends with code $exitCode. picture=$($connection.StudioAvailable) usb=$($connection.UsbPresent) displays=$($connection.Signature)"
}
catch { Write-SearchLog "The search has failed: $($_.Exception.Message)" }
finally {
    $mutex.ReleaseMutex()
    $mutex.Dispose()
}
exit $exitCode
