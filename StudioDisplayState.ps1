# State files and logs shared by the tray, the automatic repair and the repair itself.

# Returns the parsed file, or nothing if it is missing, unreadable or was never written out. A crash of Windows
# can leave a file full of zero bytes behind.
function Read-StudioDisplayStateFile {
    param([Parameter(Mandatory = $true)][string]$Path)

    $state = $null
    if (-not [IO.File]::Exists($Path)) { return }
    try {
        # Sharing the file with everyone keeps this reader out of a writer's way.
        $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]"ReadWrite, Delete")
        try { $text = (New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)).ReadToEnd() }
        finally { $stream.Dispose() }
        $text = $text.Trim([char[]]@(0, 9, 10, 13, 32))
        if ($text) { $state = $text | ConvertFrom-Json -ErrorAction Stop }
        if ($state -is [System.Management.Automation.PSCustomObject]) { return $state }
    }
    catch { Write-Verbose "Could not read ${Path}: $($_.Exception.Message)" }
}

# Writes a state file so that a reader, a crash or a power failure meets either the old content or the new one.
# Characters outside ASCII are escaped, which keeps the file readable in every code page.
function Write-StudioDisplayStateFile {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][object]$State,
        [int]$Depth = 6
    )

    $json = ConvertTo-Json -InputObject $State -Depth $Depth
    $json = [regex]::Replace($json, '[^\x00-\x7F]', { param($match) '\u{0:x4}' -f [int][char]$match.Value })
    $bytes = [Text.Encoding]::ASCII.GetBytes($json)
    $newPath = "$Path.$PID.tmp"
    try {
        $stream = [IO.File]::Create($newPath)
        try {
            $stream.Write($bytes, 0, $bytes.Length)
            $stream.Flush($true)
        }
        finally { $stream.Dispose() }

        for ($attempt = 1; $true; $attempt++) {
            try {
                if ([IO.File]::Exists($Path)) { [IO.File]::Replace($newPath, $Path, [NullString]::Value) }
                else { [IO.File]::Move($newPath, $Path) }
                return
            }
            catch {
                # Another program can hold the old file open for a moment.
                if ($attempt -eq 5) { throw }
                Start-Sleep -Milliseconds 40
            }
        }
    }
    finally { [IO.File]::Delete($newPath) }
}

# Adds a line to a log. Several processes write to the same log, and a log that cannot be written must not stop
# any of them. A log that grew too large continues in a new file; one old file is kept.
function Add-StudioDisplayLogLine {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][AllowEmptyString()][string]$Line,
        [long]$MaximumBytes = 8MB
    )

    try {
        $file = New-Object IO.FileInfo($Path)
        if ($file.Exists -and $file.Length -gt $MaximumBytes) {
            try {
                [IO.File]::Delete("$Path.old")
                [IO.File]::Move($Path, "$Path.old")
            }
            catch { Write-Verbose "Could not start a new log: $($_.Exception.Message)" }
            $file.Refresh()
        }
        # A new file starts with a byte order mark, so Windows PowerShell and Notepad read Chinese text correctly.
        $text = if ($file.Exists -and $file.Length -gt 0) { "$Line`r`n" } else { "$([char]0xFEFF)$Line`r`n" }
        $bytes = [Text.Encoding]::UTF8.GetBytes($text)
        $stream = New-Object IO.FileStream($Path, [IO.FileMode]::Append, [Security.AccessControl.FileSystemRights]::AppendData,
            [IO.FileShare]"ReadWrite, Delete", 4096, [IO.FileOptions]::None)
        try { $stream.Write($bytes, 0, $bytes.Length) }
        finally { $stream.Dispose() }
    }
    catch { Write-Verbose "Could not write to ${Path}: $($_.Exception.Message)" }
}

# Deletes old reports. Of every kind the newest 50 stay, and so do those of the last good and the last failed repair.
function Remove-StudioDisplayOldReport {
    param([Parameter(Mandatory = $true)][string]$Root, [int]$Keep = 50)

    $kept = @(foreach ($name in "StudioDisplayKnownGoodState.json", "StudioDisplayLastFailureState.json") {
        $log = [string](Read-StudioDisplayStateFile -Path (Join-Path $Root $name)).RepairLog
        if ($log) { [IO.Path]::GetFileNameWithoutExtension($log) }
    })
    $pattern = '^((StudioDisplay(?:AutoIntegratedRepair|IntegratedRepair|XdrLinkRefresh|PassiveHotplugObserver))-\d{8}-\d{6}(?:-\d+)?)\.'
    Get-ChildItem -LiteralPath (Join-Path $Root "reports") -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $pattern } |
        ForEach-Object { [pscustomobject]@{ Kind = $Matches[2]; Report = $Matches[1]; Path = $_.FullName } } |
        Group-Object Kind |
        ForEach-Object { $_.Group | Group-Object Report | Sort-Object Name -Descending | Select-Object -Skip $Keep } |
        Where-Object { $_.Name -notin $kept } |
        ForEach-Object { Remove-Item -LiteralPath $_.Group.Path -Force -ErrorAction SilentlyContinue }
}

# Returns the time in a state, or DateTime.MinValue if it has none.
function Get-StudioDisplayStateTime {
    param([Parameter(Mandatory = $true)][AllowNull()][object]$State, [string]$Name = "UpdatedAt")

    $time = [DateTime]::MinValue
    [void][DateTime]::TryParse([string]$State.$Name, [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::None, [ref]$time)
    $time
}

# Returns when Windows was last started from scratch, or DateTime.MinValue if Windows does not tell. Only such a
# start completes a device configuration for which Windows asked for a restart.
function Get-StudioDisplayBootTime {
    if (-not $script:studioDisplayBootTime) {
        try {
            $script:studioDisplayBootTime = [DateTime](Get-CimInstance -ClassName Win32_OperatingSystem -Property LastBootUpTime -ErrorAction Stop).LastBootUpTime
        }
        catch { return [DateTime]::MinValue }
    }
    $script:studioDisplayBootTime
}

# Returns when Windows was last switched on. After a normal shutdown it usually continues from a saved system
# image (Fast Startup). The boot time above does not show that, but the display has been without power.
function Get-StudioDisplayStartTime {
    if (-not $script:studioDisplayStartTime) {
        $start = Get-StudioDisplayBootTime
        try {
            $filter = @{ LogName = "System"; ProviderName = "Microsoft-Windows-Kernel-Boot"; Id = 27 }
            # The event names the kind of start: 0 is a cold start, 1 Fast Startup and 2 the end of hibernation.
            $switchedOn = Get-WinEvent -FilterHashtable $filter -MaxEvents 30 -ErrorAction Stop |
                Where-Object { $_.Properties[0].Value -in 0, 1 } | Select-Object -First 1
            if ($switchedOn.TimeCreated -gt $start) { $start = $switchedOn.TimeCreated }
        }
        catch { Write-Verbose "Windows did not list its starts: $($_.Exception.Message)" }
        $script:studioDisplayStartTime = $start
    }
    $script:studioDisplayStartTime
}

# Returns when the tray last saw the XDR being unplugged and connected again, or DateTime.MinValue if that has
# not happened since Windows started.
function Get-StudioDisplayReconnectTime {
    param([Parameter(Mandatory = $true)][string]$Root)

    $marker = Read-StudioDisplayStateFile -Path (Join-Path $Root "StudioDisplayPhysicalReenumerationState.json")
    $time = Get-StudioDisplayStateTime -State $marker
    if ($marker.Version -ne 2 -or $marker.Event -ne "Reconnected" -or $time -gt (Get-Date) -or
        $time -lt (Get-StudioDisplayBootTime)) { return [DateTime]::MinValue }
    $time
}

# Tells whether a repair log shows that Windows has to restart before the Apple USB devices work (code 3010).
function Test-StudioDisplayRestartEvidence {
    param([AllowNull()][AllowEmptyString()][string]$Text)

    [bool]($Text -match 'APPLE_USB_REBOOT_REQUIRED=True' -or
        $Text -match 'Restart result for Apple USB[^\r\n]*\bexitCode=3010\b' -or
        $Text -match 'Apple USB/HID interface repair:\s*pnputil:\s*System reboot is needed to complete configuration operations')
}

# Returns the record of the last failed repair for as long as Windows has to restart, or the display has to be
# connected again, before another attempt on HDR makes sense.
function Get-StudioDisplayRestartHold {
    param([Parameter(Mandatory = $true)][string]$Root)

    $failure = Read-StudioDisplayStateFile -Path (Join-Path $Root "StudioDisplayLastFailureState.json")
    if ($failure.AppleUsbRebootRequired -ne $true) { return }
    $time = Get-StudioDisplayStateTime -State $failure
    if ($time -ge (Get-StudioDisplayBootTime) -and $time -ge (Get-StudioDisplayReconnectTime -Root $Root)) { $failure }
}

# Records how far the current repair is. Every repair that may change the display keeps this one record: State
# (Running or Finished), Disruptive (it has begun to change the display), Step, ExitCode, Reason and Detail. Rounds is
# how often the display link was rebuilt for HDR, NoPanel that the second round found no built-in panel to light,
# BackupWritten that the monitor's settings were saved, RestorePending that they still have to be written back, and
# PanelBefore the brightness of the built-in panel before the repair.
function Set-StudioDisplayRepairRun {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][hashtable]$Change,
        [switch]$New
    )

    $path = Join-Path $Root "StudioDisplayRepairRun.json"
    $now = (Get-Date).ToString("o")
    $run = [ordered]@{
        Version = 1; State = "Running"; StartedAt = $now; UpdatedAt = $now; ProcessId = $PID; LogPath = ""
        Disruptive = $false; Step = ""; ExitCode = $null; Reason = ""; Detail = ""
        Rounds = 0; NoPanel = $false; BackupWritten = $false; RestorePending = $false; PanelBefore = $null
    }
    if (-not $New) {
        $last = Read-StudioDisplayStateFile -Path $path
        foreach ($name in @($run.Keys)) { if ($null -ne $last.$name) { $run[$name] = $last.$name } }
    }
    foreach ($name in $Change.Keys) { $run[$name] = $Change[$name] }
    $run.UpdatedAt = $now
    Write-StudioDisplayStateFile -Path $path -State $run
}

function Get-StudioDisplayRepairRun {
    param([Parameter(Mandatory = $true)][string]$Root)

    Read-StudioDisplayStateFile -Path (Join-Path $Root "StudioDisplayRepairRun.json")
}

# Asks a running repair to end. A repair looks for this request while it waits; it then writes back what it has changed
# and ends. Then names what the tray does afterwards: Fallback shows the simple display mode.
function Save-StudioDisplayRepairStop {
    param(
        [Parameter(Mandatory = $true)][string]$Root,
        [Parameter(Mandatory = $true)][string]$LogPath,
        [ValidateSet("", "Fallback")][string]$Then = ""
    )

    Write-StudioDisplayStateFile -Path (Join-Path $Root "StudioDisplayRepairStop.json") -State ([ordered]@{
        Version = 1; UpdatedAt = (Get-Date).ToString("o"); LogPath = $LogPath; Then = $Then
    })
}

# Returns the request, or nothing if there is none for the repair that writes this log.
function Get-StudioDisplayRepairStop {
    param([Parameter(Mandatory = $true)][string]$Root, [Parameter(Mandatory = $true)][string]$LogPath)

    $path = [IO.Path]::Combine($Root, "StudioDisplayRepairStop.json") # A repair asks for it several times a second.
    if (-not [IO.File]::Exists($path)) { return }
    $request = Read-StudioDisplayStateFile -Path $path
    if ($request -and $request.LogPath -eq $LogPath) { $request }
}

function Remove-StudioDisplayRepairStop {
    param([Parameter(Mandatory = $true)][string]$Root)

    [IO.File]::Delete((Join-Path $Root "StudioDisplayRepairStop.json"))
}

# Returns the time of a repair that was changing the display when Windows went down, or nothing. Starting it
# again could bring Windows down again, so it waits for the user or for a new connection of the display.
function Get-StudioDisplayInterruptedRepair {
    param([Parameter(Mandatory = $true)][string]$Root)

    $path = Join-Path $Root "StudioDisplayRepairRun.json"
    if (-not [IO.File]::Exists($path)) { return }
    $run = Read-StudioDisplayStateFile -Path $path
    if ($run -and ($run.State -ne "Running" -or -not $run.Disruptive)) { return }

    # A record that cannot be read was being written when Windows went down.
    $time = if ($run) { Get-StudioDisplayStateTime -State $run } else { [IO.File]::GetLastWriteTime($path) }
    if ($time -lt (Get-StudioDisplayBootTime) -and $time -gt (Get-StudioDisplayReconnectTime -Root $Root)) { $time }
}

# The rebuild that brings back native HDR restarts the display link, so it runs by itself only once after the
# display was connected, Windows was switched on or the PC woke up. This file grants that one attempt.
function Get-StudioDisplayNativeHdrRequest {
    param([Parameter(Mandatory = $true)][string]$Root)

    $request = Read-StudioDisplayStateFile -Path (Join-Path $Root "StudioDisplayNativeHdrRequest.json")
    if ($request -and (Get-StudioDisplayStateTime -State $request) -ge (Get-StudioDisplayStartTime)) { $request }
}

function Save-StudioDisplayNativeHdrRequest {
    param([Parameter(Mandatory = $true)][string]$Root, [Parameter(Mandatory = $true)][string]$Reason)

    Write-StudioDisplayStateFile -Path (Join-Path $Root "StudioDisplayNativeHdrRequest.json") -State ([ordered]@{
        Version = 1; UpdatedAt = (Get-Date).ToString("o"); Reason = $Reason
    })
}

function Remove-StudioDisplayNativeHdrRequest {
    param([Parameter(Mandatory = $true)][string]$Root)

    [IO.File]::Delete((Join-Path $Root "StudioDisplayNativeHdrRequest.json"))
}
