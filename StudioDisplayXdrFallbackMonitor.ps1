# Lets Windows read the XDR's own identity again by taking away the EDID override of the generic monitor MS_0001,
# and puts the override back if that did not help. Dot-source it together with StudioDisplayHid.ps1,
# StudioDisplayState.ps1 and StudioDisplayXdrLinkCycle.ps1. The caller holds the repair's mutex.
function Get-XdrFallbackBackupPath {
    param([string]$Path)

    $folder = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'backups\XdrFallbackMonitor'))
    $full = [IO.Path]::GetFullPath($Path)
    if ([IO.Path]::GetDirectoryName($full) -ne $folder -or [IO.Path]::GetExtension($full) -ne '.json') {
        throw 'The EDID backup must be a JSON file in backups\XdrFallbackMonitor.'
    }
    $full
}

function Write-XdrFallbackBackup {
    param([string]$Path, $Record)

    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
    Write-StudioDisplayStateFile -Path $Path -State $Record
}

function Get-XdrFallbackRegistryState {
    param([Microsoft.Win32.RegistryKey]$Key)

    $blocks = @()
    $over = $Key.OpenSubKey('EDID_OVERRIDE')
    $hasOverride = $null -ne $over
    if ($over) {
        try {
            if ($over.SubKeyCount -ne 0) { throw 'Unsupported nested EDID override; preserving it.' }
            $blocks = @(foreach ($n in ($over.GetValueNames() | Sort-Object)) {
                if ($n -notmatch '^(0|[1-9][0-9]{0,2})$' -or [int]$n -gt 255 -or $over.GetValueKind($n) -ne 'Binary') {
                    throw 'Unrecognized EDID override value; preserving it.'
                }
                $block = $over.GetValue($n)
                if ($block.Length -ne 128) { throw 'Unexpected EDID override block length.' }
                [pscustomobject]@{ Name = $n; Bytes = [Convert]::ToBase64String($block) }
            })
        }
        finally { $over.Dispose() }
    }
    $cache = [ordered]@{}
    foreach ($n in 'EDID','EDID_STUDIO_TOOLS_BACKUP') {
        $data = $Key.GetValue($n)
        if ($null -eq $data) { $cache[$n] = $null; continue }
        if ($Key.GetValueKind($n) -ne 'Binary' -or $data.Length -lt 128 -or $data.Length -gt 32768 -or $data.Length % 128 -ne 0) {
            throw "Unrecognized $n cache; preserving it."
        }
        $cache[$n] = [Convert]::ToBase64String($data)
    }
    $stamp = $Key.GetValue('EDID_STUDIO_TOOLS_LAST_PATCH_UTC')
    if ($null -ne $stamp -and ($stamp -isnot [string] -or $stamp.Length -gt 80)) { throw 'Unrecognized EDID patch timestamp.' }
    [pscustomobject]@{ HasOverride = $hasOverride; Blocks = $blocks; Cache = [pscustomobject]$cache; PatchStamp = $stamp }
}

function Open-XdrFallbackParameters {
    param([string]$Instance, [bool]$Writable)

    # Without regard to case, a Turkish regional format does not take the letter I for one from A to Z.
    if ($Instance -cnotmatch '^DISPLAY\\MS_0001\\[A-Za-z0-9_&.-]+$') { throw 'Expected the verified fallback monitor instance.' }
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SYSTEM\CurrentControlSet\Enum\$Instance\Device Parameters", $Writable)
    if (-not $key) { throw "Could not open device parameters for $Instance." }
    $key
}

function Get-XdrFallbackParent {
    param([string]$Instance)
    $parent = (Get-PnpDeviceProperty -InstanceId $Instance -KeyName DEVPKEY_Device_Parent -ErrorAction Stop).Data
    if ($parent -isnot [string] -or $parent -cnotmatch '^[A-Za-z0-9_&.{}#-]+(?:\\[A-Za-z0-9_&.{}#-]+){2}$') {
        throw 'The exact bus parent of the XDR monitor could not be identified.'
    }
    $parent
}

function Invoke-XdrFallbackPnp {
    param([ValidateSet('/restart-device','/remove-device','/scan-devices')][string]$Action, [string]$Instance)

    if ($Instance -cnotmatch '^[A-Za-z0-9_&.{}#-]+(?:\\[A-Za-z0-9_&.{}#-]+){2}$' -or
        ($Action -ne '/scan-devices' -and $Instance -notmatch '^DISPLAY\\MS_0001\\')) {
        throw 'Invalid target for fallback monitor PnP operation.'
    }
    $argsText = if ($Action -eq '/scan-devices') { "/scan-devices /instanceid `"$Instance`"" } else { "$Action `"$Instance`"" }
    $code = (Invoke-StudioDisplayPnpUtil -Arguments $argsText -EachSecond { Add-StudioDisplayRepairOutage }).ExitCode
    if ($code -eq 1460) { throw "Timed out: pnputil $argsText" }
    if ($code -ne 0) { throw "pnputil $argsText returned $code." }
}

# Returns Native if Windows already uses the display's own identity, HdrAvailable if it reports HDR, and Prepared
# after it removed the generic monitor so that Windows detects the display again. Saved runs as soon as the backup is
# written.
function Initialize-StudioDisplayFallbackMonitor {
    param(
        [Parameter(Mandatory = $true)]$Connection,
        [Parameter(Mandatory = $true)]$Scope,
        [Parameter(Mandatory = $true)][string]$BackupPath,
        [Parameter(Mandatory = $true)][scriptblock]$Log,
        [scriptblock]$Saved
    )

    $BackupPath = Get-XdrFallbackBackupPath $BackupPath
    $path = @{ ExpectedTargetKey = $Connection.StudioTargetKey; ExpectedMonitorDevicePath = $Connection.StudioMonitorDevicePath }
    $pinned = Get-StudioDisplayXdrRecoveryConnection -Scope $Scope -VerifyPhysical
    if (-not $pinned -or $pinned.StudioMonitorDevicePath -ne $Connection.StudioMonitorDevicePath -or $pinned.StudioTargetKey -ne $Connection.StudioTargetKey) {
        throw 'The XDR changed before saving its physical monitor identity.'
    }
    $instance = Get-StudioDisplayPresentXdrMonitorInstance $Connection.StudioMonitorDevicePath
    if ($instance -like 'DISPLAY\APPAE3A\*') { return 'Native' }
    $color = Get-StudioDisplayScopedXdrColor $Connection
    if (-not $color) { throw 'No valid HDR capability read for the XDR monitor.' }
    if ($color.HighDynamicRangeSupported) { return 'HdrAvailable' }
    $parent = Get-XdrFallbackParent $instance
    $key = Open-XdrFallbackParameters $instance $true
    try {
        $original = Get-XdrFallbackRegistryState $key
        if (-not $original.Cache.EDID) { throw 'Cannot save the effective EDID for this monitor.' }
        $record = [pscustomobject]@{
            Version = 1; State = 'Pending'; Step = 'Registry'; Instance = $instance; Parent = $parent
            DevicePath = $Connection.StudioMonitorDevicePath; InitialTarget = $Connection.StudioTargetKey
            CreatedAt = [DateTimeOffset]::Now.ToString('o'); Registry = $original
            Physical = [pscustomobject]@{ RouterInstanceId = $Scope.RouterInstanceId; UsbInstanceId = $Scope.UsbInstanceId }
        }
        Write-XdrFallbackBackup $BackupPath $record
        if ($Saved) { $null = & $Saved }
        if (-not (Get-StudioDisplayScopedXdrConnection @path)) { throw 'XDR changed after saving the EDID backup.' }
        if ($original.HasOverride) { $key.DeleteSubKey('EDID_OVERRIDE', $true) }
        if ($original.Cache.EDID_STUDIO_TOOLS_BACKUP) {
            $key.SetValue('EDID', [Convert]::FromBase64String($original.Cache.EDID_STUDIO_TOOLS_BACKUP), [Microsoft.Win32.RegistryValueKind]::Binary)
        }
        $key.Flush()
    }
    finally { $key.Dispose() }

    & $Log "Saved fallback EDID for $instance to $BackupPath. Restarting the monitor."
    if (-not (Get-StudioDisplayScopedXdrConnection @path)) { throw 'XDR changed before monitor restart.' }
    $record.Step = 'PnP'
    Write-XdrFallbackBackup $BackupPath $record
    Invoke-XdrFallbackPnp '/restart-device' $instance
    $settled = Wait-StudioDisplayXdrCycleTopology -Scope $Scope -RestoreExternal -TimeoutSeconds 20
    $present = Get-StudioDisplayPresentXdrMonitorInstance $settled.StudioMonitorDevicePath
    if ($present -like 'DISPLAY\APPAE3A\*') { return 'Native' }
    $color = Get-StudioDisplayScopedXdrColor $settled
    if (-not $color) { throw 'Could not read XDR HDR capability after monitor restart.' }
    if ($color.HighDynamicRangeSupported) { return 'HdrAvailable' }
    $livePath = @{ ExpectedTargetKey = $settled.StudioTargetKey; ExpectedMonitorDevicePath = $settled.StudioMonitorDevicePath }
    if ($present -ne $instance -or $settled.StudioMonitorDevicePath -ne $Connection.StudioMonitorDevicePath -or
        (Get-XdrFallbackParent $present) -ne $parent -or -not (Get-StudioDisplayScopedXdrConnection @livePath)) {
        throw 'The fallback monitor or its parent changed. No monitor removal was requested.'
    }
    & $Log "Removing fallback monitor $instance and rescanning its bus parent $parent."
    try { Invoke-XdrFallbackPnp '/remove-device' $instance }
    finally { Invoke-XdrFallbackPnp '/scan-devices' $parent }
    'Prepared'
}

# Returns the blocks of a saved override by their number.
function Get-XdrFallbackSavedBlock {
    param($Saved)

    $blocks = @{}
    foreach ($entry in $Saved.Blocks) {
        if (-not $Saved.HasOverride -or $entry.Name -notmatch '^(0|[1-9][0-9]{0,2})$' -or [int]$entry.Name -gt 255 -or $entry.Bytes.Length -ne 172) { throw 'Invalid override block.' }
        $b = [Convert]::FromBase64String($entry.Bytes)
        if ($b.Length -ne 128) { throw 'Invalid saved override block size.' }
        $blocks.Add([string]$entry.Name, $b)
    }
    $blocks
}

# Marks a backup as no longer needed because HDR works. Usually the generic monitor was removed, and its driver writes
# the override when Windows sets it up again. If Windows changed to the display's own identity before the removal,
# nothing else would bring the override back, and 5K60 would be missing the next time Windows shows the generic monitor.
function Complete-StudioDisplayFallbackMonitor {
    param([Parameter(Mandatory = $true)][string]$BackupPath, [Parameter(Mandatory = $true)][scriptblock]$Log)

    $BackupPath = Get-XdrFallbackBackupPath $BackupPath
    $record = Read-StudioDisplayStateFile -Path $BackupPath
    if ($record.Version -ne 1 -or $record.State -ne 'Pending') { return }
    try {
        $present = Get-StudioDisplayPresentXdrMonitorInstance (Get-StudioDisplayConnectionSnapshot).StudioMonitorDevicePath
        if ($record.Registry.HasOverride -and $present -ne $record.Instance) {
            $key = Open-XdrFallbackParameters $record.Instance $true
            try {
                if (-not (Get-XdrFallbackRegistryState $key).HasOverride) {
                    $blocks = Get-XdrFallbackSavedBlock $record.Registry
                    $over = $key.CreateSubKey('EDID_OVERRIDE')
                    try { foreach ($n in $blocks.Keys) { $over.SetValue($n, $blocks[$n], [Microsoft.Win32.RegistryValueKind]::Binary) } }
                    finally { $over.Dispose() }
                    & $Log "The generic monitor $($record.Instance) has its EDID override again for the next time."
                }
            }
            finally { $key.Dispose() }
        }
    }
    catch { & $Log "The generic monitor gets its EDID override when its driver sets it up again. $($_.Exception.Message)" }
    $record.State = 'Completed'
    Write-XdrFallbackBackup $BackupPath $record
}

# Puts the saved EDID override back and returns Done, Absent if that monitor is not the one Windows shows now, or
# Failed. An absent monitor needs nothing: its backup stays and is restored when the monitor comes back.
function Restore-StudioDisplayFallbackMonitor {
    param(
        [Parameter(Mandatory = $true)][string]$BackupPath,
        [Parameter(Mandatory = $true)]$Scope,
        [Parameter(Mandatory = $true)][scriptblock]$Log
    )

    try {
        $BackupPath = Get-XdrFallbackBackupPath $BackupPath
        if (-not [IO.File]::Exists($BackupPath)) { return 'Done' }
        $record = Read-StudioDisplayStateFile -Path $BackupPath
        if (-not $record) {
            # Nothing can be restored from it. The repair installs the monitor driver again if its override is missing.
            & $Log "The EDID backup $BackupPath cannot be read and is skipped."
            return 'Absent'
        }
        if ($record.Version -ne 1 -or $record.State -notin 'Pending','Completed','Restored') { throw 'Invalid EDID backup.' }
        if ($record.State -ne 'Pending') { return 'Done' }

        $target = Get-StudioDisplayXdrRecoveryConnection -Scope $Scope -AllowOtherTopology -VerifyPhysical
        if ($target -and -not $target.ExternalOnly) { $target = Wait-StudioDisplayXdrCycleTopology -Scope $Scope -RestoreExternal -TimeoutSeconds 20 }
        if (-not $target) { throw 'The XDR display path is not stable.' }
        $instance = Get-StudioDisplayPresentXdrMonitorInstance $target.StudioMonitorDevicePath
        if ($instance -ne $record.Instance -or ($record.Physical -and $record.Physical.UsbInstanceId -ne $Scope.UsbInstanceId)) {
            & $Log "The XDR is monitor $instance now. The saved settings of $($record.Instance) stay in $BackupPath."
            return 'Absent'
        }
        if ((Get-XdrFallbackParent $instance) -ne $record.Parent) { throw 'Original fallback monitor identity does not match.' }
        $saved = $record.Registry
        if ($saved.HasOverride -isnot [bool]) { throw 'Invalid saved EDID override state.' }
        $values = @{}
        foreach ($n in 'EDID','EDID_STUDIO_TOOLS_BACKUP') {
            $bytes = $saved.Cache.$n
            if (-not $bytes) { continue }
            if ($bytes.Length -gt 43700) { throw 'Oversized cached EDID.' }
            $b = [Convert]::FromBase64String($bytes)
            if ($b.Length -lt 128 -or $b.Length -gt 32768 -or $b.Length % 128 -ne 0) { throw 'Invalid cached EDID.' }
            $values[$n] = $b
        }
        if (-not $values.ContainsKey('EDID')) { throw 'Missing cached EDID.' }
        $blocks = Get-XdrFallbackSavedBlock $saved
        if ($saved.PatchStamp -and ($saved.PatchStamp -isnot [string] -or $saved.PatchStamp.Length -gt 80)) { throw 'Invalid patch timestamp.' }
        $path = @{ ExpectedTargetKey = $target.StudioTargetKey; ExpectedMonitorDevicePath = $target.StudioMonitorDevicePath }
        if (-not (Get-StudioDisplayScopedXdrConnection @path)) { throw 'XDR changed before EDID restoration.' }
        $savedText = $saved | ConvertTo-Json -Depth 5 -Compress
        $key = Open-XdrFallbackParameters $instance $false
        try { $current = Get-XdrFallbackRegistryState $key }
        finally { $key.Dispose() }
        $equal = ($current | ConvertTo-Json -Depth 5 -Compress) -ceq $savedText
        if (-not $equal) {
            if (-not (Get-StudioDisplayScopedXdrConnection @path)) { throw 'XDR changed before rollback writes.' }
            $key = Open-XdrFallbackParameters $instance $true
            try {
                # A third-party or malformed override with additional subkeys is rejected by the reader.
                # Only the standard monitor block values and our two cache markers can be restored here.
                $current = Get-XdrFallbackRegistryState $key
                foreach ($n in $values.Keys) { $key.SetValue($n, $values[$n], [Microsoft.Win32.RegistryValueKind]::Binary) }
                if (-not $values.ContainsKey('EDID_STUDIO_TOOLS_BACKUP')) { $key.DeleteValue('EDID_STUDIO_TOOLS_BACKUP',$false) }
                if ($null -ne $saved.PatchStamp) { $key.SetValue('EDID_STUDIO_TOOLS_LAST_PATCH_UTC', $saved.PatchStamp, [Microsoft.Win32.RegistryValueKind]::String) }
                else { $key.DeleteValue('EDID_STUDIO_TOOLS_LAST_PATCH_UTC',$false) }
                if ($saved.HasOverride) {
                    $over = $key.CreateSubKey('EDID_OVERRIDE')
                    try {
                        foreach ($entry in $current.Blocks) {
                            if (-not $blocks.ContainsKey([string]$entry.Name)) { $over.DeleteValue([string]$entry.Name,$false) }
                        }
                        foreach ($n in $blocks.Keys) { $over.SetValue($n, $blocks[$n], [Microsoft.Win32.RegistryValueKind]::Binary) }
                        $over.Flush()
                    }
                    finally { $over.Dispose() }
                }
                elseif ($current.HasOverride) { $key.DeleteSubKey('EDID_OVERRIDE',$true) }
                $key.Flush()
                if (((Get-XdrFallbackRegistryState $key) | ConvertTo-Json -Depth 5 -Compress) -cne $savedText) {
                    throw 'EDID rollback readback does not match the backup.'
                }
            }
            finally { $key.Dispose() }
        }
        if (-not $equal -or $record.Step -ne 'Registry') {
            if (-not (Get-StudioDisplayScopedXdrConnection @path)) { throw 'XDR changed before applying the restored EDID.' }
            Invoke-XdrFallbackPnp '/restart-device' $instance
            $null = Wait-StudioDisplayXdrCycleTopology -Scope $Scope -RestoreExternal -TimeoutSeconds 25
        }
        $record.State = 'Restored'
        Write-XdrFallbackBackup $BackupPath $record
        & $Log "Verified fallback EDID restoration for $instance."
        return 'Done'
    }
    catch {
        & $Log "EDID restoration is pending at $BackupPath. $($_.Exception.Message)"
        return 'Failed'
    }
}

# Returns the backups that were never written back: their Path and what is in them, the Record.
function Get-StudioDisplayPendingFallbackBackup {
    param([Parameter(Mandatory = $true)][string]$BackupDirectory)

    if (-not [IO.Directory]::Exists($BackupDirectory)) { return }
    foreach ($path in [IO.Directory]::GetFiles($BackupDirectory, '*.json')) {
        $record = Read-StudioDisplayStateFile -Path $path
        if ($record.State -eq 'Pending') { [pscustomobject]@{ Path = $path; Record = $record } }
    }
}

# Returns the scope of the display that a backup belongs to, as it was when the backup was written. It is of use only
# right after that: at another connector the display has other names.
function Get-StudioDisplayBackupScope {
    param([Parameter(Mandatory = $true)]$Record)

    [pscustomobject]@{
        TargetKey = $Record.InitialTarget
        MonitorDevicePath = $Record.DevicePath
        OriginalMonitorDevicePath = $Record.DevicePath
        RouterInstanceId = $Record.Physical.RouterInstanceId
        UsbInstanceId = $Record.Physical.UsbInstanceId
        RecheckPhysical = $true
    }
}

# Restores what an earlier repair could not put back and returns whether nothing is left to do for this monitor.
function Restore-StudioDisplayPendingFallbackMonitors {
    param(
        [Parameter(Mandatory = $true)][string]$BackupDirectory,
        [Parameter(Mandatory = $true)]$Scope,
        [Parameter(Mandatory = $true)][scriptblock]$Log
    )

    if (-not [IO.Directory]::Exists($BackupDirectory)) { return $true }
    foreach ($path in [IO.Directory]::GetFiles($BackupDirectory, '*.json')) {
        if ((Restore-StudioDisplayFallbackMonitor -BackupPath $path -Scope $Scope -Log $Log) -eq 'Failed') { return $false }
    }
    return $true
}
