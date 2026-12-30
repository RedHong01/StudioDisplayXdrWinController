# Loaded by the integrated repair worker. Each observation belongs to one active CCD target.
function Get-XdrNativeConnection {
    param([string]$Adapter, $Scope, [switch]$VerifyPhysical)
    if ($Scope) { return Get-StudioDisplayXdrRecoveryConnection -Scope $Scope -VerifyPhysical:$VerifyPhysical }
    Get-StudioDisplayScopedXdrConnection -ExpectedAdapter $Adapter
}

function Get-XdrNativeObservation {
    param([string]$Adapter, $Scope, [switch]$VerifyPhysical)
    $connection = Get-XdrNativeConnection -Adapter $Adapter -Scope $Scope -VerifyPhysical:$VerifyPhysical
    if (-not $connection) { return }
    $color = Get-StudioDisplayScopedXdrColor -Connection $connection
    if (-not $color -or -not (Get-StudioDisplayScopedXdrConnection -ExpectedTargetKey $connection.StudioTargetKey -ExpectedMonitorDevicePath $connection.StudioMonitorDevicePath)) { return }
    [pscustomobject]@{
        Connection = $connection
        Supported = [bool]$color.HighDynamicRangeSupported
        Active = ($color.ActiveColorMode -eq 'DISPLAYCONFIG_ADVANCED_COLOR_MODE_HDR')
        Summary = "target=$($connection.StudioTargetKey) monitor=$($connection.StudioMonitorDevicePath) flags=$($color.RawFlags) supported=$($color.HighDynamicRangeSupported) mode=$($color.ActiveColorMode)"
    }
}

function Write-XdrNativeProgress {
    param([int]$Percent, [string]$Stage, [string]$Detail)
    Write-RepairLog "$Stage - $Detail"
    if ($recordRepairProgress) {
        Set-StudioDisplayRepairStatus -Status Running -Percent $Percent -Stage $Stage -Description $Detail
    }
}

function Wait-XdrNativeHdrObservation {
    param([string]$Adapter, $Scope, [int]$Round, [int]$Seconds = 90)
    $timer = [Diagnostics.Stopwatch]::StartNew()
    $lastSummary = ''
    $heartbeat = 0
    do {
        $sample = $null
        try { $sample = Get-XdrNativeObservation -Adapter $Adapter -Scope $Scope }
        catch [OperationCanceledException] { throw }
        catch { Write-Verbose $_ }
        $summary = if ($sample) { $sample.Summary } else { 'waiting for the verified XDR path' }
        if ($lastSummary -ne $summary -or $timer.Elapsed.TotalSeconds -ge $heartbeat) {
            $elapsed = [int]$timer.Elapsed.TotalSeconds
            Write-RepairLog "Round $Round, native target wait ${elapsed}s/${Seconds}s: $summary"
            if ($recordRepairProgress) {
                $base = if ($Round -eq 1) { 34 } else { 64 }
                $percent = $base + [int](14 * [Math]::Min(1, $elapsed / [double]$Seconds))
                Set-StudioDisplayRepairStatus -Status Running -Percent $percent -Stage "第 $Round 轮 · 等待 HDR 枚举" -Description "已等待 $elapsed 秒，最长 $Seconds 秒。正在读回 XDR 的显示身份和 HDR 能力。"
            }
            $lastSummary = $summary
            $heartbeat = $elapsed + 15
        }
        if ($sample.Supported) { return $sample }
        if ($timer.Elapsed.TotalSeconds -ge $Seconds) { break }
        Start-Sleep -Milliseconds 1800
    } while ($true)
    return $sample
}

function Test-XdrNativeVideoMode {
    param([string]$Adapter, $Scope, [switch]$Restore)
    if (-not (Get-XdrNativeConnection -Adapter $Adapter -Scope $Scope)) { return $false }
    $mode = Get-ResolutionLadderState
    if ($Restore -and -not $mode.HasCurrent5K60OrHigher -and ($mode.Has5K60Enumerated -or $mode.Has5K60Accepted)) {
        if (-not (Get-XdrNativeConnection -Adapter $Adapter -Scope $Scope -VerifyPhysical)) { return $false }
        $null = Invoke-ExternalOnlyTopologyRepair
        $mode = Get-ResolutionLadderState
    }
    Write-RepairLog "Native recovery video mode: $($mode.Summary)"
    return [bool]($mode.HasCurrent5K60OrHigher -and $mode.Has5K60Enumerated -and (Get-XdrNativeConnection -Adapter $Adapter -Scope $Scope))
}

function Invoke-XdrNativeHdrRecovery {
    . $brightnessHidScript
    . (Join-Path $scriptRoot 'StudioDisplayXdrLinkCycle.ps1')
    . (Join-Path $scriptRoot 'StudioDisplayXdrFallbackMonitor.ps1')
    $logAction = { param($message) Write-RepairLog $message }
    $backupDirectory = Join-Path $scriptRoot 'backups\XdrFallbackMonitor'
    $backupPath = Join-Path $backupDirectory ('xdr-{0:yyyyMMdd-HHmmss}-{1}.json' -f (Get-Date), [guid]::NewGuid().ToString('N'))
    $mutex = [Threading.Mutex]::new($false, 'StudioDisplayXdrTargetRefresh')
    $locked = $false
    $workers = $null
    $scope = $null
    $adapter = $null
    $videoWasReady = $false
    $code = 1
    try {
        try { $locked = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
        if (-not $locked) {
            Write-RepairLog 'Another XDR recovery owns the active display.'
            return 8
        }
        $initial = Get-XdrNativeObservation
        if (-not $initial) {
            Write-RepairLog 'No verified external XDR with a readable HDR capability report.'
            return 8
        }
        $adapter = $initial.Connection.StudioTargetKey -replace ':\d+$', ''
        Write-RepairLog "Native recovery before: $($initial.Summary)"
        $videoWasReady = Test-XdrNativeVideoMode -Adapter $adapter
        $sample = $initial
        if (-not $initial.Supported) {
            Write-XdrNativeProgress 12 '核对恢复目标' '核对 XDR、笔记本内屏和雷电设备路由器。'
            $scope = Get-StudioDisplayXdrCycleScope -ExpectedAdapter $adapter
            Write-RepairLog "Verified XDR router=$($scope.RouterInstanceId), target=$($scope.TargetKey), internal=$($scope.InternalTargetKey)."
            if (-not (Restore-StudioDisplayPendingFallbackMonitors -BackupDirectory $backupDirectory -Log $logAction)) {
                throw 'A previous fallback monitor change is still awaiting restoration.'
            }
            $workers = Suspend-BrightnessServicesForRepair
            $sample = Get-XdrNativeObservation -Scope $scope
            if (-not $sample) { throw [OperationCanceledException]::new('The active XDR changed before monitor preparation.') }
            if (-not $sample.Supported) {
                Write-XdrNativeProgress 19 '备份并重新枚举监视器' '保存当前回退监视器的 EDID 覆盖，然后请求 Windows 重新识别该显示器。'
                $prep = Initialize-StudioDisplayFallbackMonitor -Connection $sample.Connection -RecoveryScope $scope -BackupPath $backupPath -Log $logAction
                Write-RepairLog "Fallback monitor preparation: $prep"
                for ($round = 1; $round -le 2; $round++) {
                    $null = Wait-StudioDisplayXdrCycleTopology -Scope $scope -RestoreExternal -TimeoutSeconds 25
                    $sample = Get-XdrNativeObservation -Scope $scope
                    if ($sample.Supported) { break }
                    $percent = if ($round -eq 1) { 26 } else { 54 }
                    Write-XdrNativeProgress $percent "第 $round 轮 · 重建显示链路" '切换内外屏拓扑，刷新图形驱动，按需重启 XDR 的 USB4 路由器。'
                    $cycle = Invoke-StudioDisplayXdrLinkCycle -Scope $scope -CheckHdr {
                        param($connection)
                        $info = Get-StudioDisplayScopedXdrColor -Connection $connection
                        Write-RepairLog "Round $round checkpoint: target=$($connection.StudioTargetKey), monitor=$($connection.StudioMonitorDevicePath), flags=$($info.RawFlags), HDR=$($info.HighDynamicRangeSupported), mode=$($info.ActiveColorMode)."
                        return [bool]($info -and $info.HighDynamicRangeSupported)
                    } -Log $logAction
                    Write-RepairLog "Round $round result: $($cycle.Status), routerRestarted=$($cycle.RouterRestarted), routerExit=$($cycle.RouterExitCode), $($cycle.Detail)"
                    if ($cycle.Status -eq 'ScopeLost') { throw [OperationCanceledException]::new($cycle.Detail) }
                    if ($cycle.Status -notin @('CycleComplete', 'HdrReady') -and -not $cycle.RouterRestarted) { throw "Display link recovery stopped: $($cycle.Detail)" }
                    $sample = Wait-XdrNativeHdrObservation -Scope $scope -Round $round
                    if ($sample.Supported) { break }
                }
            }
        }
        if (-not $sample) { $code = 8 }
        elseif (-not $sample.Supported) { $code = 3 }
        else {
            Write-XdrNativeProgress 82 '验证显示模式并启用 HDR' '重新核对 5K 输出、当前显示目标和 HDR 活动模式。'
            $videoReady = Test-XdrNativeVideoMode -Adapter $adapter -Scope $scope -Restore
            $sample = Get-XdrNativeObservation -Adapter $adapter -Scope $scope -VerifyPhysical
            if ($sample.Supported -and -not $sample.Active) {
                $request = Invoke-HdrRepair
                Write-RepairLog "HDR enable request exit code: $($request.ExitCode)"
                $sample = Get-XdrNativeObservation -Adapter $adapter -Scope $scope
            }
            if (-not $sample) { $code = 8 }
            elseif (-not $videoReady) { $code = 2 }
            elseif (-not ($sample.Supported -and $sample.Active)) { $code = 3 }
            else { $code = 0 }
        }
    }
    catch [OperationCanceledException] { Write-RepairLog "Native XDR recovery deferred: $($_.Exception.Message)"; $code = 8 }
    catch {
        Write-RepairLog "Native HDR repair interrupted: $($_.Exception.Message)"
        $code = 1
    }
    finally {
        try {
            if ($locked -and (Test-Path -LiteralPath $backupPath)) {
                if ($code -eq 0) {
                    $confirmed = Get-XdrNativeObservation -Scope $scope
                    if (-not ($confirmed.Supported -and $confirmed.Active)) { $code = 3 }
                    elseif (-not (Test-XdrNativeVideoMode -Scope $scope)) { $code = 2 }
                }
                if ($code -ne 0) {
                    Write-XdrNativeProgress 85 '恢复原监视器配置' '本轮未验证 HDR，正在恢复这次操作前保存的 XDR 显示设置。'
                    $restored = Restore-StudioDisplayFallbackMonitor -BackupPath $backupPath -RecoveryScope $scope -Log $logAction
                    Write-RepairLog "Original monitor settings restored=$restored. Backup: $backupPath"
                    if ($restored) { $null = Wait-StudioDisplayXdrCycleTopology -Scope $scope -RestoreExternal -TimeoutSeconds 30 }
                    else { $code = 1 }
                }
            }
            if ($locked -and $adapter -and $videoWasReady -and $code -ne 0) {
                $videoReady = Test-XdrNativeVideoMode -Adapter $adapter -Scope $scope -Restore
                Write-RepairLog "Original 5K60 verified after cleanup=$videoReady"
                if (-not $videoReady -and $code -eq 3) { $code = 2 }
            }
        }
        catch { Write-RepairLog "Monitor restoration needs attention: $($_.Exception.Message). Backup: $backupPath"; $code = 1 }
        finally {
            try {
                if ($workers) { Resume-BrightnessServicesAfterRepair -State $workers }
                if ($locked -and $adapter) {
                    Write-XdrNativeProgress 95 '核对本轮结果' '读取当前分辨率、HDR 能力、活动模式和硬件亮度。'
                    $last = Get-XdrNativeObservation -Adapter $adapter -Scope $scope -VerifyPhysical
                    $videoOk = Test-XdrNativeVideoMode -Adapter $adapter -Scope $scope
                    $brightnessOk = if ($last) { Test-BrightnessHidReadyQuiet } else { $false }
                    Write-RepairLog "Native recovery final: $($last.Summary); 5K60=$videoOk brightnessReadable=$brightnessOk"
                    if ($code -eq 0) {
                        if (-not $last) { $code = 8 }
                        elseif (-not $videoOk) { $code = 2 }
                        elseif (-not ($last.Active -and $last.Supported)) { $code = 3 }
                        else {
                            if (Test-Path -LiteralPath $backupPath) { Complete-StudioDisplayFallbackMonitor -BackupPath $backupPath }
                            if (-not $brightnessOk) { $code = 5 }
                        }
                        if ($code -in @(2,3,8) -and (Test-Path -LiteralPath $backupPath)) {
                            $restored = Restore-StudioDisplayFallbackMonitor -BackupPath $backupPath -RecoveryScope $scope -Log $logAction
                            if ($restored) { $null = Wait-StudioDisplayXdrCycleTopology -Scope $scope -RestoreExternal -TimeoutSeconds 30 }
                            if ($restored -and $videoWasReady) { $null = Test-XdrNativeVideoMode -Scope $scope -Restore }
                        }
                    }
                }
            }
            catch [OperationCanceledException] { Write-RepairLog "Final readback deferred: $($_.Exception.Message)"; $code = 8 }
            catch { Write-RepairLog "Final readback failed: $($_.Exception.Message)"; $code = 1 }
            finally {
                if ($locked) { $mutex.ReleaseMutex() }
                $mutex.Dispose()
            }
        }
    }
    return $code
}
