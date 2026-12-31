# Progress and results of a repair, as the tray and the progress window show them.

. (Join-Path $PSScriptRoot "StudioDisplayState.ps1")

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
        $stageId = ""
        $round = $limit = 0
        $stageStartedAt = $startedAt

        if ($ResumeExisting) {
            $saved = Read-StudioDisplayStateFile -Path $statusPath
            if ($saved.Version -eq 1 -and $saved.Mode -eq $Mode -and $saved.LogPath -eq $resolvedLog -and
                $saved.Status -in @("Running", "Waiting")) {
                $startedAt = [string]$saved.StartedAt
                $percent = [Math]::Max(0, [Math]::Min(99, [int]$saved.Percent))
                $history = @($saved.History | Where-Object { $_ } | Select-Object -Last 30)
                if ($saved.StageId) {
                    $stageId = [string]$saved.StageId
                    $round = [int]$saved.Round
                    $limit = [int]$saved.LimitSeconds
                    $stageStartedAt = [string]$saved.StageStartedAt
                }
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
            StageId = $stageId
            Round = $round
            StageStartedAt = $stageStartedAt
            LimitSeconds = $limit
        }
    }
    catch {
        Write-Verbose "Could not initialize repair progress: $($_.Exception.Message)"
    }
}

# Stage and Description are for the window of the command line. The panel has its own words, in every language: StageId
# names them, Round is the round of the rebuild (0: there are none) and LimitSeconds how long the stage waits at most.
# Without a StageId the panel stays at the step and the words that it shows.
function Set-StudioDisplayRepairStatus {
    param(
        [Parameter(Mandatory = $true)][ValidateSet("Running", "Waiting", "Succeeded", "Failed", "Idle")][string]$Status,
        [Parameter(Mandatory = $true)][ValidateRange(0, 100)][int]$Percent,
        [Parameter(Mandatory = $true)][string]$Stage,
        [Parameter(Mandatory = $true)][string]$Description,
        [ValidateSet("", "check", "target", "backup", "driver", "link", "wait", "again", "wait2", "apply", "applyOff", "undo", "usb", "keys", "verify")]
        [string]$StageId = "",
        [int]$Round = 0,
        [int]$LimitSeconds = 0
    )

    $progressState = $script:studioRepairStatus
    if (-not $progressState) { return }
    $updatedAt = (Get-Date).ToString("o")
    if (-not $StageId -or ($StageId -eq $progressState.StageId -and $Round -eq $progressState.Round)) {
        $StageId = $progressState.StageId
        $Round = $progressState.Round
        $stageStartedAt = $progressState.StageStartedAt
        if (-not $LimitSeconds) { $LimitSeconds = $progressState.LimitSeconds }
    }
    else { $stageStartedAt = $updatedAt }

    $percentValue = if ($Status -eq "Succeeded") { 100 } else { [Math]::Min(99, [Math]::Max($progressState.Percent, $Percent)) }
    $last = $progressState.LastEntry
    if ($last -and $progressState.Percent -eq $percentValue -and
        $last.Status -eq $Status -and $last.Stage -eq $Stage -and $last.Description -eq $Description -and
        $last.StageId -eq $StageId -and $last.Round -eq $Round) {
        return
    }

    $entry = [pscustomobject]@{
        UpdatedAt = $updatedAt
        Stage = $Stage
        Description = $Description
        Status = $Status
        StageId = $StageId
        Round = $Round
    }
    # The history names a stage once, with the time when it began and what was last said about it. A long repair would
    # otherwise push its own beginning out.
    $earlier = @($progressState.History)
    $current = $earlier | Select-Object -Last 1
    if ($current -and $current.Status -eq $Status -and $current.Stage -eq $Stage -and $current.StageId -eq $StageId -and $current.Round -eq $Round) {
        $entry.UpdatedAt = $current.UpdatedAt
        $earlier = @($earlier | Select-Object -SkipLast 1)
    }
    $history = @(($earlier + $entry) | Select-Object -Last 30)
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
        StageId = $StageId
        Round = $Round
        StageStartedAt = $stageStartedAt
        LimitSeconds = $LimitSeconds
        History = $history
    }

    try {
        Write-StudioDisplayStateFile -Path $progressState.Path -State $payload
        $progressState.Percent = $percentValue
        $progressState.History = $history
        $progressState.LastEntry = $entry
        $progressState.StageId = $StageId
        $progressState.Round = $Round
        $progressState.StageStartedAt = $stageStartedAt
        $progressState.LimitSeconds = $LimitSeconds
    }
    catch {
        Write-Verbose "Could not write repair progress: $($_.Exception.Message)"
    }
}

# Judges a state from Get-StudioDisplayRuntimeState and returns ExitCode, Reason and Detail, as a repair does.
function Get-StudioDisplayRepairOutcome {
    param([Parameter(Mandatory = $true)][object]$State, [switch]$SkipHdr, [switch]$SkipBrightness)

    $code, $reason = if (-not $State.ExternalOnly) { 8, "LayoutChanged" }
    elseif (-not ($State.Current5K -and $State.FiveK60Enumerated)) { 2, "Video" }
    elseif (-not $SkipHdr -and -not $State.HdrActive) { 3, "Hdr" }
    elseif (-not $SkipBrightness -and -not $State.BrightnessOk) { 5, "Brightness" }
    else { 0, "Ready" }
    [pscustomobject]@{ ExitCode = $code; Reason = $reason; Detail = "" }
}

# Returns how the result of a repair is shown: Status, Stage and Description.
function Get-StudioDisplayRepairOutcomeText {
    param([Parameter(Mandatory = $true)][object]$Outcome)

    $status = "Waiting"
    switch ($Outcome.Reason) {
        "Ready" {
            $status = "Succeeded"
            $stage = "修复完成"
            $description = "已验证 XDR 正以 5K 显示，Windows 列出了 5K60，HDR 已开启，亮度可以读取。"
        }
        "AlreadyReady" {
            $status = "Succeeded"
            $stage = "当前显示状态正常"
            $description = "5K60、HDR 和亮度控制都正常，没有需要修复的内容。"
        }
        "PartReady" {
            $status = "Succeeded"
            $stage = "所选检查已完成"
            $description = "这次选择的项目已通过检查。跳过的项目没有检查。"
        }
        "LayoutChanged" {
            $stage = "等待外屏稳定"
            $description = "XDR 现在不是唯一点亮的显示器。Windows 重新识别到稳定的外屏后，控件会再检查。"
        }
        "Busy" {
            $stage = "另一个修复正在进行"
            $description = "已经有一次显示修复在运行，这次没有重复启动。"
        }
        "ProbeUnreadable" {
            $stage = "等待 Windows 报告显示状态"
            $description = "Windows 暂时没有给出 5K 模式或 HDR 状态。这次没有改动显示器，稍后会再检查。"
        }
        "InterruptedRepair" {
            $stage = "自动修复已暂停"
            $description = "上一次修复还没结束，Windows 就重启了。为避免重复同样的问题，请重新连接显示器，或在托盘的面板里点「修复」。"
        }
        "RestartRequired" {
            $stage = "等待重新连接或重启"
            $description = "Windows 要求重启后才能完成 Apple USB 设备的配置（代码 3010）。重新连接雷电线或重启 Windows 后会再检查，现有画面可以继续使用。"
        }
        "Video" {
            $status = "Failed"
            $stage = "未恢复 5K60"
            $description = "Windows 还没有同时提供 5K60 模式和 5K 画面。详细日志记录了显示链路和模式表的最后状态。"
        }
        "Hdr" {
            $status = "Failed"
            $stage = "HDR 未恢复"
            $description = "5K60 正常，但 Windows 没有进入 HDR。重新连接显示器后会再试一次，也可以在托盘的面板里点「修复」。"
        }
        "Brightness" {
            $status = "Failed"
            $stage = "亮度控制未恢复"
            $description = "画面正常，但读不到 XDR 的亮度。详细日志记录了 USB 控制接口的检查结果。"
        }
        "RestoreIncomplete" {
            $status = "Failed"
            $stage = "显示器设置还没写回"
            $description = "修复没有完成，之前保存的显示器设置也还没有写回，下次修复会先处理它。备份：$($Outcome.Detail)"
        }
        "Unplugged" {
            $stage = "线断开了，修复已停下"
            $description = "修复途中显示器断开了。重新连接雷电线后会再检查。没写回的显示器设置有备份，下次修复会先写回。"
        }
        "Cancelled" {
            $stage = "已经结束这次修复"
            $description = "修复按你的要求停下了，显示器的设置和修复前一样。需要时可以再修一次，会从头开始。"
        }
        "Stopped" {
            $status = "Failed"
            $stage = "修复中断"
            $description = "修复程序没有做完就退出了。详细日志记录了它最后执行的步骤。"
        }
        default {
            $status = "Failed"
            $stage = "修复未完成"
            $description = "修复程序退出，退出码 $($Outcome.ExitCode)。$($Outcome.Detail)"
        }
    }
    [pscustomobject]@{ Status = $status; Stage = $stage; Description = $description.Trim() }
}

function ConvertTo-StudioDisplayProgressTime {
    param([object]$Value)

    $parsed = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParse([string]$Value, [ref]$parsed)) {
        return $parsed
    }
    return [DateTimeOffset]::MinValue
}

# Tells whether the process that wrote this progress still runs. Windows gives the id of an ended process to another one,
# so the time when it began has to match as well.
function Test-StudioDisplayProgressOwner {
    param([object]$Progress)

    $processId = [int]$Progress.ProcessId
    if ($processId -le 0) { return $false }
    try { $process = Get-Process -Id $processId -ErrorAction Stop }
    catch { return $false }

    $updatedAt = ConvertTo-StudioDisplayProgressTime $Progress.UpdatedAt
    $beganAt = $null
    try { $beganAt = $process.StartTime }
    catch { Write-Verbose "Windows does not tell when process $processId began: $($_.Exception.Message)" }
    if ($beganAt) {
        $startedAt = ConvertTo-StudioDisplayProgressTime $Progress.ProcessStartedAt
        if ($startedAt -gt [DateTimeOffset]::MinValue) { return [Math]::Abs(($beganAt.ToUniversalTime() - $startedAt.UtcDateTime).TotalSeconds) -lt 2 }
        return $beganAt.ToUniversalTime() -le $updatedAt.UtcDateTime
    }

    # A tray with normal rights is not told when a repair with administrator rights began. The record of the repair says
    # until its end that it runs. Before it is written, and for a script that keeps none, the progress has to be fresh.
    if ($process.ProcessName -notin "powershell", "pwsh") { return $false }
    $run = Get-StudioDisplayRepairRun -Root $PSScriptRoot
    if ($run.LogPath -and $run.LogPath -eq $Progress.LogPath) { return $run.State -eq "Running" }
    return $updatedAt.UtcDateTime -gt (Get-Date).ToUniversalTime().AddMinutes(-2)
}

# How the tray's decisions are shown: status, percentage, stage and description. 30 % stands for an XDR that is lit,
# 56 % for 5K60 and 90 % for HDR.
$studioDisplayDecisionText = @{
    Healthy = "Succeeded", 100, "当前 XDR 已通过验证", "XDR 正以 5K 显示，Windows 列出了 5K60，HDR 已开启，亮度可以读取。"
    NotConnected = "Idle", 0, "没有连接 XDR", "连接 Studio Display XDR 后，控件会自动检查 5K60、HDR 和亮度。"
    LayoutUnknown = "Waiting", 0, "等待 Windows 显示布局", "暂时读不到 Windows 的显示布局，控件会继续检测。"
    WaitingForPicture = "Waiting", 0, "等待 Windows 识别外屏视频", "已识别 Apple USB 设备，正在等 Windows 发布 XDR 的 DisplayPort 视频路径。内屏可以继续使用。"
    SeveralDisplays = "Waiting", 0, "等待确认 XDR 外屏", "Windows 同时报告了多个外接显示器。只连接 XDR 时，控件才会自动切换和修复。"
    SwitchingLayout = "Running", 10, "正在切换到仅外屏", "控件正在让 XDR 成为唯一点亮的显示器。"
    LayoutSwitchFailed = "Waiting", 10, "没能切换到仅外屏", "已经试过四次。重新连接显示器，或在 Windows 显示设置里选择仅在外屏上显示，控件就会再检查。"
    Checking = "Running", 10, "正在检查外屏", "已识别 Studio Display XDR，正在检查 5K60、HDR 和亮度。"
    StateUnknown = "Waiting", 30, "等待 Windows 报告显示状态", "Windows 暂时没有给出 5K 模式或 HDR 状态，控件会继续检测。"
    Settling = "Waiting", 30, "等待 Windows 准备好外屏", "XDR 已经点亮。Windows 可能还要几秒才会列出 5K60 和 HDR。"
    RepairingVideo = "Running", 10, "准备恢复 5K60", "Windows 没有提供 5K60，正在启动修复。屏幕会短暂变黑。"
    RepairPause = "Waiting", 30, "稍后再试", "上一次修复没有成功，控件会在一两分钟后再试。"
    VideoFailed = "Failed", 30, "5K60 未恢复", "Windows 没有提供 5K60。请重新连接雷电线，或在托盘的面板里点「修复」。"
    SwitchingHdrOn = "Running", 56, "正在开启 HDR", "5K60 正常，控件已请求开启 HDR，正在确认结果。"
    HdrSwitchFailed = "Failed", 56, "HDR 没有开启", "Windows 支持 HDR，但四次请求后仍未开启。可以打开 Windows 显示设置，选中 XDR 后手动开启。"
    RepairingHdr = "Running", 56, "准备恢复 HDR", "5K60 正常，但 Windows 没有报告 HDR 支持。控件会重新建立显示链路，屏幕会短暂变黑。"
    HdrClosed = "Waiting", 56, "HDR 待恢复", "5K60 正常，但 Windows 没有报告 HDR 支持。重新连接雷电线后控件会再试一次，也可以在托盘的面板里点「修复」。"
    RestartRequired = "Waiting", 56
    InterruptedRepair = "Waiting", 30
    RepairLimit = "Waiting", 30, "自动修复已暂停", "一小时内已经自动修复八次。请检查雷电线和接口，或在托盘的面板里点「修复」。"
    TaskDisabled = "Waiting", 30, "自动修复已停用", "Windows 任务计划程序里的修复任务被停用了。需要时在托盘的面板里给予许可。"
    TaskUnavailable = "Waiting", 30, "等待自动修复权限", "后台修复任务还不能运行。请在托盘的面板里给予许可，并在 Windows 的权限提示中选择允许。"
    BrightnessUnreadable = "Waiting", 90, "亮度控制待恢复", "画面正常，但读不到 XDR 的亮度。请重新连接雷电线，或在托盘的面板里点「修复」。"
    ModeChanged = "Idle", 30, "当前不是 5K60", "显示模式后来被改过，控件不会自动改回。需要时可以在托盘的面板里点「修复」。"
    HdrOff = "Idle", 56, "HDR 已关闭", "HDR 后来被关闭，控件不会自动重新打开。可以在 Windows 显示设置里开启。"
    RepairOff = "Idle", 30, "没有自动修复", "自动修复已关闭，或者你选择了先保持现在的画面。需要时可以自己开始修复。"
}

# Returns Status, Percent, Stage and Description for a stage that the tray decided, or nothing for an unknown one.
function Get-StudioDisplayDecisionText {
    param([Parameter(Mandatory = $true)][AllowEmptyString()][string]$Stage)

    $status, $percent, $title, $description = $studioDisplayDecisionText[$Stage]
    if (-not $status) { return }
    if (-not $title) {
        # A repair ends for the same reason, so it has the text.
        $outcome = Get-StudioDisplayRepairOutcomeText -Outcome ([pscustomobject]@{ Reason = $Stage })
        $title = $outcome.Stage
        $description = $outcome.Description
    }
    [pscustomobject]@{ Status = $status; Percent = $percent; Stage = $title; Description = $description }
}

# Returns what the details window shows: the repair that is running, or else the tray's last decision together with the
# steps of the last repair. -LogPath asks for one repair only, as the window does that runs it.
function Get-StudioDisplayRepairProgress {
    param(
        [Parameter(Mandatory = $true)][string]$InstallRoot,
        [string]$LogPath,
        [switch]$RunningHint
    )

    $latest = $null
    if ($LogPath) {
        $latest = Read-StudioDisplayStateFile -Path ([IO.Path]::ChangeExtension($LogPath, ".progress.json"))
    }
    else {
        $files = Get-ChildItem -LiteralPath (Join-Path $InstallRoot "reports") -Filter "StudioDisplay*.progress.json" -File -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTimeUtc -Descending | Select-Object -First 8
        foreach ($file in $files) {
            $candidate = Read-StudioDisplayStateFile -Path $file.FullName
            if (-not $candidate) { continue }
            if (-not $latest) { $latest = $candidate }
            if ($candidate.Status -in "Running", "Waiting" -and (Test-StudioDisplayProgressOwner $candidate)) { return $candidate }
        }

        $decision = Read-StudioDisplayStateFile -Path (Join-Path $InstallRoot "StudioDisplayHotplugPipelineDecision.json")
        $text = Get-StudioDisplayDecisionText -Stage ([string]$decision.Stage)
        $decidedAt = ConvertTo-StudioDisplayProgressTime $decision.UpdatedAt
        if ($text -and $decidedAt -gt (ConvertTo-StudioDisplayProgressTime $latest.UpdatedAt)) {
            # The tray replaces what it has begun by its result. If it does not, it no longer runs.
            if ($text.Status -eq "Running" -and $decidedAt -lt [DateTimeOffset]::Now.AddSeconds(-90)) { $text.Status = "Waiting" }
            $log = [string]$latest.LogPath
            if (-not $log) { $log = [string](Read-StudioDisplayStateFile -Path (Join-Path $InstallRoot "StudioDisplayLastFailureState.json")).RepairLog }
            $entry = [pscustomobject]@{ UpdatedAt = $decision.UpdatedAt; Stage = $text.Stage; Description = $text.Description; Status = $text.Status }
            return [pscustomobject]@{
                Version = 1
                Status = $text.Status
                Percent = $text.Percent
                Stage = $text.Stage
                Description = $text.Description
                Mode = "Automatic"
                UpdatedAt = $decision.UpdatedAt
                LogPath = $log
                History = @($latest.History | Where-Object { $_ }) + $entry
            }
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
