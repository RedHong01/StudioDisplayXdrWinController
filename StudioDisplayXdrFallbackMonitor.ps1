# Dot-source alongside StudioDisplayHid.ps1. The caller serializes the recovery transaction.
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
    param([string]$Path, $Record, [switch]$New)

    $folder = [IO.Path]::GetDirectoryName($Path)
    [void][IO.Directory]::CreateDirectory($folder)
    $tmp = [IO.Path]::Combine($folder, [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        [IO.File]::WriteAllText($tmp, ($Record | ConvertTo-Json -Depth 6), [Text.UTF8Encoding]::new($false))
        if ($New) { [IO.File]::Move($tmp, $Path) }
        else { [IO.File]::Replace($tmp, $Path, [NullString]::Value) }
    }
    finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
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

    if ($Instance -notmatch '^DISPLAY\\MS_0001\\[A-Z0-9_&.-]+$') { throw 'Expected the verified fallback monitor instance.' }
    $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey("SYSTEM\CurrentControlSet\Enum\$Instance\Device Parameters", $Writable)
    if (-not $key) { throw "Could not open device parameters for $Instance." }
    $key
}

function Get-XdrFallbackParent {
    param([string]$Instance)
    $parent = (Get-PnpDeviceProperty -InstanceId $Instance -KeyName DEVPKEY_Device_Parent -ErrorAction Stop).Data
    if ($parent -isnot [string] -or $parent -notmatch '^[A-Z0-9_&.{}#-]+(?:\\[A-Z0-9_&.{}#-]+){2}$') {
        throw 'The exact bus parent of the XDR monitor could not be identified.'
    }
    $parent
}

function Invoke-XdrFallbackPnp {
    param([ValidateSet('/restart-device','/remove-device','/scan-devices')][string]$Action, [string]$Instance)

    if ($Instance -notmatch '^[A-Z0-9_&.{}#-]+(?:\\[A-Z0-9_&.{}#-]+){2}$' -or
        ($Action -ne '/scan-devices' -and $Instance -notmatch '^DISPLAY\\MS_0001\\')) {
        throw 'Invalid target for fallback monitor PnP operation.'
    }
    $argsText = if ($Action -eq '/scan-devices') { "/scan-devices /instanceid `"$Instance`"" } else { "$Action `"$Instance`"" }
    $exe = Join-Path $env:WINDIR 'System32\pnputil.exe'
    $start = [Diagnostics.ProcessStartInfo]::new($exe, $argsText)
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    # The Process object retains the native handle (including for fast PnP commands).
    # Consume output so a native command cannot mix text into the caller's status return.
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $proc = [Diagnostics.Process]::Start($start)
    try {
        $stdout = $proc.StandardOutput.ReadToEndAsync()
        $stderr = $proc.StandardError.ReadToEndAsync()
        if (-not $proc.WaitForExit(45000)) {
            try { $proc.Kill() } catch {}
            throw "Timed out: pnputil $argsText"
        }
        if ($proc.ExitCode -ne 0) { throw "pnputil $argsText returned $($proc.ExitCode)." }
    }
    finally { $proc.Dispose() }
}

function Initialize-StudioDisplayFallbackMonitor {
    param([Parameter(Mandatory)]$Connection, [Parameter(Mandatory)][string]$BackupPath, $RecoveryScope, [scriptblock]$Log = { param($s) Write-Verbose $s })

    $BackupPath = Get-XdrFallbackBackupPath $BackupPath
    $scope = @{ ExpectedTargetKey = $Connection.StudioTargetKey; ExpectedMonitorDevicePath = $Connection.StudioMonitorDevicePath }
    if (-not $scope.ExpectedTargetKey -or -not $scope.ExpectedMonitorDevicePath -or -not (Get-StudioDisplayScopedXdrConnection @scope)) {
        throw 'The active XDR changed before EDID preparation.'
    }
    if ($RecoveryScope) {
        $pinned = Get-StudioDisplayXdrRecoveryConnection -Scope $RecoveryScope -VerifyPhysical
        if (-not $pinned -or $pinned.StudioMonitorDevicePath -ne $Connection.StudioMonitorDevicePath -or $pinned.StudioTargetKey -ne $Connection.StudioTargetKey) {
            throw 'The XDR changed before saving its physical monitor identity.'
        }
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
        }
        if ($RecoveryScope) {
            $record | Add-Member -NotePropertyName Physical -NotePropertyValue ([pscustomobject]@{
                RouterInstanceId = $RecoveryScope.RouterInstanceId
                UsbInstanceId = $RecoveryScope.UsbInstanceId
                InternalTargetKey = $RecoveryScope.InternalTargetKey
            })
        }
        Write-XdrFallbackBackup $BackupPath $record -New
        if (-not (Get-StudioDisplayScopedXdrConnection @scope)) { throw 'XDR changed after saving the EDID backup.' }
        if ($original.HasOverride) { $key.DeleteSubKey('EDID_OVERRIDE', $true) }
        if ($original.Cache.EDID_STUDIO_TOOLS_BACKUP) {
            $key.SetValue('EDID', [Convert]::FromBase64String($original.Cache.EDID_STUDIO_TOOLS_BACKUP), [Microsoft.Win32.RegistryValueKind]::Binary)
        }
        $key.Flush()
    }
    finally { $key.Dispose() }

    & $Log "Saved fallback EDID for $instance to $BackupPath. Restarting the monitor."
    if (-not (Get-StudioDisplayScopedXdrConnection @scope)) { throw 'XDR changed before monitor restart.' }
    $record.Step = 'PnP'
    Write-XdrFallbackBackup $BackupPath $record
    Invoke-XdrFallbackPnp '/restart-device' $instance
    $adapter = $Connection.StudioTargetKey -replace ':\d+$', ''
    $settled = if ($RecoveryScope) { Wait-StudioDisplayXdrCycleTopology -Scope $RecoveryScope -RestoreExternal -TimeoutSeconds 20 }
               else { Wait-StudioDisplayScopedXdrTarget -ExpectedAdapter $adapter }
    if (-not $settled) { throw 'XDR did not return after fallback monitor restart.' }
    $present = Get-StudioDisplayPresentXdrMonitorInstance $settled.StudioMonitorDevicePath
    if ($present -like 'DISPLAY\APPAE3A\*') { return 'Native' }
    $color = Get-StudioDisplayScopedXdrColor $settled
    if (-not $color) { throw 'Could not read XDR HDR capability after monitor restart.' }
    if ($color.HighDynamicRangeSupported) { return 'HdrAvailable' }
    $liveScope = @{ ExpectedTargetKey = $settled.StudioTargetKey; ExpectedMonitorDevicePath = $settled.StudioMonitorDevicePath }
    if ($present -ne $instance -or $settled.StudioMonitorDevicePath -ne $Connection.StudioMonitorDevicePath -or
        (Get-XdrFallbackParent $present) -ne $parent -or -not (Get-StudioDisplayScopedXdrConnection @liveScope)) {
        throw 'The fallback monitor or its parent changed. No monitor removal was requested.'
    }
    & $Log "Removing fallback monitor $instance and rescanning its bus parent $parent."
    try { Invoke-XdrFallbackPnp '/remove-device' $instance }
    finally { Invoke-XdrFallbackPnp '/scan-devices' $parent }
    'Prepared'
}

function Complete-StudioDisplayFallbackMonitor {
    param([Parameter(Mandatory)][string]$BackupPath)
    $BackupPath = Get-XdrFallbackBackupPath $BackupPath
    if (-not [IO.File]::Exists($BackupPath)) { return }
    $record = [IO.File]::ReadAllText($BackupPath) | ConvertFrom-Json -ErrorAction Stop
    if ($record.Version -ne 1 -or $record.State -ne 'Pending') { return }
    $record.State = 'Completed'
    Write-XdrFallbackBackup $BackupPath $record
}

function Restore-StudioDisplayFallbackMonitor {
    param([Parameter(Mandatory)][string]$BackupPath, $RecoveryScope, [scriptblock]$Log = { param($s) Write-Verbose $s })

    try {
        $BackupPath = Get-XdrFallbackBackupPath $BackupPath
        if (-not [IO.File]::Exists($BackupPath)) { return $true }
        $record = [IO.File]::ReadAllText($BackupPath) | ConvertFrom-Json -ErrorAction Stop
        if ($record.Version -ne 1 -or $record.State -notin 'Pending','Completed','Restored') { throw 'Invalid EDID backup.' }
        if ($record.State -ne 'Pending') { return $true }
        if (-not $record.DevicePath) { throw 'Missing fallback monitor path.' }
        if ($record.Physical) {
            if ($RecoveryScope) {
                if ($record.Physical.RouterInstanceId -ne $RecoveryScope.RouterInstanceId -or $record.Physical.UsbInstanceId -ne $RecoveryScope.UsbInstanceId -or
                    $record.Physical.InternalTargetKey -ne $RecoveryScope.InternalTargetKey) { throw 'The backup belongs to another XDR connection.' }
            } else {
                $RecoveryScope = [pscustomobject]@{
                    RouterInstanceId = $record.Physical.RouterInstanceId; UsbInstanceId = $record.Physical.UsbInstanceId
                    InternalTargetKey = $record.Physical.InternalTargetKey; TargetKey = $record.InitialTarget
                    ExpectedAdapter = ([string]$record.InitialTarget -replace ':\d+$', '')
                    MonitorDevicePath = $record.DevicePath; OriginalMonitorDevicePath = $record.DevicePath; RecheckPhysical = $true
                }
            }
        }
        $target = if ($RecoveryScope) {
            $observed = Get-StudioDisplayXdrRecoveryConnection -Scope $RecoveryScope -AllowOtherTopology -VerifyPhysical
            if ($observed -and $observed.StudioMonitorDevicePath -eq $record.DevicePath) {
                if ($observed.ExternalOnly) { $observed }
                else { Wait-StudioDisplayXdrCycleTopology -Scope $RecoveryScope -RestoreExternal -TimeoutSeconds 20 }
            }
        } else { Get-StudioDisplayScopedXdrConnection -ExpectedMonitorDevicePath $record.DevicePath }
        if (-not $target -or $target.StudioMonitorDevicePath -ne $record.DevicePath) { throw 'Waiting for the original fallback monitor to return.' }
        $instance = Get-StudioDisplayPresentXdrMonitorInstance $target.StudioMonitorDevicePath
        if ($instance -ne $record.Instance -or (Get-XdrFallbackParent $instance) -ne $record.Parent) { throw 'Original fallback monitor identity does not match.' }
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
        $blocks = @{}
        foreach ($entry in $saved.Blocks) {
            if (-not $saved.HasOverride -or $entry.Name -notmatch '^(0|[1-9][0-9]{0,2})$' -or [int]$entry.Name -gt 255 -or $entry.Bytes.Length -ne 172) { throw 'Invalid override block.' }
            $b = [Convert]::FromBase64String($entry.Bytes)
            if ($b.Length -ne 128) { throw 'Invalid saved override block size.' }
            $blocks.Add([string]$entry.Name, $b)
        }
        if ($saved.PatchStamp -and ($saved.PatchStamp -isnot [string] -or $saved.PatchStamp.Length -gt 80)) { throw 'Invalid patch timestamp.' }
        $scope = @{ ExpectedTargetKey = $target.StudioTargetKey; ExpectedMonitorDevicePath = $target.StudioMonitorDevicePath }
        if (-not (Get-StudioDisplayScopedXdrConnection @scope)) { throw 'XDR changed before EDID restoration.' }
        $savedText = $saved | ConvertTo-Json -Depth 5 -Compress
        $key = Open-XdrFallbackParameters $instance $false
        try { $current = Get-XdrFallbackRegistryState $key }
        finally { $key.Dispose() }
        $equal = ($current | ConvertTo-Json -Depth 5 -Compress) -ceq $savedText
        if (-not $equal) {
            if (-not (Get-StudioDisplayScopedXdrConnection @scope)) { throw 'XDR changed before rollback writes.' }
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
            if (-not (Get-StudioDisplayScopedXdrConnection @scope)) { throw 'XDR changed before applying the restored EDID.' }
            Invoke-XdrFallbackPnp '/restart-device' $instance
            if ($RecoveryScope) {
                $null = Wait-StudioDisplayXdrCycleTopology -Scope $RecoveryScope -RestoreExternal -TimeoutSeconds 25
            }
        }
        $record.State = 'Restored'
        Write-XdrFallbackBackup $BackupPath $record
        & $Log "Verified fallback EDID restoration for $instance."
        return $true
    }
    catch {
        & $Log "EDID restoration is pending at $BackupPath. $($_.Exception.Message)"
        return $false
    }
}

function Restore-StudioDisplayPendingFallbackMonitors {
    param([Parameter(Mandatory)][string]$BackupDirectory, [scriptblock]$Log = { param($s) Write-Verbose $s })
    if (-not [IO.Directory]::Exists($BackupDirectory)) { return $true }
    foreach ($path in [IO.Directory]::GetFiles($BackupDirectory, '*.json')) {
        if (-not (Restore-StudioDisplayFallbackMonitor -BackupPath $path -Log $Log)) {
            $current = Get-StudioDisplayScopedXdrConnection
            if ($current -and (Get-StudioDisplayPresentXdrMonitorInstance $current.StudioMonitorDevicePath) -like 'DISPLAY\APPAE3A\*') {
                & $Log 'The active XDR has its native identity. Leaving the absent fallback monitor backup pending.'
                continue
            }
            return $false
        }
    }
    return $true
}
