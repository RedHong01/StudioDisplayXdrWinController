[CmdletBinding()]
param(
    [switch]$Apply,
    [switch]$EnsureBootCampMonitorDriver,
    [switch]$RestartAppleUsb4Router,
    [switch]$RecoverXdrNativeHdr,
    [switch]$MonitorOnly,
    [string]$Reason = "manual",
    [string]$LogPath
)

$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$scriptRoot = $PSScriptRoot
$reportsRoot = Join-Path $scriptRoot "reports"
$integratedRepairScript = Join-Path $scriptRoot "Repair-StudioDisplayIntegrated.ps1"
$externalModeRepairScript = Join-Path $scriptRoot "Repair-StudioDisplayExternalMode.ps1"
$fastFallbackStateFile = Join-Path $scriptRoot "StudioDisplayFastVisibleFallbackState.json"
$powershellExe = if (Test-Path -LiteralPath (Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe")) { Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe" } else { Join-Path $PSHOME "powershell.exe" }
. (Join-Path $scriptRoot "StudioDisplayRepairStatus.ps1")
$hdrSettingsGuidance = "在 Windows 设置的「屏幕」中选中外屏，打开「HDR」，再从显示器列表选择「StudioDisplay」查看 HDR 开关。"

function Format-RepairMonitorTime {
    param([object]$Value)

    $timestamp = [DateTimeOffset]::MinValue
    if ([DateTimeOffset]::TryParse([string]$Value, [ref]$timestamp)) {
        return $timestamp.ToLocalTime().ToString("MM-dd HH:mm:ss")
    }
    return ""
}

function Show-StudioDisplayRepairMonitor {
    param([string]$SpecificLogPath)

    $window = [System.Windows.Forms.Form]::new()
    $window.Text = "Studio Display XDR 修复进度"
    $window.StartPosition = "CenterScreen"
    $window.AutoScaleMode = "Dpi"
    $window.ClientSize = [System.Drawing.Size]::new(660, 460)
    $window.MinimumSize = [System.Drawing.Size]::new(530, 420)
    $window.Font = [System.Drawing.Font]::new("Microsoft YaHei UI", 10)
    $window.BackColor = [System.Drawing.SystemColors]::Window

    $currentStage = [System.Windows.Forms.Label]::new()
    $currentStage.Text = "暂无修复进度"
    $currentStage.Font = [System.Drawing.Font]::new($window.Font.FontFamily, 15, [System.Drawing.FontStyle]::Bold)
    $currentStage.SetBounds(24, 24, 530, 32)
    $currentStage.AutoEllipsis = $true
    $currentStage.Anchor = "Top,Left,Right"

    $percentLabel = [System.Windows.Forms.Label]::new()
    $percentLabel.Text = "—"
    $percentLabel.Font = $currentStage.Font
    $percentLabel.TextAlign = "MiddleRight"
    $percentLabel.SetBounds(562, 24, 74, 32)
    $percentLabel.Anchor = "Top,Right"

    $progressBar = [System.Windows.Forms.ProgressBar]::new()
    $progressBar.AccessibleName = "修复进度"
    $progressBar.SetBounds(24, 62, 612, 14)
    $progressBar.Anchor = "Top,Left,Right"

    $statusLabel = [System.Windows.Forms.Label]::new()
    $statusLabel.Text = "待命"
    $statusLabel.ForeColor = [System.Drawing.SystemColors]::GrayText
    $statusLabel.SetBounds(24, 89, 612, 24)
    $statusLabel.Anchor = "Top,Left,Right"

    $descriptionBox = [System.Windows.Forms.TextBox]::new()
    $descriptionBox.AccessibleName = "当前阶段说明"
    $descriptionBox.Multiline = $true
    $descriptionBox.ReadOnly = $true
    $descriptionBox.BorderStyle = "None"
    $descriptionBox.ScrollBars = "Vertical"
    $descriptionBox.BackColor = $window.BackColor
    $descriptionBox.Text = "开始修复后，这里会显示当前步骤和检查结果。"
    $descriptionBox.SetBounds(24, 120, 612, 76)
    $descriptionBox.Anchor = "Top,Left,Right"

    $historyLabel = [System.Windows.Forms.Label]::new()
    $historyLabel.Text = "修复记录"
    $historyLabel.AutoSize = $true
    $historyLabel.Location = [System.Drawing.Point]::new(24, 207)

    $historyBox = [System.Windows.Forms.TextBox]::new()
    $historyBox.AccessibleName = $historyLabel.Text
    $historyBox.Multiline = $true
    $historyBox.ReadOnly = $true
    $historyBox.ScrollBars = "Vertical"
    $historyBox.BackColor = $window.BackColor
    $historyBox.Text = "暂无记录"
    $historyBox.SetBounds(24, 236, 612, 163)
    $historyBox.Anchor = "Top,Bottom,Left,Right"

    $close = [System.Windows.Forms.Button]::new()
    $close.Text = "关闭"
    $close.DialogResult = "Cancel"
    $close.SetBounds(552, 416, 84, 28)
    $close.Anchor = "Bottom,Right"
    $window.CancelButton = $close
    $close.Add_Click({ $window.Close() })

    $display = @{ LastSnapshotText = $null; LogPath = $null }
    $openLog = [System.Windows.Forms.Button]::new()
    $openLog.Text = "打开修复日志"
    $openLog.SetBounds(24, 416, 134, 28)
    $openLog.Anchor = "Bottom,Left"
    $openLog.Enabled = $false
    $openLog.Add_Click({
        if ($display.LogPath -and (Test-Path -LiteralPath $display.LogPath -PathType Leaf)) {
            Start-Process -FilePath "notepad.exe" -ArgumentList ('"{0}"' -f $display.LogPath) -ErrorAction SilentlyContinue
        }
    })
    $openSettings = [System.Windows.Forms.Button]::new()
    $openSettings.Text = "打开 Windows 显示设置"
    $openSettings.AccessibleDescription = $hdrSettingsGuidance
    $openSettings.SetBounds(170, 416, 178, 28)
    $openSettings.Anchor = "Bottom,Left"
    $openSettings.Visible = $false
    $openSettings.Add_Click({ Start-Process "ms-settings:display" })
    $window.Controls.AddRange(@($currentStage, $percentLabel, $progressBar, $statusLabel,
        $descriptionBox, $historyLabel, $historyBox, $openLog, $openSettings, $close))

    $snapshotArguments = @{ InstallRoot = $scriptRoot }
    if ($SpecificLogPath) { $snapshotArguments.LogPath = $SpecificLogPath }
    $refresh = {
        try {
            $snapshot = Get-StudioDisplayRepairProgress @snapshotArguments
            if (-not $snapshot) { return }
            $snapshotText = $snapshot | ConvertTo-Json -Depth 6 -Compress
            if ($snapshotText -eq $display.LastSnapshotText) { return }
        }
        catch {
            # Keep the last complete snapshot if the writer is replacing the file.
            return
        }

        $status = switch ([string]$snapshot.Status) {
            "Running" { "进行中" }
            "Waiting" { "等待中" }
            "Succeeded" { "已完成" }
            "Failed" { "修复未完成" }
            "Idle" { "待命" }
            default { [string]$snapshot.Status }
        }
        $percent = 0
        $hasPercent = [int]::TryParse([string]$snapshot.Percent, [ref]$percent)
        $percent = [Math]::Max(0, [Math]::Min(100, $percent))
        $stamp = Format-RepairMonitorTime -Value $snapshot.UpdatedAt

        $currentStage.Text = if ($snapshot.Stage) { [string]$snapshot.Stage } else { "暂无修复进度" }
        $progressBar.Value = $percent
        $percentLabel.Text = if ($hasPercent) { "$percent%" } else { "—" }
        $statusLabel.Text = if ($stamp) { "$status  ·  更新于 $stamp" } else { $status }
        $succeeded = $snapshot.Status -eq "Succeeded"
        $openSettings.Visible = $succeeded
        $descriptionBox.Text = if ($succeeded) {
            (@($hdrSettingsGuidance, [string]$snapshot.Description) | Where-Object { $_ }) -join "`r`n`r`n"
        } elseif ($snapshot.Description) { [string]$snapshot.Description } else { "暂无阶段说明。" }
        $display.LogPath = [string]$snapshot.LogPath
        $openLog.Enabled = [bool]($display.LogPath -and (Test-Path -LiteralPath $display.LogPath -PathType Leaf))

        $history = foreach ($entry in $snapshot.History) {
            if (-not $entry.Stage) { continue }
            $when = Format-RepairMonitorTime -Value $entry.UpdatedAt
            $heading = @($when, [string]$entry.Stage) -join "  "
            if ($entry.Description) { "$heading`r`n$($entry.Description)" } else { $heading }
        }
        $historyText = if ($history) { $history -join "`r`n`r`n" } else { "暂无记录" }
        if ($historyText -ne $historyBox.Text) {
            $historyBox.Text = $historyText
            $historyBox.SelectionStart = $historyBox.TextLength
            $historyBox.ScrollToCaret()
        }
        $display.LastSnapshotText = $snapshotText
    }

    $monitorTimer = [System.Windows.Forms.Timer]::new()
    $monitorTimer.Interval = 700
    $monitorTimer.Add_Tick($refresh)
    $window.Add_Shown({
        & $refresh
        $monitorTimer.Start()
    })
    try {
        [void]$window.ShowDialog()
    }
    finally {
        $monitorTimer.Dispose()
        $window.Dispose()
    }
}

if ($MonitorOnly) {
    Show-StudioDisplayRepairMonitor -SpecificLogPath $LogPath
    return
}

if (-not $LogPath) {
    New-Item -ItemType Directory -Force -Path $reportsRoot -ErrorAction SilentlyContinue | Out-Null
    $LogPath = Join-Path $reportsRoot ("StudioDisplayIntegratedRepair-{0}.log" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Start-ElevatedProgressHost {
    $arguments = @(
        "-Sta",
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", "`"$PSCommandPath`"",
        "-Reason", "`"$Reason`"",
        "-LogPath", "`"$LogPath`""
    )

    foreach ($switchName in @(
            "Apply",
            "EnsureBootCampMonitorDriver",
            "RestartAppleUsb4Router",
            "RecoverXdrNativeHdr"
        )) {
        if ((Get-Variable -Name $switchName -ValueOnly)) {
            $arguments += "-$switchName"
        }
    }

    Start-Process -FilePath $powershellExe -WorkingDirectory $scriptRoot -Verb RunAs -ArgumentList $arguments -ErrorAction Stop
}

if ($Apply -and -not (Test-IsAdministrator)) {
    try {
        Start-ElevatedProgressHost
        exit 0
    }
    catch {
        [System.Windows.Forms.MessageBox]::Show(
            "没有获得管理员权限，无法执行需要 USB4/HDR/Apple HID 修复的一键管线。请重新点击一键修复并在 UAC 中确认允许。`r`n`r`n$($_.Exception.Message)",
            "Studio Display XDR Win Controller",
            [System.Windows.Forms.MessageBoxButtons]::OK,
            [System.Windows.Forms.MessageBoxIcon]::Warning
        ) | Out-Null
        exit 1
    }
}

function Start-IntegratedRepair {
    if (-not (Test-Path -LiteralPath $integratedRepairScript)) {
        throw "Integrated repair script is missing: $integratedRepairScript"
    }

    $arguments = @(
        "-NoProfile",
        "-ExecutionPolicy", "Bypass",
        "-File", "`"$integratedRepairScript`"",
        "-LogPath", "`"$LogPath`""
    )

    if ($Apply) {
        $arguments += "-Apply"
        $arguments += "-Elevate"
    }

    if ($EnsureBootCampMonitorDriver) {
        $arguments += "-EnsureBootCampMonitorDriver"
    }

    if ($RestartAppleUsb4Router) {
        $arguments += "-RestartAppleUsb4Router"
    }
    if ($RecoverXdrNativeHdr) {
        $arguments += @("-RecoverXdrNativeHdr", "-RequireConfirmedXdr")
    }

    return Start-Process -FilePath $powershellExe -WorkingDirectory $scriptRoot -WindowStyle Hidden -ArgumentList $arguments -PassThru
}

function Play-RepairAudioFeedback {
    param([ValidateSet("Progress", "Fallback", "Done", "Warning")][string]$Kind = "Progress")

    try {
        switch ($Kind) {
            "Fallback" { [System.Media.SystemSounds]::Exclamation.Play() }
            "Done" { [System.Media.SystemSounds]::Asterisk.Play() }
            "Warning" { [System.Media.SystemSounds]::Hand.Play() }
            default { [System.Media.SystemSounds]::Beep.Play() }
        }
    }
    catch {
        try { [Console]::Beep(880, 180) } catch { }
    }
}

$form = New-Object System.Windows.Forms.Form
$form.Text = "Studio Display XDR Win Controller"
$form.Size = New-Object System.Drawing.Size(720, 360)
$form.StartPosition = "CenterScreen"
$form.TopMost = $true
$form.KeyPreview = $true
$form.BackColor = [System.Drawing.Color]::FromArgb(248, 250, 247)

$title = New-Object System.Windows.Forms.Label
$title.Text = "正在恢复 Studio Display XDR 显示管线"
$title.Font = New-Object System.Drawing.Font("Segoe UI", 14, [System.Drawing.FontStyle]::Bold)
$title.AutoSize = $true
$title.Location = New-Object System.Drawing.Point(24, 22)

$reasonLabel = New-Object System.Windows.Forms.Label
$reasonLabel.Text = "触发原因：$Reason"
$reasonLabel.Font = New-Object System.Drawing.Font("Segoe UI", 9)
$reasonLabel.AutoSize = $true
$reasonLabel.Location = New-Object System.Drawing.Point(26, 58)

$stageLabel = New-Object System.Windows.Forms.Label
$stageLabel.Text = "等待修复进程启动"
$stageLabel.Font = New-Object System.Drawing.Font("Segoe UI", 10)
$stageLabel.AutoSize = $true
$stageLabel.Location = New-Object System.Drawing.Point(26, 92)

$progress = New-Object System.Windows.Forms.ProgressBar
$progress.Minimum = 0
$progress.Maximum = 100
$progress.Value = 0
$progress.Style = [System.Windows.Forms.ProgressBarStyle]::Continuous
$progress.Location = New-Object System.Drawing.Point(28, 122)
$progress.Size = New-Object System.Drawing.Size(650, 24)

$logBox = New-Object System.Windows.Forms.TextBox
$logBox.Multiline = $true
$logBox.ReadOnly = $true
$logBox.ScrollBars = "Vertical"
$logBox.Font = New-Object System.Drawing.Font("Consolas", 8)
$logBox.Location = New-Object System.Drawing.Point(28, 162)
$logBox.Size = New-Object System.Drawing.Size(650, 112)

$closeButton = New-Object System.Windows.Forms.Button
$closeButton.Text = "关闭"
$closeButton.Enabled = $false
$closeButton.Location = New-Object System.Drawing.Point(598, 286)
$closeButton.Size = New-Object System.Drawing.Size(80, 28)
$closeButton.Add_Click({ $form.Close() })

$fallbackButton = New-Object System.Windows.Forms.Button
$fallbackButton.Text = "先显示 fallback (Space)"
$fallbackButton.Visible = -not $RecoverXdrNativeHdr
$fallbackButton.Location = New-Object System.Drawing.Point(402, 286)
$fallbackButton.Size = New-Object System.Drawing.Size(176, 28)

$hint = New-Object System.Windows.Forms.Label
$hint.Text = if ($RecoverXdrNativeHdr) { "正在恢复原生 HDR。重新连接显示链路期间屏幕可能短暂黑屏。" }
    else { "按 Space 可以暂停等待，先恢复可见的兼容显示模式。" }
$hint.Font = New-Object System.Drawing.Font("Segoe UI", 8)
$hint.AutoSize = $true
$hint.Location = New-Object System.Drawing.Point(28, 292)

[void]$form.Controls.Add($title)
[void]$form.Controls.Add($reasonLabel)
[void]$form.Controls.Add($stageLabel)
[void]$form.Controls.Add($progress)
[void]$form.Controls.Add($logBox)
[void]$form.Controls.Add($hint)
[void]$form.Controls.Add($fallbackButton)
[void]$form.Controls.Add($closeButton)

function Write-FastFallbackState {
    param(
        [string]$Status,
        [string]$Message
    )

    try {
        [pscustomobject]@{
            Version = 1
            UpdatedAt = (Get-Date).ToString("o")
            Status = $Status
            Message = $Message
            Reason = $Reason
        } |
            ConvertTo-Json -Depth 3 |
            Set-Content -LiteralPath $fastFallbackStateFile -Encoding ascii
    }
    catch {
    }
}

function Start-FastVisibleFallback {
    if ($RecoverXdrNativeHdr -or $script:fastFallbackRequested) {
        return
    }

    $script:fastFallbackRequested = $true
    $fallbackButton.Enabled = $false
    $stageLabel.Text = "用户按下 Space：停止等待 Boot Camp-style HDR，先恢复可见 fallback"
    $hint.Text = '正在切换兼容显示模式。之后可从托盘选择「恢复 XDR 原生 HDR 与 5K60」。'
    $progress.Style = "Marquee"
    $progress.MarqueeAnimationSpeed = 35
    Play-RepairAudioFeedback -Kind Fallback
    Write-FastFallbackState -Status "Requested" -Message "User requested fast visible fallback with Space."

    try {
        if ($script:repairProcess -and -not $script:repairProcess.HasExited) {
            Stop-Process -Id $script:repairProcess.Id -Force -ErrorAction SilentlyContinue
        }
    }
    catch {
    }

    if (-not (Test-Path -LiteralPath $externalModeRepairScript)) {
        $stageLabel.Text = "快速 fallback 失败：缺少 Repair-StudioDisplayExternalMode.ps1"
        $progress.Style = "Continuous"
        $progress.Value = 0
        Write-FastFallbackState -Status "Failed" -Message "External mode repair script missing."
        Play-RepairAudioFeedback -Kind Warning
        $closeButton.Enabled = $true
        return
    }

    try {
        $fallbackArguments = @(
            "-NoProfile",
            "-ExecutionPolicy", "Bypass",
            "-File", "`"$externalModeRepairScript`"",
            "-Topology", "External",
            "-Width", "2560",
            "-Height", "1440",
            "-RefreshRate", "60",
            "-ExpectedWidth", "1920",
            "-ExpectedHeight", "1080",
            "-ExpectedRefreshRate", "60",
            "-AllowLowResolutionFallback",
            "-AllowDisplaySwitchFallback",
            "-SkipSafetyMode"
        )

        $script:fastFallbackProcess = Start-Process -FilePath $powershellExe -WorkingDirectory $scriptRoot -WindowStyle Hidden -ArgumentList $fallbackArguments -PassThru
        Write-FastFallbackState -Status "Running" -Message "Fast visible fallback process started."
    }
    catch {
        $stageLabel.Text = "快速 fallback 启动失败：$($_.Exception.Message)"
        $progress.Style = "Continuous"
        $progress.Value = 0
        Write-FastFallbackState -Status "Failed" -Message $_.Exception.Message
        Play-RepairAudioFeedback -Kind Warning
        $closeButton.Enabled = $true
    }
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 700
$script:started = $false
$script:finished = $false
$script:repairProcess = $null
$script:fastFallbackRequested = $false
$script:fastFallbackProcess = $null
$script:lastAudioFeedbackAt = [DateTime]::MinValue

$fallbackButton.Add_Click({ Start-FastVisibleFallback })
$form.Add_KeyDown({
    param($sender, $eventArgs)
    if ($fallbackButton.Visible -and $eventArgs.KeyCode -eq [System.Windows.Forms.Keys]::Space) {
        $eventArgs.Handled = $true
        Start-FastVisibleFallback
    }
})

$timer.Add_Tick({
    try {
        if ($script:fastFallbackRequested) {
            if ($script:fastFallbackProcess -and $script:fastFallbackProcess.HasExited) {
                $script:finished = $true
                $closeButton.Enabled = $true
                $progress.Style = "Continuous"
                if ($script:fastFallbackProcess.ExitCode -eq 0) {
                    $progress.Value = 100
                    $stageLabel.Text = "已切换兼容显示模式。需要 HDR 时请从托盘选择「恢复 XDR 原生 HDR 与 5K60」。"
                    Write-FastFallbackState -Status "Completed" -Message "Fast visible fallback completed."
                    Play-RepairAudioFeedback -Kind Done
                }
                else {
                    $progress.Value = 0
                    $stageLabel.Text = "快速 fallback 退出：ExitCode=$($script:fastFallbackProcess.ExitCode)，请查看日志"
                    Write-FastFallbackState -Status "Failed" -Message "Fast visible fallback exited with code $($script:fastFallbackProcess.ExitCode)."
                    Play-RepairAudioFeedback -Kind Warning
                }
                $timer.Stop()
            }
            return
        }

        if (-not $script:started) {
            $script:started = $true
            $script:repairProcess = Start-IntegratedRepair
            Play-RepairAudioFeedback -Kind Progress
        }

        if (Test-Path -LiteralPath $LogPath) {
            $lines = @(Get-Content -LiteralPath $LogPath -Tail 24 -ErrorAction SilentlyContinue)
            $text = $lines -join "`r`n"
            if ($logBox.Text -ne $text) {
                $logBox.Text = $text
                $logBox.SelectionStart = $logBox.TextLength
                $logBox.ScrollToCaret()
            }
        }

        $running = $script:repairProcess -and -not $script:repairProcess.HasExited
        try {
            $stage = Get-StudioDisplayRepairProgress -InstallRoot $scriptRoot -LogPath $LogPath -RunningHint:$running
        }
        catch {
            $stage = $null
        }
        if ($stage -and $stage.Status -ne "Idle") {
            $progress.Value = [Math]::Max(0, [Math]::Min(100, [int]$stage.Percent))
            $stageLabel.Text = "$($stage.Stage)  $($progress.Value)%"
        }

        $now = Get-Date
        if (($now - $script:lastAudioFeedbackAt).TotalSeconds -ge 12 -and -not $script:finished) {
            $script:lastAudioFeedbackAt = $now
            Play-RepairAudioFeedback -Kind Progress
        }

        if ($stage -and $stage.Status -in @("Succeeded", "Failed")) {
            $script:finished = $true
            $closeButton.Enabled = $true
            if ($stage.Status -eq "Succeeded") {
                $fallbackButton.Visible = $false
                $hint.Text = $hdrSettingsGuidance
            }
            Play-RepairAudioFeedback -Kind $(if ($stage.Status -eq "Succeeded") { "Done" } else { "Warning" })
            $timer.Stop()
        }
        elseif ($script:repairProcess -and -not $running) {
            $script:finished = $true
            $closeButton.Enabled = $true
            if ($stage -and $stage.Status -eq "Waiting") {
                $stageLabel.Text = "$($stage.Stage)  $($progress.Value)%"
            }
            elseif ($script:repairProcess.ExitCode -eq 0) {
                $stageLabel.Text = "修复进程已退出，但日志没有写入完成标记；请查看日志确认最后阶段"
            }
            else {
                $stageLabel.Text = "修复进程异常退出：ExitCode=$($script:repairProcess.ExitCode)，请查看日志"
            }
            $timer.Stop()
        }
    }
    catch {
        $stageLabel.Text = "进度窗口出错：$($_.Exception.Message)"
        $closeButton.Enabled = $true
        $timer.Stop()
    }
})

$form.Add_Shown({ $timer.Start() })
$form.Add_FormClosed({
    if ($timer) {
        $timer.Stop()
        $timer.Dispose()
    }
})

[void][System.Windows.Forms.Application]::Run($form)
