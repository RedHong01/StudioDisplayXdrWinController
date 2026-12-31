# Loaded by the integrated repair, whose log, progress and repair steps it uses. Rebuilds the display link until
# Windows reports HDR for the XDR, then switches HDR on and checks it.

# Returns the HDR state of the display in the scope, or nothing while its path is changing.
function Get-XdrNativeObservation {
    param([Parameter(Mandatory = $true)]$Scope, [switch]$VerifyPhysical)

    $connection = Get-StudioDisplayXdrRecoveryConnection -Scope $Scope -VerifyPhysical:$VerifyPhysical
    if (-not $connection) { return }
    $color = Get-StudioDisplayColorState -Connection $connection
    if (-not $color.Known -or -not (Get-StudioDisplayScopedXdrConnection -ExpectedTargetKey $connection.StudioTargetKey -ExpectedMonitorDevicePath $connection.StudioMonitorDevicePath)) { return }
    [pscustomobject]@{
        Connection = $connection
        Supported = $color.HdrSupported
        Active = $color.HdrActive
        Summary = "target=$($connection.StudioTargetKey) monitor=$($connection.StudioMonitorDevicePath) $($color.Summary)"
    }
}

# Percent counts within the native recovery. The repair may already have spent part of its time on the 5K60 path,
# so it is scaled to what is left between the progress at the start and 84 percent of the whole repair.
function Write-XdrNativeProgress {
    param([int]$Percent, [string]$Stage, [string]$Detail, [switch]$Quiet, [Parameter(Mandatory = $true)][string]$StageId, [int]$Round, [int]$LimitSeconds)

    if (-not $Quiet) { Write-RepairLog "$Stage - $Detail" }
    if ($recordRepairProgress) {
        $total = $script:nativeProgressStart + [int]((84 - $script:nativeProgressStart) * $Percent / 100)
        Set-StudioDisplayRepairStatus -Status Running -Percent $total -Stage $Stage -Description $Detail -StageId $StageId -Round $Round -LimitSeconds $LimitSeconds
    }
}

# Waits for Windows to report HDR and returns the last observation. So far HDR was either there as soon as the
# picture was back or did not come at all.
function Wait-XdrNativeHdrObservation {
    param([Parameter(Mandatory = $true)]$Scope, [int]$Round)

    $seconds = 30
    $startedAt = Get-Date
    $lastSummary = ''
    $heartbeat = 0
    while ($true) {
        Invoke-StudioDisplayRepairCheckpoint
        $sample = $null
        try { $sample = Get-XdrNativeObservation -Scope $Scope }
        catch [OperationCanceledException] { throw }
        catch { Write-Verbose $_ }
        $summary = if ($sample) { $sample.Summary } else { 'waiting for the verified XDR path' }
        $elapsed = [int]((Get-Date) - $startedAt).TotalSeconds
        if ($lastSummary -ne $summary -or $elapsed -ge $heartbeat) {
            Write-RepairLog "Round $Round, native target wait ${elapsed}s/${seconds}s: $summary"
            $base, $stageId = if ($Round -eq 1) { 25, "wait" } else { 60, "wait2" }
            $percent = $base + [int](20 * [Math]::Min(1, $elapsed / [double]$seconds))
            Write-XdrNativeProgress $percent "第 $Round 轮 · 等待 HDR 枚举" "已等待 $elapsed 秒，最长 $seconds 秒。正在读回 XDR 的显示身份和 HDR 能力。" -Quiet -StageId $stageId -Round $Round -LimitSeconds $seconds
            $lastSummary = $summary
            $heartbeat = $elapsed + 15
        }
        if ($sample.Supported -or $elapsed -ge $seconds) { return $sample }
        Start-Sleep -Milliseconds 1800
    }
}

# Waits up to 20 seconds for 5K60, switches to it once if Windows came back in a lower mode, and returns whether
# the XDR runs in it.
function Wait-XdrNativeVideoMode {
    param([Parameter(Mandatory = $true)]$Scope)

    $deadline = (Get-Date).AddSeconds(20)
    $switched = $false
    while ($true) {
        Invoke-StudioDisplayRepairCheckpoint
        $mode = Get-StudioDisplayModeState -Connection (Get-StudioDisplayXdrRecoveryConnection -Scope $Scope)
        $ready = $mode.HasCurrent5K60OrHigher -and $mode.Has5K60Enumerated
        if ($ready -or (Get-Date) -ge $deadline) { break }
        if ($mode.Has5K60Enumerated -and -not $switched) {
            $switched = $true
            $null = Invoke-ExternalOnlyTopologyRepair
        }
        else { Start-Sleep -Seconds 1 }
    }
    Write-RepairLog "Native recovery video mode: $($mode.Summary)"
    return $ready
}

# Writes the settings of the generic monitor back and notes whether something is left. The link may have been rebuilt just
# before, or the PC has woken up, so the display comes back first. The end of a repair that was stopped has seen to that.
function Restore-XdrNativeBackup {
    param([Parameter(Mandatory = $true)][string]$BackupPath, [Parameter(Mandatory = $true)]$Scope, [Parameter(Mandatory = $true)][scriptblock]$Log)

    $restored = Invoke-RepairUninterrupted {
        if (-not $script:repairWatch.Stop) { Restore-RepairDisplay -Scope $Scope }
        # The picture can be there some seconds before Windows lists the display's router and its USB devices again.
        $deadline = (Get-Date).AddSeconds(8)
        while ($true) {
            $result = Restore-StudioDisplayFallbackMonitor -BackupPath $BackupPath -Scope $Scope -Log $Log
            if ($result -ne 'Failed' -or (Get-Date) -ge $deadline -or -not (Get-RepairConnection).StudioAvailable) { return $result }
            Start-Sleep -Seconds 1
        }
    }
    Write-RepairLog "Original monitor settings: $restored. Backup: $BackupPath"
    if ($restored -ne 'Failed') { $script:unrestoredBackup = '' }
    Set-RepairRecord -Change @{ RestorePending = [bool]$script:unrestoredBackup }
}

# Returns ExitCode, Reason and Detail. The caller holds the repair's mutex, has paused the brightness services and
# has seen the XDR as the only lit display with 5K60.
function Invoke-XdrNativeHdrRecovery {
    $log = { param($message) Write-RepairLog $message }
    $backupDirectory = Join-Path $scriptRoot 'backups\XdrFallbackMonitor'
    $backupPath = Join-Path $backupDirectory ('xdr-{0:yyyyMMdd-HHmmss}-{1}.json' -f (Get-Date), [guid]::NewGuid().ToString('N'))
    $outcome = [pscustomobject]@{ ExitCode = 3; Reason = 'Hdr'; Detail = '' }
    $scope = $null
    $sample = $null
    $script:nativeProgressStart = [Math]::Min(80, [int]$script:studioRepairStatus.Percent)

    try {
        Write-XdrNativeProgress 0 '核对恢复目标' '核对 XDR 和它的雷电设备路由器。' -StageId target
        # The rebuild is allowed once. An answer that Windows cannot give for a moment must not use that up.
        for ($try = 1; -not $scope; $try++) {
            Invoke-StudioDisplayRepairCheckpoint
            try { $scope = Get-StudioDisplayXdrCycleScope }
            catch [OperationCanceledException] { throw }
            catch {
                if ($try -ge 5) { throw }
                Start-Sleep -Seconds 1
            }
        }
        Write-RepairLog "Verified XDR router=$($scope.RouterInstanceId), target=$($scope.TargetKey)."
        Enter-RepairChange -Step 'native HDR recovery' -NativeRecovery
        if (-not (Invoke-RepairUninterrupted { Restore-StudioDisplayPendingFallbackMonitors -BackupDirectory $backupDirectory -Scope $scope -Log $log })) {
            throw 'An earlier change to the generic monitor could not be undone yet.'
        }
        if ($script:unrestoredBackup) {
            $script:unrestoredBackup = ''
            Set-RepairRecord -Change @{ RestorePending = $false }
        }
        for ($try = 1; $try -le 5 -and -not $sample; $try++) {
            Invoke-StudioDisplayRepairCheckpoint
            if ($try -gt 1) { Start-Sleep -Seconds 1 }
            $sample = Get-XdrNativeObservation -Scope $scope
        }
        if (-not $sample) { throw [OperationCanceledException]::new('The active XDR changed before the monitor was prepared.') }
        Write-RepairLog "Native recovery before: $($sample.Summary)"

        if (-not $sample.Supported) {
            Write-XdrNativeProgress 5 '备份并重新枚举监视器' '保存当前回退监视器的 EDID 覆盖，然后请求 Windows 重新识别该显示器。' -StageId backup
            try {
                $preparation = Initialize-StudioDisplayFallbackMonitor -Connection $sample.Connection -Scope $scope -BackupPath $backupPath -Log $log -Saved {
                    $script:unrestoredBackup = $backupPath
                    Set-RepairRecord -Change @{ BackupWritten = $true; RestorePending = $true }
                }
                Write-RepairLog "Fallback monitor preparation: $preparation"
            }
            catch [OperationCanceledException] { throw }
            catch { Write-RepairLog "The generic monitor could not be prepared; going on with the display link. $($_.Exception.Message)" }

            # A second restart of the router has brought HDR back where the first one had not.
            $routerRestarted = $false
            for ($round = 1; $round -le 2; $round++) {
                try { $null = Wait-StudioDisplayXdrCycleTopology -Scope $scope -RestoreExternal -TimeoutSeconds 25 }
                catch [OperationCanceledException] { throw }
                catch { Write-RepairLog $_.Exception.Message }
                $percent, $stageId = if ($round -eq 1) { 12, "link" } else { 47, "again" }
                Write-XdrNativeProgress $percent "第 $round 轮 · 重建显示链路" '重新识别监视器，并重启 XDR 的 USB4 路由器。屏幕会短暂变黑。' -StageId $stageId -Round $round
                # The second round also lights the built-in panel. Whether there was one decides what the user can do next.
                $connection = Get-RepairConnection
                Set-RepairRecord -Change @{ Rounds = $round; NoPanel = $round -eq 2 -and $connection.Known -and $connection.AvailableInternalTargetCount -eq 0 }
                $cycle = Invoke-StudioDisplayXdrLinkCycle -Scope $scope -ExtendToPanel:($round -eq 2) -Log $log -CheckHdr {
                    param($connection)
                    $color = Get-StudioDisplayColorState -Connection $connection
                    Write-RepairLog "Round $round checkpoint: target=$($connection.StudioTargetKey), monitor=$($connection.StudioMonitorDevicePath), $($color.Summary)."
                    return $color.HdrSupported
                }
                Write-RepairLog "Round $round result: $($cycle.Status), routerRestarted=$($cycle.RouterRestarted), routerExit=$($cycle.RouterExitCode), $($cycle.Detail)"
                if ($cycle.Status -eq 'ScopeLost') { throw [OperationCanceledException]::new($cycle.Detail) }
                if ($cycle.RouterRestarted) { $routerRestarted = $true }
                if ($cycle.RouterRestarted -or $cycle.Status -eq 'HdrReady') {
                    $sample = Wait-XdrNativeHdrObservation -Scope $scope -Round $round
                    if ($sample.Supported) { break }
                }
            }
            if (-not $sample.Supported -and -not $routerRestarted) { throw "The display link could not be rebuilt. $($cycle.Detail)" }
        }

        if ($sample.Supported) {
            Write-XdrNativeProgress 85 '验证显示模式并启用 HDR' '重新核对 5K 输出、当前显示目标和 HDR 活动模式。' -StageId apply
            if (Wait-XdrNativeVideoMode -Scope $scope) {
                $sample = Get-XdrNativeObservation -Scope $scope -VerifyPhysical
                if ($sample.Supported -and -not $sample.Active) {
                    $request = Invoke-HdrRepair
                    Write-RepairLog "HDR enable request exit code: $($request.ExitCode)"
                    $sample = Get-XdrNativeObservation -Scope $scope
                }
                if ($sample.Supported -and $sample.Active) {
                    $outcome.ExitCode = 0
                    $outcome.Reason = 'Ready'
                }
            }
            else {
                $outcome.ExitCode = 2
                $outcome.Reason = 'Video'
            }
        }
    }
    catch [OperationCanceledException] {
        Write-RepairLog "Native XDR recovery deferred: $($_.Exception.Message)"
        $outcome.ExitCode = 8
        $outcome.Reason = 'LayoutChanged'
        $outcome.Detail = $_.Exception.Message
    }
    catch {
        Write-RepairLog "Native HDR repair interrupted: $($_.Exception.Message)"
        $outcome.ExitCode = 1
        $outcome.Reason = 'Error'
        $outcome.Detail = $_.Exception.Message
    }
    # Whatever has led here: if the repair was told to stop, that is the reason.
    if ($script:repairWatch.Stop) {
        $outcome = $script:repairWatch.Stop
        Start-RepairClosing -Scope $scope
    }

    if ([IO.File]::Exists($backupPath)) {
        if ($outcome.ExitCode -eq 0) {
            Complete-StudioDisplayFallbackMonitor -BackupPath $backupPath -Log $log
            $script:unrestoredBackup = ''
            Set-RepairRecord -Change @{ RestorePending = $false }
        }
        elseif ($script:repairWatch.Stop.Reason -eq 'Unplugged') { Write-RepairLog "The display is not there, so its settings stay in $backupPath." }
        else {
            Write-XdrNativeProgress 92 '恢复原监视器配置' '本轮未验证 HDR，正在恢复这次操作前保存的 XDR 显示设置。' -StageId undo
            Restore-XdrNativeBackup -BackupPath $backupPath -Scope $scope -Log $log
        }
    }
    # A repair that was told to stop has done now what it still had to do here.
    if ($script:repairWatch.Stop) { throw [StudioDisplayRepairStop]::new($outcome.Reason, $outcome.Detail) }
    if ($outcome.ExitCode -ne 0 -and $scope) {
        $checkVideoMode = {
            try { $null = Wait-XdrNativeVideoMode -Scope $scope }
            catch { Write-RepairLog "5K60 could not be checked after the recovery: $($_.Exception.Message)" }
        }
        & $checkVideoMode
        if ($script:unrestoredBackup -and [IO.File]::Exists($backupPath) -and (Get-RepairConnection).StudioAvailable) {
            # The display is back only now. Writing back restarts its monitor, so 5K60 is checked once more.
            Restore-XdrNativeBackup -BackupPath $backupPath -Scope $scope -Log $log
            & $checkVideoMode
        }
    }
    if ($script:unrestoredBackup) {
        $outcome.Reason = 'RestoreIncomplete'
        $outcome.Detail = $script:unrestoredBackup
    }
    return $outcome
}
