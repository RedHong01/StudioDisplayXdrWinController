[CmdletBinding()]
param(
    [string]$Reason = "scheduled hot-plug HDR repair",
    [switch]$ValidateOnly
)

$ErrorActionPreference = "Continue"

function Resolve-StudioDisplayPowerShellExe {
    $candidates = @(
        (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"),
        (Join-Path $PSHOME "powershell.exe")
    )

    foreach ($candidate in $candidates) {
        if (-not [string]::IsNullOrWhiteSpace($candidate) -and (Test-Path -LiteralPath $candidate)) {
            return $candidate
        }
    }

    $command = Get-Command powershell.exe -ErrorAction SilentlyContinue
    if ($command -and (Test-Path -LiteralPath $command.Source)) {
        return $command.Source
    }

    return "powershell.exe"
}

$scriptRoot = $PSScriptRoot
$reportsRoot = Join-Path $scriptRoot "reports"
$integratedRepairScript = Join-Path $scriptRoot "Repair-StudioDisplayIntegrated.ps1"
$resolutionLadderScript = Join-Path $scriptRoot "Test-StudioDisplayResolutionLadder.ps1"
$advancedColorScript = Join-Path $scriptRoot "Get-StudioDisplayAdvancedColorState.ps1"
$brightnessHidScript = Join-Path $scriptRoot "StudioDisplayHid.ps1"
$logPath = Join-Path $reportsRoot ("StudioDisplayAutoIntegratedRepair-{0}.log" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
$launcherLog = Join-Path $reportsRoot "StudioDisplayAutoRepairTask.log"
$knownGoodStateFile = Join-Path $scriptRoot "StudioDisplayKnownGoodState.json"
$lastFailureStateFile = Join-Path $scriptRoot "StudioDisplayLastFailureState.json"
$hdrGateBlockStateFile = Join-Path $scriptRoot "StudioDisplayHdrGateBlockState.json"
$physicalReenumerationStateFile = Join-Path $scriptRoot "StudioDisplayPhysicalReenumerationState.json"
$script:reconnectUsedForRepair = $null
$automationMaintenanceStateFile = Join-Path $scriptRoot "StudioDisplayAutomationMaintenanceState.json"
$repairStatusScript = Join-Path $scriptRoot "StudioDisplayRepairStatus.ps1"
$powershellExe = Resolve-StudioDisplayPowerShellExe

New-Item -ItemType Directory -Force -Path $reportsRoot -ErrorAction SilentlyContinue | Out-Null

$recordRepairProgress = -not $ValidateOnly -and (Test-Path -LiteralPath $repairStatusScript)
if ($recordRepairProgress) {
    . $repairStatusScript
}

function Write-AutoRepairLog {
    param([string]$Message)

    $line = "{0} {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"), $Message
    Add-Content -LiteralPath $launcherLog -Value $line -Encoding utf8 -ErrorAction SilentlyContinue
}

function Write-AutoRepairProgress {
    param([string]$Status, [int]$Percent, [string]$Stage, [string]$Description)

    if ($recordRepairProgress) {
        Set-StudioDisplayRepairStatus -Status $Status -Percent $Percent -Stage $Stage -Description $Description
    }
}

function Complete-AutoRepairProgress {
    param([int]$ExitCode)

    if (-not $recordRepairProgress) { return }
    if ($ExitCode -eq 0) {
        Write-AutoRepairProgress -Status Succeeded -Percent 100 -Stage "修复完成" -Description "自动任务已验证 XDR 当前工作在 5K、Windows 已发布 5K60 模式、HDR 已启用，并且亮度控制接口可以响应。"
        return
    }
    if ($ExitCode -eq 8) {
        Write-AutoRepairProgress -Status Waiting -Percent 0 -Stage "等待外屏稳定" -Description "本次检查未能确认 XDR 是当前唯一活动的显示器。Windows 再次识别到稳定的外屏路径后，托盘会继续评估恢复。"
        return
    }

    $failure = $null
    try {
        if (Test-Path -LiteralPath $lastFailureStateFile) {
            $savedFailure = Get-Content -LiteralPath $lastFailureStateFile -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
            if ($ExitCode -eq 7 -or $savedFailure.RepairLog -eq $logPath) { $failure = $savedFailure }
        }
    }
    catch {
        Write-Verbose "Could not read the final repair result: $($_.Exception.Message)"
    }

    if ($failure -and ($failure.AppleUsbRebootRequired -or $failure.WindowsRestartRequired)) {
        $description = if ($failure.Current5K -and $failure.FiveK60Enumerated) {
            "本轮已结束，5K60 已可用，HDR 仍待恢复。Windows 为这次 Apple USB 配置返回了 3010。重新连接雷电线后，控件会再次检查 HDR。"
        }
        else {
            "本轮已结束。Windows 为这次 Apple USB 配置返回了 3010。控件会单独检查 5K60，并在显示器重新连接后复查 HDR。"
        }
        Write-AutoRepairProgress -Status Waiting -Percent 0 -Stage "本轮已结束，等待重新连接" -Description $description
        return
    }
    if ($ExitCode -eq 7) {
        Write-AutoRepairProgress -Status Waiting -Percent 56 -Stage "等待显示器重新连接" -Description "当前 5K60 可以使用。系统需要先重新枚举 XDR 的雷电和 Apple USB 设备，再判断 HDR 是否可以恢复。"
        return
    }

    if ($ExitCode -eq 2 -or ($failure -and -not $failure.FiveK60Enumerated)) {
        Write-AutoRepairProgress -Status Failed -Percent 0 -Stage "未恢复 5K60" -Description "Windows 当前的 5K 输出或 5K60 模式表未通过检查。详细日志记录了显示链路和模式表的最后状态。"
    }
    elseif ($ExitCode -eq 3 -or ($failure -and -not $failure.HdrActive)) {
        Write-AutoRepairProgress -Status Failed -Percent 0 -Stage "HDR 未通过验证" -Description "Windows 仍未进入 HDR 模式。详细日志记录了系统报告的 HDR 能力和 Apple USB 接口状态。"
    }
    elseif ($ExitCode -eq 5 -or ($failure -and -not $failure.BrightnessOk)) {
        Write-AutoRepairProgress -Status Failed -Percent 0 -Stage "亮度控制未通过验证" -Description "显示模式已就绪，XDR 的亮度控制接口未通过读回检查。"
    }
    else {
        Write-AutoRepairProgress -Status Failed -Percent 0 -Stage "修复未通过验证" -Description "自动任务返回退出码 $ExitCode。详细日志记录了最后的检查结果。"
    }
}

function Get-AutoRepairSystemBootTime {
    try {
        $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        if ($os -and $os.LastBootUpTime) {
            return [DateTime]$os.LastBootUpTime
        }
    }
    catch {
        Write-AutoRepairLog "Could not read system boot time: $($_.Exception.Message)"
    }

    return [DateTime]::MinValue
}

function Get-AutoRepairConnectionSnapshot {
    & {
        . $brightnessHidScript
        Get-StudioDisplayConnectionSnapshot
    }
}

function Get-AutoRepairStateUpdatedAt {
    param([object]$State)

    if (-not $State) {
        return [DateTime]::MinValue
    }

    $updatedAt = [DateTime]::MinValue
    if ($State.PSObject.Properties.Name -contains "UpdatedAt") {
        [void][DateTime]::TryParse([string]$State.UpdatedAt, [ref]$updatedAt)
    }

    if ($updatedAt -eq [DateTime]::MinValue -and $State.PSObject.Properties.Name -contains "Failure" -and $State.Failure) {
        return Get-AutoRepairStateUpdatedAt -State $State.Failure
    }

    return $updatedAt
}

function Get-AutoRepairPhysicalReenumerationMarker {
    if (-not (Test-Path -LiteralPath $physicalReenumerationStateFile)) {
        return $null
    }

    try {
        $marker = Get-Content -LiteralPath $physicalReenumerationStateFile -Raw -ErrorAction Stop | ConvertFrom-Json
        $markerUpdatedAt = Get-AutoRepairStateUpdatedAt -State $marker
        if ($marker.Version -ne 2 -or $markerUpdatedAt -eq [DateTime]::MinValue -or $markerUpdatedAt -gt (Get-Date)) {
            return $null
        }

        $bootTime = Get-AutoRepairSystemBootTime
        if ($bootTime -gt [DateTime]::MinValue -and $markerUpdatedAt -lt $bootTime) {
            return $null
        }

        $event = [string]$marker.Event
        if ($event -ne "Reconnected") {
            return $null
        }

        return [pscustomobject]@{
            UpdatedAt = $markerUpdatedAt
            Event = $event
            Reason = [string]$marker.Reason
            Path = $physicalReenumerationStateFile
        }
    }
    catch {
        Write-AutoRepairLog "Could not read Studio Display physical re-enumeration marker: $($_.Exception.Message)"
        return $null
    }
}

function Clear-AutoRepairPhysicalGateIfReenumerated {
    param(
        [object]$GateState,
        [object]$LastFailureState
    )

    $marker = Get-AutoRepairPhysicalReenumerationMarker
    if (-not $marker) {
        return $false
    }

    $gateUpdatedAt = Get-AutoRepairStateUpdatedAt -State $GateState
    $failureUpdatedAt = Get-AutoRepairStateUpdatedAt -State $LastFailureState
    $latestGateEvidenceAt = $gateUpdatedAt
    if ($failureUpdatedAt -gt $latestGateEvidenceAt) {
        $latestGateEvidenceAt = $failureUpdatedAt
    }

    if ($latestGateEvidenceAt -eq [DateTime]::MinValue -or $marker.UpdatedAt -le $latestGateEvidenceAt) {
        return $false
    }

    try {
        foreach ($path in $hdrGateBlockStateFile, $lastFailureStateFile) {
            if (Test-Path -LiteralPath $path) {
                Remove-Item -LiteralPath $path -Force -ErrorAction Stop
            }
        }
    }
    catch {
        Write-AutoRepairLog "Could not consume the confirmed reconnect: $($_.Exception.Message)"
        return $false
    }
    $script:reconnectUsedForRepair = $marker
    Write-AutoRepairLog "Cleared HDR physical re-enumeration gate because a Studio Display physical re-enumeration marker is newer than the persisted gate/failure. markerEvent=$($marker.Event) markerUpdatedAt=$($marker.UpdatedAt.ToString('o')) evidenceUpdatedAt=$($latestGateEvidenceAt.ToString('o'))"
    return $true
}

function Receive-AutoRepairNativeHdrRequest {
    param([bool]$HdrQueryKnown = $true)

    $marker = Get-AutoRepairPhysicalReenumerationMarker
    if (-not $marker) { return $false }
    $ticks = $marker.UpdatedAt.ToUniversalTime().Ticks
    $path = Join-Path $reportsRoot "StudioDisplayNativeHdrReconnect-$ticks.pending"
    if (-not [IO.File]::Exists($path)) { return $false }
    if (-not $HdrQueryKnown) {
        $script:nativeRequestDeferred = $true
        Write-AutoRepairLog "The HDR probe was inconclusive. Preserving the pending reconnect request for a stable probe."
        return $false
    }
    $claimed = [IO.Path]::ChangeExtension($path, "claimed")
    try {
        [IO.File]::Move($path, $claimed)
        $request = [IO.File]::ReadAllText($claimed) | ConvertFrom-Json -ErrorAction Stop
        $connection = Get-AutoRepairConnectionSnapshot
        if (-not ($Connection.Known -and $Connection.CanSwitch -and $Connection.ExternalOnly -and
                $request.TargetKey -and $request.TargetKey -eq $Connection.StudioTargetKey -and
                $request.MonitorDevicePath -and $request.MonitorDevicePath -eq $Connection.StudioMonitorDevicePath)) {
            $script:nativeRequestDeferred = $true
            Write-AutoRepairLog "The XDR target changed since the tray requested native HDR recovery. Discarded request for reconnect $ticks."
            return $false
        }
        Write-AutoRepairLog "Claimed native HDR recovery for verified reconnect $ticks, target=$($request.TargetKey)."
        return $true
    }
    catch {
        $script:nativeRequestDeferred = $true
        Write-AutoRepairLog "Could not claim native HDR recovery for reconnect ${ticks}: $($_.Exception.Message)"
        return $false
    }
}

function Save-AutoRepairMaintenanceState {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Stage,
        [Parameter(Mandatory = $true)]
        [string]$Action,
        [string]$Detail = "",
        [object]$State = $null,
        [object]$GateState = $null
    )

    try {
        $maintenanceState = [ordered]@{
            Version = 1
            UpdatedAt = (Get-Date).ToString("o")
            Stage = $Stage
            Action = $Action
            Detail = $Detail
            Gate = if ($GateState) {
                [ordered]@{
                    RequiresPhysicalReenumeration = [bool]$GateState.RequiresPhysicalReenumeration
                    AppleUsbRebootRequired = [bool]$GateState.AppleUsbRebootRequired
                    BlockedUntil = [string]$GateState.BlockedUntil
                    Reason = [string]$GateState.Reason
                    UpdatedAt = [string]$GateState.UpdatedAt
                }
            } else { $null }
            Current = if ($State) {
                [ordered]@{
                    Current5K = [bool]$State.Current5K
                    FiveK60Enumerated = [bool]$State.FiveK60Enumerated
                    HdrSupported = [bool]$State.HdrSupported
                    HdrActive = [bool]$State.HdrActive
                    BrightnessOk = [bool]$State.BrightnessOk
                    Detail = [string]$State.Detail
                }
            } else { $null }
            SuccessPrerequisites = @(
                "Do not run disruptive repair when stable 5K60 is already present and Windows still says HighDynamicRangeSupported=False after Apple USB failed-start evidence.",
                "Wait for reconnect, resume, reboot, or a later probe where HighDynamicRangeSupported=True before SET_HDR_STATE.",
                "If Apple USB repair saw pnputil 3010, do not run HDR identity rollback again until Windows has completed device configuration through reboot or full physical re-enumeration.",
                "Keep brightness and 5K visible state intact while the HDR capability gate is closed."
            )
        }

        $maintenanceState | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $automationMaintenanceStateFile -Encoding ascii -ErrorAction Stop
    }
    catch {
        Write-AutoRepairLog "Could not save auto repair maintenance state: $($_.Exception.Message)"
    }
}

function Clear-AutoRepairStaleMaintenanceStateAfterBoot {
    param([string]$Reason = "automatic")

    if (-not (Test-Path -LiteralPath $automationMaintenanceStateFile)) {
        return $false
    }

    try {
        $maintenanceState = Get-Content -LiteralPath $automationMaintenanceStateFile -Raw -ErrorAction Stop | ConvertFrom-Json
        $updatedAt = Get-AutoRepairStateUpdatedAt -State $maintenanceState
        $bootTime = Get-AutoRepairSystemBootTime
        if ($bootTime -gt [DateTime]::MinValue -and $updatedAt -gt [DateTime]::MinValue -and $updatedAt -lt $bootTime) {
            Remove-Item -LiteralPath $automationMaintenanceStateFile -Force -ErrorAction SilentlyContinue
            Write-AutoRepairLog "Cleared stale Studio Display automation maintenance state because the machine rebooted after it was recorded. reason=$Reason updatedAt=$($updatedAt.ToString('o')) boot=$($bootTime.ToString('o'))"
            return $true
        }
    }
    catch {
        Write-AutoRepairLog "Could not evaluate stale automation maintenance state for $Reason`: $($_.Exception.Message)"
    }

    return $false
}

function Test-AutoRepairRepairLogMarksAppleUsbRebootRequired {
    param([string]$RepairLogText)

    return [bool](
        $RepairLogText -match 'APPLE_USB_REBOOT_REQUIRED=True' -or
        $RepairLogText -match 'Restart result for Apple USB[^\r\n]*\bexitCode=3010\b' -or
        $RepairLogText -match 'Apple USB/HID interface repair:\s*pnputil:\s*System reboot is needed to complete configuration operations'
    )
}

function Test-AutoRepairRepairLogFileMarksAppleUsbRebootRequired {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        return $false
    }

    try {
        $text = Get-Content -LiteralPath $Path -Raw -ErrorAction Stop
        return Test-AutoRepairRepairLogMarksAppleUsbRebootRequired -RepairLogText $text
    }
    catch {
        Write-AutoRepairLog "Could not inspect repair log for reboot-required evidence: $($_.Exception.Message)"
        return $false
    }
}

function Test-AutoRepairRepairLogNeedsQuietSettle {
    param([string]$Path)

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        return $false
    }

    try {
        $tail = (Get-Content -LiteralPath $Path -Tail 160 -ErrorAction Stop) -join "`n"
        return [bool](
            $tail -match 'Apple USB/HID interface repair exit code: 124 \(timed out\)' -or
            $tail -match 'TIMING label="Apple USB/HID interface repair".*timedOut=True'
        )
    }
    catch {
        Write-AutoRepairLog "Could not inspect repair log quiet-settle state: $($_.Exception.Message)"
        return $false
    }
}

function Wait-AutoRepairRepairLogQuiet {
    param(
        [string]$Path,
        [int]$QuietSeconds = 18,
        [int]$TimeoutSeconds = 90
    )

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path)) {
        return
    }

    $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if (-not $item) {
        return
    }

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $lastWriteUtc = $item.LastWriteTimeUtc
    Write-AutoRepairLog "Repair log contains a timed-out Apple USB stage; waiting up to ${TimeoutSeconds}s for late reboot-required evidence before saving failure state. Log=$Path"

    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 3
        $item = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
        if (-not $item) {
            return
        }

        if ($item.LastWriteTimeUtc -gt $lastWriteUtc) {
            $lastWriteUtc = $item.LastWriteTimeUtc
        }

        $quietFor = ([DateTime]::UtcNow - $lastWriteUtc).TotalSeconds
        if ($quietFor -ge $QuietSeconds) {
            Write-AutoRepairLog "Repair log stayed quiet for $([int]$quietFor)s after a timed-out Apple USB stage; failure classification can now include any late evidence."
            return
        }
    }

    Write-AutoRepairLog "Repair log did not become quiet within ${TimeoutSeconds}s after a timed-out Apple USB stage; saving best available failure evidence."
}

function Test-AutoRepairPhysicalReenumerationGateActive {
    param(
        [Parameter(Mandatory = $true)]
        [object]$State
    )

    try {
        $gateState = $null
        if (Test-Path -LiteralPath $hdrGateBlockStateFile) {
            $gateState = Get-Content -LiteralPath $hdrGateBlockStateFile -Raw -ErrorAction Stop | ConvertFrom-Json
        }

        $lastFailure = $null
        if (Test-Path -LiteralPath $lastFailureStateFile) {
            $lastFailure = Get-Content -LiteralPath $lastFailureStateFile -Raw -ErrorAction Stop | ConvertFrom-Json
        }

        if ($lastFailure) {
            $lastFailureUpdatedAtForBoot = Get-AutoRepairStateUpdatedAt -State $lastFailure
            $bootTimeForFailure = Get-AutoRepairSystemBootTime
            if ($bootTimeForFailure -gt [DateTime]::MinValue -and $lastFailureUpdatedAtForBoot -gt [DateTime]::MinValue -and $lastFailureUpdatedAtForBoot -lt $bootTimeForFailure) {
                Remove-Item -LiteralPath $lastFailureStateFile -Force -ErrorAction SilentlyContinue
                Write-AutoRepairLog "Cleared stale Studio Display last failure state because the machine rebooted after it was recorded. updatedAt=$($lastFailureUpdatedAtForBoot.ToString('o')) boot=$($bootTimeForFailure.ToString('o'))"
                $lastFailure = $null
            }
        }

        $lastFailureLogMarksRebootRequired = [bool](
            $lastFailure -and
            ($lastFailure.PSObject.Properties.Name -contains "RepairLog") -and
            (Test-AutoRepairRepairLogFileMarksAppleUsbRebootRequired -Path ([string]$lastFailure.RepairLog))
        )
        if ($lastFailureLogMarksRebootRequired -and -not [bool]$lastFailure.AppleUsbRebootRequired) {
            $lastFailure | Add-Member -NotePropertyName AppleUsbRebootRequired -NotePropertyValue $true -Force
            $lastFailure | Add-Member -NotePropertyName NextAction -NotePropertyValue "Windows reported pnputil 3010/reboot-required while rebuilding the Apple USB control interface. Preserve 5K60/brightness, stop HDR identity rollback, and retry only after reboot, resume, or a full Thunderbolt/USB physical re-enumeration." -Force
            $lastFailure |
                ConvertTo-Json -Depth 5 |
                Set-Content -LiteralPath $lastFailureStateFile -Encoding ascii -ErrorAction SilentlyContinue
            Write-AutoRepairLog "Upgraded existing Studio Display last failure state to AppleUsbRebootRequired=True from repair-log pnputil 3010 evidence. File=$lastFailureStateFile"
        }

        if (Clear-AutoRepairPhysicalGateIfReenumerated -GateState $gateState -LastFailureState $lastFailure) {
            return $false
        }

        if (-not $gateState -or -not [bool]$gateState.RequiresPhysicalReenumeration) {
            $classification = if ($lastFailure) { [string]$lastFailure.Classification } else { "" }
            $lastFailureRequiresPhysical = [bool](
                $lastFailure -and
                (
                    [bool]$lastFailure.AppleUsbReferenceModeFailedStart -or
                    [bool]$lastFailure.AppleUsbRebootRequired -or
                    $lastFailureLogMarksRebootRequired -or
                    $classification -match 'AppleUsbReferenceModeFailedStart|AppleUsbRebootRequired|RebootRequired'
                )
            )

            if (-not $lastFailureRequiresPhysical) {
                return $false
            }

            $gateState = [pscustomobject]@{
                Version = 1
                BlockedUntil = (Get-Date).AddHours(12).ToString("o")
                Count = 1
                RequiresPhysicalReenumeration = $true
                AppleUsbRebootRequired = [bool]($lastFailure.AppleUsbRebootRequired -or $lastFailureLogMarksRebootRequired)
                Reason = "auto repair restored physical gate from last failure"
                UpdatedAt = (Get-Date).ToString("o")
            }
            $gateState | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $hdrGateBlockStateFile -Encoding ascii -ErrorAction SilentlyContinue
            $logEvidenceText = if ($lastFailureLogMarksRebootRequired) { " repairLogContains3010=True" } else { "" }
            Write-AutoRepairLog "Restored HDR physical re-enumeration gate from last failure state before running disruptive repair. classification=$classification$logEvidenceText"
        }

        $updatedAt = [DateTime]::MinValue
        [void][DateTime]::TryParse([string]$gateState.UpdatedAt, [ref]$updatedAt)
        $bootTime = Get-AutoRepairSystemBootTime
        if ($bootTime -gt [DateTime]::MinValue -and $updatedAt -gt [DateTime]::MinValue -and $updatedAt -lt $bootTime) {
            Remove-Item -LiteralPath $hdrGateBlockStateFile -Force -ErrorAction SilentlyContinue
            Write-AutoRepairLog "Cleared HDR physical re-enumeration gate because the machine rebooted after it was recorded."
            return $false
        }

        if ($State.HdrSupported -or $State.HdrActive) {
            Remove-Item -LiteralPath $hdrGateBlockStateFile -Force -ErrorAction SilentlyContinue
            Write-AutoRepairLog "Cleared HDR physical re-enumeration gate because HDR support/active state is now visible."
            return $false
        }

        $gateStillMatches = [bool](
            $State.Current5K -and
            $State.FiveK60Enumerated -and
            -not $State.HdrSupported -and
            -not $State.HdrActive
        )
        $restartOnlyGate = [bool](
            $gateState.AppleUsbRebootRequired -or $lastFailure.AppleUsbRebootRequired -or $lastFailure.WindowsRestartRequired
        )

        if ($gateStillMatches) {
            $stage = if ($restartOnlyGate) { "HdrGateWaitingForWindowsRestart" } else { "HdrGateWaitingForPhysicalReenumeration" }
            $action = if ($restartOnlyGate) { "WaitForRestartOrReconnect" } else { "SkipDeepRepair" }
            $detail = if ($restartOnlyGate) {
                "5K60 is stable and HDR is unavailable. Apple USB configuration returned 3010. A confirmed new connection or Windows restart allows another evaluation."
            }
            else {
                "Preflight still matches the last HDR physical gate: 5K60 is stable, but HighDynamicRangeSupported=False."
            }
            Save-AutoRepairMaintenanceState -Stage $stage -Action $action -Detail $detail -State $State -GateState $gateState
            return $true
        }

        $persistedAppleUsbRebootGate = [bool](
            [bool]$gateState.AppleUsbRebootRequired -or
            ($lastFailure -and [bool]$lastFailure.AppleUsbRebootRequired) -or
            $lastFailureLogMarksRebootRequired
        )
        if ($persistedAppleUsbRebootGate) {
            $stage = if ($restartOnlyGate) { "HdrGateWaitingForWindowsRestart" } else { "HdrGateWaitingForPhysicalReenumeration" }
            $action = if ($restartOnlyGate) { "WaitForRestartOrReconnect" } else { "SkipDeepRepair" }
            $detail = if ($restartOnlyGate) {
                "Apple USB configuration returned 3010. Defer disruptive work until a confirmed new connection or Windows restart. Check the video path independently."
            }
            else {
                "Persisted Apple USB reboot-required gate is active. Skipping deep repair until reboot, resume, or full Thunderbolt/USB physical re-enumeration even if the current probe is partially degraded."
            }
            Save-AutoRepairMaintenanceState -Stage $stage -Action $action -Detail $detail -State $State -GateState $gateState
            Write-AutoRepairLog "Skipped disruptive repair because the persisted Apple USB reboot-required gate is still active and HDR support is not visible. restartOnlyGate=$restartOnlyGate"
            return $true
        }
    }
    catch {
        Write-AutoRepairLog "Could not evaluate HDR physical re-enumeration gate: $($_.Exception.Message)"
    }

    return $false
}

function Get-AutoRepairAppleUsbState {
    $state = [ordered]@{
        QueryOk = $false
        Error = $null
        DeviceCount = 0
        FailedCount = 0
        FailedMi08Mi09Count = 0
        FailedMi08Mi09 = @()
    }

    try {
        $devices = @(Get-PnpDevice -PresentOnly -ErrorAction Stop |
            Where-Object { $_.InstanceId -match 'VID_05AC&PID_1116' } |
            Select-Object Class, FriendlyName, Status, Problem, ConfigManagerErrorCode, InstanceId)

        $failed = @($devices | Where-Object {
            $statusNotOk = [bool]($_.Status -and $_.Status -ne "OK")
            $problemText = [string]$_.Problem
            $problemNotOk = [bool]($problemText -and $problemText -ne "CM_PROB_NONE")
            $configText = [string]$_.ConfigManagerErrorCode
            $configNotOk = [bool]($configText -and $configText -notin @("0", "CM_PROB_NONE"))
            $statusNotOk -or $problemNotOk -or $configNotOk
        })
        $failedMi08Mi09 = @($failed | Where-Object { $_.InstanceId -match 'MI_08|MI_09' })

        $state.QueryOk = $true
        $state.DeviceCount = $devices.Count
        $state.FailedCount = $failed.Count
        $state.FailedMi08Mi09Count = $failedMi08Mi09.Count
        $state.FailedMi08Mi09 = @($failedMi08Mi09 | ForEach-Object {
            [pscustomobject]@{
                Class = $_.Class
                FriendlyName = $_.FriendlyName
                Status = $_.Status
                Problem = $_.Problem
                ConfigManagerErrorCode = $_.ConfigManagerErrorCode
                InstanceId = $_.InstanceId
            }
        })
    }
    catch {
        $state.Error = $_.Exception.Message
    }

    return [pscustomobject]$state
}

function Test-AutoRepairCodeZeroState {
    $resolutionOutput = @()
    $hdrOutput = @()
    $brightnessOutput = @()

    if (-not (Test-Path -LiteralPath $resolutionLadderScript)) {
        return [pscustomobject]@{
            Ready = $false
            Detail = "resolution ladder script missing"
        }
    }

    if (-not (Test-Path -LiteralPath $advancedColorScript)) {
        return [pscustomobject]@{
            Ready = $false
            Detail = "advanced color script missing"
        }
    }

    if (-not (Test-Path -LiteralPath $brightnessHidScript)) {
        return [pscustomobject]@{
            Ready = $false
            Detail = "brightness HID script missing"
        }
    }

    $resolutionOutput = @(& $powershellExe -NoProfile -ExecutionPolicy Bypass -File $resolutionLadderScript 2>&1)
    $resolutionExitCode = $LASTEXITCODE
    $resolutionText = ($resolutionOutput -join "`n")
    $hasCurrent5K = [bool]($resolutionText -match '(?m)^Current mode:[^\S\r\n]+5120x2880@')
    $has5K60Enumerated = [bool](
        $resolutionText -match '(?m)^5K 60Hz legacy Studio Display fallback[^\r\n]*[^\S\r\n]+5120[^\S\r\n]+2880[^\S\r\n]+60[^\S\r\n]+True(?:[^\S\r\n]|$)' -or
        $resolutionText -match '(?m)^Best enumerated mode:[^\S\r\n]+5120x2880@60Hz[^\S\r\n]*$'
    )

    $hdrOutput = @(& $powershellExe -NoProfile -ExecutionPolicy Bypass -File $advancedColorScript -SkipDxDiagFallback 2>&1)
    $hdrExitCode = $LASTEXITCODE
    $hdrText = ($hdrOutput -join "`n")
    $hdrActive = [bool]($hdrText -match '(?m)^[^\S\r\n]*ActiveColorMode[^\S\r\n]*:[^\S\r\n]*(?:DISPLAYCONFIG_ADVANCED_COLOR_MODE_)?HDR[^\S\r\n]*\r?$')
    $hdrSupported = [bool]($hdrText -match '(?m)^[^\S\r\n]*HighDynamicRangeSupported[^\S\r\n]*:[^\S\r\n]*True[^\S\r\n]*$')
    $hdrUnsupported = [bool]($hdrText -match '(?m)^[^\S\r\n]*HighDynamicRangeSupported[^\S\r\n]*:[^\S\r\n]*False[^\S\r\n]*\r?$')

    $brightnessOutput = @(& $powershellExe -NoProfile -ExecutionPolicy Bypass -File $brightnessHidScript -GetPercent 2>&1)
    $brightnessExitCode = $LASTEXITCODE
    $brightnessText = ($brightnessOutput -join "`n")
    $brightnessOk = [bool]($brightnessExitCode -eq 0 -and $brightnessText -match '(?m)^\s*\d+\s*$')
    $brightnessPercent = $null
    if ($brightnessOk -and $brightnessText -match '(?m)^\s*(\d+)\s*$') {
        $brightnessPercent = [int]$Matches[1]
    }

    $appleUsbState = Get-AutoRepairAppleUsbState

    $ready = [bool](
        $resolutionExitCode -eq 0 -and
        $hasCurrent5K -and
        $has5K60Enumerated -and
        $hdrExitCode -eq 0 -and
        $hdrSupported -and
        $hdrActive -and
        $brightnessOk
    )

    return [pscustomobject]@{
        Ready = $ready
        Detail = "resolutionExit=$resolutionExitCode,current5K=$hasCurrent5K,5K60Enumerated=$has5K60Enumerated,hdrExit=$hdrExitCode,hdrSupported=$hdrSupported,hdrActive=$hdrActive,brightnessExit=$brightnessExitCode,brightnessOk=$brightnessOk,appleUsbQueryOk=$($appleUsbState.QueryOk),appleUsbFailedMi08Mi09=$($appleUsbState.FailedMi08Mi09Count)"
        ResolutionExitCode = $resolutionExitCode
        Current5K = $hasCurrent5K
        FiveK60Enumerated = $has5K60Enumerated
        HdrExitCode = $hdrExitCode
        HdrSupported = $hdrSupported
        HdrUnsupported = $hdrUnsupported
        HdrActive = $hdrActive
        BrightnessExitCode = $brightnessExitCode
        BrightnessOk = $brightnessOk
        BrightnessPercent = $brightnessPercent
        AppleUsb = $appleUsbState
    }
}

function Save-AutoRepairKnownGoodState {
    param(
        [Parameter(Mandatory = $true)]
        [object]$State,
        [string]$Reason = "",
        [string]$RepairLog = ""
    )

    if (-not $State.Ready) {
        return
    }

    try {
        $knownGoodState = [pscustomobject]@{
            Version = 1
            UpdatedAt = (Get-Date).ToString("o")
            Reason = $Reason
            RepairLog = $RepairLog
            CodeZeroReady = [bool]$State.Ready
            Current5K = [bool]$State.Current5K
            FiveK60Enumerated = [bool]$State.FiveK60Enumerated
            HdrSupported = [bool]$State.HdrSupported
            HdrActive = [bool]$State.HdrActive
            BrightnessOk = [bool]$State.BrightnessOk
            BrightnessPercent = $State.BrightnessPercent
            AppleUsb = $State.AppleUsb
            ValidationDetail = $State.Detail
            SuccessRecipe = @(
                "Detect active MS_0001 monitor identity inside integrated repair.",
                "Use the Boot Camp-style monitor INF as the single default MS_0001 HDR identity; Generic/Digital Flat Panel fallback is diagnostic-only.",
                "Refresh Boot Camp-style monitor INF when MS_0001 uses monitor.inf, the generated driver package is missing, the current binding is not this project's oem*.inf, or the active EDID cache lacks HDR static metadata.",
                "Wait for the Boot Camp-style MS_0001 identity to settle before HDR, then retrain the Apple Studio Display XDR USB4 router when needed.",
                "Require current 5120x2880 and an enumerated 5120x2880@60 mode table entry.",
                "Require HighDynamicRangeSupported=True and ActiveColorMode=HDR.",
                "Require Studio Display HID brightness readback before returning code=0.",
                "Record Apple USB MI_08/MI_09 failures for diagnostics, but do not block code=0 when 5K60, HDR active, and brightness HID all validate."
            )
        }

        $knownGoodState |
            ConvertTo-Json -Depth 5 |
            Set-Content -LiteralPath $knownGoodStateFile -Encoding ascii
        Write-AutoRepairLog "Saved known-good Studio Display recovery state. File=$knownGoodStateFile"
    }
    catch {
        Write-AutoRepairLog "Could not save known-good Studio Display recovery state: $($_.Exception.Message)"
    }
}

function Save-AutoRepairFailureState {
    param(
        [Parameter(Mandatory = $true)]
        [object]$State,
        [int]$ExitCode,
        [string]$Reason = "",
        [string]$RepairLog = ""
    )

    try {
        $repairLogText = ""
        if (-not [string]::IsNullOrWhiteSpace($RepairLog) -and (Test-Path -LiteralPath $RepairLog)) {
            $repairLogText = Get-Content -LiteralPath $RepairLog -Raw -ErrorAction SilentlyContinue
        }

        $modeTableBlocked = [bool](-not $State.FiveK60Enumerated)
        $hdrGateClosed = [bool](
            -not $State.HdrSupported -and
            -not $State.HdrActive
        )
        $hdrGateBlocked = [bool](
            $State.Current5K -and
            $State.FiveK60Enumerated -and
            $hdrGateClosed
        )
        $appleUsbReferenceModeFailedStart = [bool](
            ($State.AppleUsb -and $State.AppleUsb.QueryOk -and [int]$State.AppleUsb.FailedMi08Mi09Count -gt 0) -or
            (
                $repairLogText -match 'CM_PROB_FAILED_START' -and
                (
                    $repairLogText -match 'VID_05AC&PID_1116&MI_08' -or
                    $repairLogText -match 'VID_05AC&PID_1116&MI_09'
                )
            )
        )
        $appleUsbRebootRequired = Test-AutoRepairRepairLogMarksAppleUsbRebootRequired -RepairLogText $repairLogText
        $physicalMarker = $script:reconnectUsedForRepair
        $physicalReenumerationAlreadyObserved = [bool]($appleUsbRebootRequired -and $hdrGateClosed -and $physicalMarker)
        $windowsRestartRequired = [bool]($appleUsbRebootRequired -and $hdrGateClosed)
        $physicalMarkerState = if ($physicalReenumerationAlreadyObserved) {
            [ordered]@{
                UpdatedAt = $physicalMarker.UpdatedAt.ToString("o")
                Event = [string]$physicalMarker.Event
                Reason = [string]$physicalMarker.Reason
            }
        }
        else {
            $null
        }
        $classification = if ($modeTableBlocked -and $hdrGateClosed -and $appleUsbReferenceModeFailedStart -and $appleUsbRebootRequired) {
            "ResolutionModeTableAndHdrGateBlockedWithAppleUsbReferenceModeFailedStartAndRebootRequired"
        }
        elseif ($modeTableBlocked -and $hdrGateClosed -and $appleUsbReferenceModeFailedStart) {
            "ResolutionModeTableAndHdrGateBlockedWithAppleUsbReferenceModeFailedStart"
        }
        elseif ($modeTableBlocked -and $hdrGateClosed) {
            "ResolutionModeTableAndHdrGateBlocked"
        }
        elseif ($hdrGateBlocked -and $appleUsbReferenceModeFailedStart -and $appleUsbRebootRequired) {
            "HdrGateBlockedWithAppleUsbReferenceModeFailedStartAndRebootRequired"
        }
        elseif ($hdrGateBlocked -and $appleUsbReferenceModeFailedStart) {
            "HdrGateBlockedWithAppleUsbReferenceModeFailedStart"
        }
        elseif ($hdrGateBlocked -and $appleUsbRebootRequired) {
            "HdrGateBlockedWithAppleUsbRebootRequired"
        }
        elseif ($hdrGateBlocked) {
            "HdrGateBlockedWithStable5K60"
        }
        elseif ($modeTableBlocked) {
            "ResolutionModeTableBlocked"
        }
        elseif (-not $State.BrightnessOk) {
            "BrightnessHidReadbackBlocked"
        }
        else {
            "Unknown"
        }

        $failureState = [pscustomobject]@{
            Version = 1
            UpdatedAt = (Get-Date).ToString("o")
            Reason = $Reason
            ExitCode = $ExitCode
            Classification = $classification
            RepairLog = $RepairLog
            Current5K = [bool]$State.Current5K
            FiveK60Enumerated = [bool]$State.FiveK60Enumerated
            HdrSupported = [bool]$State.HdrSupported
            HdrActive = [bool]$State.HdrActive
            BrightnessOk = [bool]$State.BrightnessOk
            BrightnessPercent = $State.BrightnessPercent
            AppleUsb = $State.AppleUsb
            AppleUsbReferenceModeFailedStart = $appleUsbReferenceModeFailedStart
            AppleUsbRebootRequired = $appleUsbRebootRequired
            WindowsRestartRequired = $windowsRestartRequired
            PhysicalReenumerationAlreadyObserved = $physicalReenumerationAlreadyObserved
            PhysicalReenumerationMarker = $physicalMarkerState
            ValidationDetail = $State.Detail
            NextAction = if ($physicalReenumerationAlreadyObserved) {
                "A verified reconnect opened this repair attempt. Apple USB configuration returned 3010 again. Preserve 5K60/brightness and reevaluate HDR after a Windows restart or the next verified connection."
            }
            elseif ($appleUsbRebootRequired -and $hdrGateClosed) {
                "Windows reported pnputil 3010/reboot-required while rebuilding the Apple USB control interface. Preserve 5K60/brightness, stop HDR identity rollback, and retry only after reboot, resume, or a full Thunderbolt/USB physical re-enumeration."
            }
            elseif ($modeTableBlocked -and $hdrGateClosed -and $appleUsbReferenceModeFailedStart) {
                "Do not keep sending HDR packets against this state. Preserve the current visible desktop, then use a fresh Boot Camp-style USB4/router re-enumeration on the next physical reconnect or controlled repair round; verify 5K60 mode table first, then HDR."
            }
            elseif ($modeTableBlocked -and $hdrGateClosed) {
                "Treat this as a mode-table/link identity failure before HDR. Rebuild Boot Camp-style identity and USB4 link, then re-check HDR only after 5K60 is enumerated."
            }
            elseif ($appleUsbReferenceModeFailedStart) {
                "Stop repeating HDR packets. Keep 5K60 and brightness, back off deep repair, and wait for a fresh Thunderbolt/USB4 physical re-enumeration or power-resume event before retrying."
            }
            elseif ($hdrGateBlocked) {
                "Stop repeating HDR packets. Keep 5K60 and brightness, and retry only after reconnect, resume, or a controlled identity/link refresh."
            }
            else {
                "Review the repair log before retrying disruptive topology, USB4, or HDR stages."
            }
        }

        $failureState |
            ConvertTo-Json -Depth 5 |
            Set-Content -LiteralPath $lastFailureStateFile -Encoding ascii
        Write-AutoRepairLog "Saved last failure state. classification=$classification File=$lastFailureStateFile"
    }
    catch {
        Write-AutoRepairLog "Could not save last failure state: $($_.Exception.Message)"
    }
}

function Wait-AutoRepairCodeZeroState {
    param(
        [Parameter(Mandatory = $true)]
        [object]$InitialState,
        [string]$RepairLog = "",
        [int]$TimeoutSeconds = 210,
        [int]$PollSeconds = 5
    )

    $state = $InitialState
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $waitReasonLogged = $false

    while (-not $state.Ready -and (Get-Date) -lt $deadline) {
        $shouldKeepWaiting = $true
        if ($RepairLog -and (Test-Path -LiteralPath $RepairLog)) {
            try {
                $tail = (Get-Content -LiteralPath $RepairLog -Tail 80 -ErrorAction Stop) -join "`n"
                if ($tail -match 'Integrated repair finished, but|Integrated repair finished successfully') {
                    $shouldKeepWaiting = $false
                }
                elseif ($tail -match 'Elevated integrated repair was launched|Running Studio Display XDR link refresh|Running external-only topology repair|Running advanced color validation|Running brightness HID get') {
                    $shouldKeepWaiting = $true
                }
            }
            catch {
                $shouldKeepWaiting = $true
            }
        }

        if (-not $shouldKeepWaiting) {
            break
        }

        if (-not $waitReasonLogged) {
            Write-AutoRepairLog "Child repair returned before final probes were ready; waiting for the elevated/in-progress repair transaction to settle before overriding the exit code. Current: $($state.Detail)"
            $waitReasonLogged = $true
        }

        Start-Sleep -Seconds $PollSeconds
        $state = Test-AutoRepairCodeZeroState
    }

    return $state
}

if ($ValidateOnly) {
    $codeZeroState = Test-AutoRepairCodeZeroState
    $exitCode = if ($codeZeroState.Ready) { 0 } else { 6 }
    if ($codeZeroState.Ready) {
        Save-AutoRepairKnownGoodState -State $codeZeroState -Reason "$Reason validate-only"
    }
    elseif (-not (Test-Path -LiteralPath $lastFailureStateFile)) {
        # A readback has no PnP operation result and cannot replace an earlier repair's evidence.
        Save-AutoRepairFailureState -State $codeZeroState -ExitCode $exitCode -Reason "$Reason validate-only"
    }
    Write-AutoRepairLog "Scheduled auto repair validate-only finished with exit code $exitCode. $($codeZeroState.Detail)"
    exit $exitCode
}

Write-AutoRepairLog "Scheduled auto repair started. Reason=$Reason Log=$logPath"
if ($recordRepairProgress) {
    Initialize-StudioDisplayRepairStatus -LogPath $logPath -Mode Automatic
    Write-AutoRepairProgress -Status Running -Percent 2 -Stage "检查自动修复条件" -Description "核对当前外屏路径，并检查 5K60、HDR 和亮度是否已经可用。"
}
Clear-AutoRepairStaleMaintenanceStateAfterBoot -Reason $Reason | Out-Null

if (-not (Test-Path -LiteralPath $integratedRepairScript)) {
    Write-AutoRepairLog "Integrated repair script is missing: $integratedRepairScript"
    Write-AutoRepairProgress -Status Failed -Percent 0 -Stage "无法开始修复" -Description "安装目录缺少完整修复脚本。"
    exit 1
}

try {
    $connection = Get-AutoRepairConnectionSnapshot
}
catch {
    Write-AutoRepairLog "Scheduled repair could not verify the current display path: $($_.Exception.Message)"
    Complete-AutoRepairProgress -ExitCode 8
    exit 8
}
if (-not ($connection.Known -and $connection.ExternalOnly)) {
    Write-AutoRepairLog "Scheduled repair deferred because Studio Display XDR is no longer the only verified active target. The tray will retry after topology settles."
    Complete-AutoRepairProgress -ExitCode 8
    exit 8
}

$preRepairState = Test-AutoRepairCodeZeroState
$script:nativeRequestDeferred = $false
$hdrQueryKnown = $preRepairState.HdrExitCode -eq 0 -and ($preRepairState.HdrUnsupported -or $preRepairState.HdrSupported)
$nativeRequest = Receive-AutoRepairNativeHdrRequest -HdrQueryKnown $hdrQueryKnown
if ($script:nativeRequestDeferred) {
    Complete-AutoRepairProgress -ExitCode 8
    exit 8
}
if ($preRepairState.Ready) {
    Save-AutoRepairKnownGoodState -State $preRepairState -Reason "$Reason preflight already healthy"
    Write-AutoRepairLog "Scheduled auto repair skipped disruptive repair because preflight is already code=0. $($preRepairState.Detail)"
    Write-AutoRepairProgress -Status Succeeded -Percent 100 -Stage "当前显示状态正常" -Description "5K60、HDR 和亮度控制已通过检查。"
    exit 0
}

$physicalGateActive = Test-AutoRepairPhysicalReenumerationGateActive -State $preRepairState
# With missing 5K, this gate only stays active for persisted Apple USB 3010 evidence.
# Require a successful mode probe before making changes to the video path.
$videoOnlyRepair = [bool](
    $physicalGateActive -and
    $preRepairState.ResolutionExitCode -eq 0 -and
    (-not $preRepairState.Current5K -or -not $preRepairState.FiveK60Enumerated)
)
if ($physicalGateActive -and -not $videoOnlyRepair) {
    if (Test-Path -LiteralPath $lastFailureStateFile) {
        Write-AutoRepairLog "Preserved existing Studio Display last failure state while the HDR physical re-enumeration gate is active; not overwriting repair-log evidence with a preflight-only snapshot."
    }
    else {
        Save-AutoRepairFailureState -State $preRepairState -ExitCode 7 -Reason "$Reason physical-reenumeration-gate"
    }
    Write-AutoRepairLog "Scheduled auto repair skipped disruptive repair because success prerequisites are not present: previous HDR failure requires a fresh Thunderbolt/USB physical re-enumeration. $($preRepairState.Detail)"
    Complete-AutoRepairProgress -ExitCode 7
    exit 7
}

$repairArgs = @(
    "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $integratedRepairScript,
    "-Apply", "-RequireConfirmedXdr", "-RestartAppleUsb4Router", "-AutomaticProgress", "-LogPath", $logPath
)
if ($videoOnlyRepair) {
    $repairArgs += @("-SkipHdr", "-SkipAppleUsbRepair")
    Write-AutoRepairLog "Starting 5K/brightness continuation under the existing Apple USB reboot-required gate. $($preRepairState.Detail)"
    Write-AutoRepairProgress -Status Running -Percent 5 -Stage "恢复 5K60 显示" -Description "Windows 仍有 Apple USB 配置待处理。控件会先独立恢复显示模式，再检查亮度和当前 HDR 状态。"
}
elseif ($nativeRequest -and $preRepairState.HdrExitCode -eq 0 -and $preRepairState.HdrUnsupported -and
        -not ($preRepairState.HdrSupported -or $preRepairState.HdrActive)) {
    $repairArgs += "-RecoverXdrNativeHdr"
    Write-AutoRepairLog "Starting native XDR HDR recovery for this confirmed connection."
    Write-AutoRepairProgress -Status Running -Percent 5 -Stage "恢复 XDR 原生 HDR" -Description "已确认雷电重新连接。Windows 尚未报告 HDR 支持，将复核外屏并分轮恢复显示链路。"
}

& $powershellExe @repairArgs
$exitCode = $LASTEXITCODE
if ($recordRepairProgress) {
    Initialize-StudioDisplayRepairStatus -LogPath $logPath -Mode Automatic -ResumeExisting
}
if ($exitCode -eq 8) {
    Write-AutoRepairLog "Integrated repair preflight observed a topology change. Keeping the previous repair history while the tray waits for Studio Display XDR."
    Complete-AutoRepairProgress -ExitCode $exitCode
    exit $exitCode
}

if ($videoOnlyRepair) {
    $videoState = Test-AutoRepairCodeZeroState
    try {
        $connection = Get-AutoRepairConnectionSnapshot
    }
    catch {
        $connection = $null
    }
    if (-not ($connection.Known -and $connection.ExternalOnly)) {
        Write-AutoRepairLog "5K continuation ended during a topology change. Preserving the prior Apple USB reboot evidence."
        Complete-AutoRepairProgress -ExitCode 8
        exit 8
    }

    Write-AutoRepairLog "5K/brightness continuation finished. WorkerExit=$exitCode $($videoState.Detail)"
    $videoExitCode = if ($videoState.Ready) {
        Save-AutoRepairKnownGoodState -State $videoState -Reason "$Reason video continuation" -RepairLog $logPath
        0
    }
    elseif ($videoState.ResolutionExitCode -ne 0 -or -not ($videoState.Current5K -and $videoState.FiveK60Enumerated)) {
        2
    }
    elseif (-not $videoState.BrightnessOk) {
        5
    }
    else {
        7
    }

    if ($videoExitCode -eq 7) {
        $pendingHdrDetail = if ($videoState.HdrSupported) {
            "5K60 和亮度均已通过验证。Windows 已报告 HDR 可用，托盘会继续请求启用并验证 HDR。"
        }
        else {
            "5K60 和亮度均已通过验证。HDR 仍在等待 Windows 报告支持，原有 Apple USB 配置状态已保留。"
        }
        Write-AutoRepairProgress -Status Waiting -Percent 56 -Stage "5K60 已恢复，等待 HDR" -Description $pendingHdrDetail
    }
    else {
        Complete-AutoRepairProgress -ExitCode $videoExitCode
    }
    Write-AutoRepairLog "Scheduled auto repair finished with exit code $videoExitCode. Log=$logPath"
    exit $videoExitCode
}

$failureStateSaved = $false
if ($exitCode -eq 0) {
    Write-AutoRepairProgress -Status Running -Percent 98 -Stage "执行最终验证" -Description "正在重新验证 5K60、HDR 和亮度。若 Windows 仍在更新设备，这一步会等待状态稳定。"
    $codeZeroState = Test-AutoRepairCodeZeroState
    if ($codeZeroState.Ready) {
        Save-AutoRepairKnownGoodState -State $codeZeroState -Reason $Reason -RepairLog $logPath
        Write-AutoRepairLog "Scheduled auto repair code=0 final validation passed. $($codeZeroState.Detail)"
    }
    else {
        $codeZeroState = Wait-AutoRepairCodeZeroState -InitialState $codeZeroState -RepairLog $logPath
        if ($codeZeroState.Ready) {
            Save-AutoRepairKnownGoodState -State $codeZeroState -Reason $Reason -RepairLog $logPath
            Write-AutoRepairLog "Scheduled auto repair code=0 final validation passed after waiting for the elevated/in-progress transaction. $($codeZeroState.Detail)"
        }
        else {
            Write-AutoRepairLog "Scheduled auto repair child returned code=0, but final validation failed after waiting. Overriding to exit code 6. $($codeZeroState.Detail)"
            $exitCode = 6
        }
    }
}
else {
    Write-AutoRepairProgress -Status Running -Percent 0 -Stage "汇总修复结果" -Description "正在记录显示模式、HDR 和亮度检查结果，以确定下一步操作。"
    if (Test-AutoRepairRepairLogNeedsQuietSettle -Path $logPath) {
        Wait-AutoRepairRepairLogQuiet -Path $logPath
    }

    $failureState = Test-AutoRepairCodeZeroState
    Save-AutoRepairFailureState -State $failureState -ExitCode $exitCode -Reason $Reason -RepairLog $logPath
    $failureStateSaved = $true
}

if ($exitCode -ne 0 -and -not $failureStateSaved) {
    if (Test-AutoRepairRepairLogNeedsQuietSettle -Path $logPath) {
        Wait-AutoRepairRepairLogQuiet -Path $logPath
    }

    $failureState = if ($codeZeroState) { $codeZeroState } else { Test-AutoRepairCodeZeroState }
    Save-AutoRepairFailureState -State $failureState -ExitCode $exitCode -Reason $Reason -RepairLog $logPath
}

Write-AutoRepairLog "Scheduled auto repair finished with exit code $exitCode. Log=$logPath"
Complete-AutoRepairProgress -ExitCode $exitCode
exit $exitCode
