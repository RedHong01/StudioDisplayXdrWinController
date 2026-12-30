function Initialize-StudioDisplayRepairStatus {
    param(
        [Parameter(Mandatory = $true)][string]$LogPath,
        [Parameter(Mandatory = $true)][ValidateSet("Automatic", "Manual")][string]$Mode,
        [switch]$ResumeExisting
    )

    $script:studioRepairStatus = $null
    try {
        $resolvedLog = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($LogPath)
        $statusPath = [IO.Path]::ChangeExtension($resolvedLog, ".progress.json")
        $startedAt = (Get-Date).ToString("o")
        $percent = 0
        $history = @()

        if ($ResumeExisting -and [IO.File]::Exists($statusPath)) {
            try {
                $saved = [IO.File]::ReadAllText($statusPath) | ConvertFrom-Json -ErrorAction Stop
                if ($saved.Version -eq 1 -and $saved.Mode -eq $Mode -and $saved.LogPath -eq $resolvedLog -and
                    $saved.Status -in @("Running", "Waiting")) {
                    $startedAt = [string]$saved.StartedAt
                    $percent = [Math]::Max(0, [Math]::Min(99, [int]$saved.Percent))
                    $history = @($saved.History | Where-Object { $_ } | Select-Object -Last 30)
                }
            }
            catch {
                Write-Verbose "Could not read prior repair progress: $($_.Exception.Message)"
            }
        }

        $script:studioRepairStatus = @{
            Path = $statusPath
            LogPath = $resolvedLog
            Mode = $Mode
            StartedAt = $startedAt
            ProcessStartedAt = (Get-Process -Id $PID -ErrorAction Stop).StartTime.ToString("o")
            Percent = $percent
            History = $history
            LastEntry = $null
        }
    }
    catch {
        Write-Verbose "Could not initialize repair progress: $($_.Exception.Message)"
    }
}

function Set-StudioDisplayRepairStatus {
    param(
        [Parameter(Mandatory = $true)][ValidateSet("Running", "Waiting", "Succeeded", "Failed", "Idle")][string]$Status,
        [Parameter(Mandatory = $true)][ValidateRange(0, 100)][int]$Percent,
        [Parameter(Mandatory = $true)][string]$Stage,
        [Parameter(Mandatory = $true)][string]$Description
    )

    $progressState = $script:studioRepairStatus
    if (-not $progressState) { return }

    $percentValue = if ($Status -eq "Succeeded") { 100 } else { [Math]::Min(99, [Math]::Max($progressState.Percent, $Percent)) }
    $last = $progressState.LastEntry
    if ($last -and $progressState.Percent -eq $percentValue -and
        $last.Status -eq $Status -and $last.Stage -eq $Stage -and $last.Description -eq $Description) {
        return
    }

    $updatedAt = (Get-Date).ToString("o")
    $entry = [pscustomobject]@{
        UpdatedAt = $updatedAt
        Stage = $Stage
        Description = $Description
        Status = $Status
    }
    $history = @((@($progressState.History) + $entry) | Select-Object -Last 30)
    $payload = [ordered]@{
        Version = 1
        Status = $Status
        Percent = $percentValue
        Stage = $Stage
        Description = $Description
        UpdatedAt = $updatedAt
        StartedAt = $progressState.StartedAt
        ProcessId = $PID
        ProcessStartedAt = $progressState.ProcessStartedAt
        Mode = $progressState.Mode
        LogPath = $progressState.LogPath
        History = $history
    }

    $temporaryPath = "$($progressState.Path).$PID.tmp"
    try {
        $json = $payload | ConvertTo-Json -Depth 5
        [IO.File]::WriteAllText($temporaryPath, $json, [Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($progressState.Path)) {
            [IO.File]::Replace($temporaryPath, $progressState.Path, [NullString]::Value)
        }
        else {
            [IO.File]::Move($temporaryPath, $progressState.Path)
        }
        $progressState.Percent = $percentValue
        $progressState.History = $history
        $progressState.LastEntry = $entry
    }
    catch {
        Write-Verbose "Could not write repair progress: $($_.Exception.Message)"
    }
    finally {
        if ([IO.File]::Exists($temporaryPath)) {
            Remove-Item -LiteralPath $temporaryPath -ErrorAction SilentlyContinue
        }
    }
}

function Read-StudioDisplayProgressJson {
    param([string]$Path)

    try {
        if ([IO.File]::Exists($Path)) {
            return Get-Content -LiteralPath $Path -Raw -Encoding UTF8 -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
        }
    }
    catch {
        # Readers can observe an older file installation or an in-progress legacy JSON write.
    }
}

function ConvertTo-StudioDisplayProgressTime {
    param([object]$Value)

    $parsed = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParse([string]$Value, [ref]$parsed)) {
        return $parsed
    }
    return [DateTimeOffset]::MinValue
}

function Test-StudioDisplayProgressOwner {
    param([object]$Progress)

    $processId = [int]$Progress.ProcessId
    if ($processId -le 0) { return $false }

    try {
        $process = Get-Process -Id $processId -ErrorAction Stop
        $startedAt = ConvertTo-StudioDisplayProgressTime $Progress.ProcessStartedAt
        if ($startedAt -gt [DateTimeOffset]::MinValue) {
            return [Math]::Abs(($process.StartTime.ToUniversalTime() - $startedAt.UtcDateTime).TotalSeconds) -lt 2
        }
        return $process.StartTime.ToUniversalTime() -le (ConvertTo-StudioDisplayProgressTime $Progress.UpdatedAt).UtcDateTime
    }
    catch {
        return $false
    }
}

function ConvertFrom-StudioDisplayPipelineDecision {
    param([object]$Decision)

    if (-not $Decision) { return }
    $status = "Waiting"
    $percent = if ($Decision.Resolution.Current5K -and $Decision.Resolution.FiveK60Enumerated) { 56 } else { 0 }
    $description = ""
    $stage = switch -Regex ([string]$Decision.Stage) {
        '^CodeZeroAlreadyHealthy$' {
            if ($Decision.Action -ne "Complete") { return }
            $status = "Succeeded"
            $percent = 100
            $description = "控件已复核当前 XDR 的 5K、原生 HDR 和亮度控制。"
            "当前 XDR 已通过验证"
        }
        'HdrCapabilityGateWaitingForWindowsRestart' {
            $description = "本轮已结束，5K60 可用，HDR 仍待恢复。Windows 为这次 Apple USB 配置返回了 3010。重新连接雷电线后，控件会复查 HDR。"
            "本轮已结束，等待重新连接"
        }
        'HdrCapabilityGateWaitingForPhysicalReenumeration' {
            $description = "XDR 已恢复 5K60。重新连接雷电线后，控件会重新检查 Apple USB 设备和 HDR 支持。"
            "等待重新连接雷电线"
        }
        'HdrCapabilityGateBackoff|HdrCapabilityGateRetryLimit' {
            $description = "Windows 暂未报告 XDR 支持 HDR。控件会按原定间隔重新检查。"
            "等待 HDR 支持"
        }
        'UsbPresentAwaitingDisplayTarget' {
            $description = "已识别 Apple USB 设备，正在等 Windows 发布 XDR 的 DisplayPort 视频路径。内屏可以继续使用。"
            "等待 Windows 识别外屏视频"
        }
        'ExternalTargetAmbiguous' {
            $description = "Windows 报告了多个可能的外屏目标。控件正在等待能唯一确认的 Studio Display XDR 路径。"
            "等待确认 XDR 外屏"
        }
        'DisplayTopologyUnavailable' {
            $description = "Windows 的显示拓扑暂时无法读取，控件正在重新检测。"
            "等待 Windows 显示拓扑"
        }
        'ExternalOnlySwitchExhausted' {
            $description = "四次外屏切换尝试已结束。下一次连接或显示拓扑变化会触发重新检测。"
            "等待新的外屏连接"
        }
        'ResolutionModeTableBackoff|ResolutionModeTableRetryLimit' {
            $percent = 30
            $description = "Windows 已识别 XDR，5K60 模式表仍待恢复。控件正在等待下一次探测。"
            "等待 5K60 模式"
        }
        'ExternalTargetCapabilitiesSettling|HdrOpenResolutionSettle' {
            $percent = [Math]::Max(30, $percent)
            $description = "XDR 视频路径已活动，正在等 Windows 发布 5K 模式和 HDR 能力。"
            "等待 Windows 发布显示能力"
        }
        'LightweightHdrCooldown|HdrSupportedInactive' {
            $description = "5K60 已通过检查。控件会请求开启 HDR，并验证 Windows 报告的颜色模式。"
            "开启并验证 HDR"
        }
        'LightweightHdrLaunchFailed|HdrSupportedButSetterMissing' {
            $description = "5K60 已通过检查。HDR 开启命令暂时无法执行，详情记录在控制器日志中。"
            "HDR 开启暂缓"
        }
        'HotplugTargetReady|ExternalOnlySwitchStarted' {
            $status = "Running"
            $percent = 10
            $description = "已识别 Studio Display XDR，正在确认或恢复仅外屏模式。"
            "确认 XDR 显示路径"
        }
        'ResolutionOrModeTableDegraded|HdrGateNeedsRebuild' {
            $status = "Running"
            $percent = [Math]::Max(10, $percent)
            $description = "控件已识别到需要修复的显示配置，正在等待修复进程报告实际阶段。"
            "准备启动显示修复"
        }
        '^ExistingRepairMonitor$' {
            if ($Decision.Action -ne "Waiting") { return }
            $status = "Running"
            $percent = 4
            $description = "显示修复进程正在运行。控件正在等待它报告当前阶段。"
            "显示修复正在运行"
        }
        'IntegratedRepairCooldown|BlockedByForegroundPolicy|ElevatedTaskUnavailable' {
            $description = "当前修复已暂缓。可以在详情里查看当前状态和上一次修复记录。"
            "等待修复条件"
        }
        default { return }
    }

    $updatedAt = ConvertTo-StudioDisplayProgressTime $Decision.UpdatedAt
    if ($status -eq "Running" -and $updatedAt -lt [DateTimeOffset]::Now.AddSeconds(-60)) {
        $status = "Waiting"
    }
    return [pscustomobject]@{
        Version = 1
        Status = $status
        Percent = $percent
        Stage = $stage
        Description = $description
        TechnicalDetail = [string]$Decision.Detail
        Mode = "Automatic"
        UpdatedAt = $Decision.UpdatedAt
        LogPath = ""
        History = @([pscustomobject]@{ UpdatedAt = $Decision.UpdatedAt; Stage = $stage; Description = $description; Status = $status })
    }
}

function Get-StudioDisplayRepairProgress {
    param(
        [Parameter(Mandatory = $true)][string]$InstallRoot,
        [string]$LogPath,
        [switch]$RunningHint
    )

    $latest = $null
    if ($LogPath) {
        $latest = Read-StudioDisplayProgressJson -Path ([IO.Path]::ChangeExtension($LogPath, ".progress.json"))
    }
    else {
        $reports = Join-Path $InstallRoot "reports"
        $reportsDirectory = Get-Item -LiteralPath $reports -ErrorAction SilentlyContinue
        if ($reportsDirectory -and $reportsDirectory.PSIsContainer) {
            $files = @(Get-ChildItem -LiteralPath $reports -Filter "StudioDisplay*.progress.json" -File -ErrorAction SilentlyContinue |
                Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 8)
            foreach ($file in $files) {
                $candidate = Read-StudioDisplayProgressJson -Path $file.FullName
                if (-not $candidate) { continue }
                if (-not $latest) { $latest = $candidate }
                if ($candidate.Status -in @("Running", "Waiting") -and (Test-StudioDisplayProgressOwner $candidate)) {
                    return $candidate
                }
            }
        }

        $decision = Read-StudioDisplayProgressJson -Path (Join-Path $InstallRoot "StudioDisplayHotplugPipelineDecision.json")
        $decisionProgress = ConvertFrom-StudioDisplayPipelineDecision $decision
        if ($decisionProgress -and
            (-not $latest -or (ConvertTo-StudioDisplayProgressTime $decisionProgress.UpdatedAt) -gt (ConvertTo-StudioDisplayProgressTime $latest.UpdatedAt))) {
            if ($decision.Stage -eq "CodeZeroAlreadyHealthy" -and $latest.Status -eq "Succeeded") {
                # Keep the complete run, its mode, step history and log for the details window.
                return $latest
            }
            if ($latest) {
                $decisionProgress.LogPath = [string]$latest.LogPath
                if ($latest.Mode -eq "Automatic" -and $latest.Status -in @("Failed", "Waiting") -and
                    $decision.Stage -match '^HdrCapabilityGateWaiting') {
                    $decisionProgress.Percent = [Math]::Max($decisionProgress.Percent, [int]$latest.Percent)
                }
                $decisionProgress.History = @($latest.History | Where-Object { $_ }) + @($decisionProgress.History)
            }
            elseif ($decisionProgress.Status -eq "Waiting") {
                $failure = Read-StudioDisplayProgressJson -Path (Join-Path $InstallRoot "StudioDisplayLastFailureState.json")
                if ($failure.RepairLog -and [IO.File]::Exists([string]$failure.RepairLog)) {
                    $decisionProgress.LogPath = [string]$failure.RepairLog
                }
            }
            return $decisionProgress
        }
    }

    if ($latest) {
        if ($latest.Status -eq "Running" -and -not $RunningHint -and -not (Test-StudioDisplayProgressOwner $latest)) {
            $latest.Status = "Waiting"
            $latest.Stage = "等待最终验证结果"
            $latest.Description = "上一次修复进程已退出，控件还没有收到最终验证结果。"
        }
        return $latest
    }

    return [pscustomobject]@{
        Version = 1
        Status = if ($RunningHint) { "Running" } else { "Idle" }
        Percent = 0
        Stage = if ($RunningHint) { "等待修复进程" } else { "没有正在执行的修复" }
        Description = if ($RunningHint) { "修复已排队，正在等待进程报告第一个阶段。" } else { "这里会显示自动或手动修复的阶段、结果和记录。" }
        UpdatedAt = $null
        LogPath = $LogPath
        History = @()
    }
}
