[CmdletBinding()]
param(
    [switch]$Apply,
    [string]$ReportPath
)

$ErrorActionPreference = "Stop"
$mutexName = "StudioDisplayXdrTargetRefresh"
$reports = Join-Path $PSScriptRoot "reports"
$modeProbe = Join-Path $PSScriptRoot "Test-StudioDisplayResolutionLadder.ps1"
$statusScript = Join-Path $PSScriptRoot "StudioDisplayRepairStatus.ps1"
$hdrCommand = Join-Path $PSScriptRoot "Set-StudioDisplayHdrState.ps1"
$windowsPowerShell = Join-Path $env:WINDIR "System32\WindowsPowerShell\v1.0\powershell.exe"

. (Join-Path $PSScriptRoot "StudioDisplayState.ps1")

function Write-TargetRefreshLog {
    param([string]$Message)

    $line = "{0:yyyy-MM-dd HH:mm:ss.fff} {1}" -f (Get-Date), $Message
    Write-Host $line
    Add-StudioDisplayLogLine -Path $logPath -Line $line -MaximumBytes ([long]::MaxValue)
}

function Write-TargetRefreshProgress {
    param([string]$Status, [int]$Percent, [string]$Stage, [string]$Description)

    if ($recordProgress) {
        Set-StudioDisplayRepairStatus -Status $Status -Percent $Percent -Stage $Stage -Description $Description
    }
}

function Get-TargetRefreshBootTime {
    try {
        $boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime
        if ($boot) { return ([datetime]$boot).ToUniversalTime().ToString("o") }
    }
    catch {
        Write-TargetRefreshLog "Could not read Windows boot time: $($_.Exception.Message)"
    }
}

function Assert-TargetRefreshIdle {
    $task = Get-ScheduledTask -TaskName "Studio Display XDR Win Controller Auto Repair" -ErrorAction SilentlyContinue
    if ($task.State -in @("Running", "Queued")) {
        throw "Wait for the scheduled Studio Display repair to finish before refreshing the monitor."
    }

    $repairPath = '(?i)[\\/](?:Invoke-StudioDisplayAutoRepair|Repair-StudioDisplayIntegrated|Repair-StudioDisplayExternalMode|Repair-StudioDisplayHdrIdentityRollback|Repair-StudioDisplayAppleUsbInterfaces|Refresh-StudioDisplayXdrLink|Apply-StudioDisplayEdidOverride|Install-StudioDisplayBootCampStyleMonitorDriver|Set-StudioDisplayHdrState)\.ps1(?=["''\s]|$)'
    $workers = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -match $repairPath })
    if ($workers.Count -gt 0) {
        throw "Another Studio Display repair process is already running."
    }
}

function Read-XdrRefreshState {
    param([Parameter(Mandatory = $true)]$Connection)

    $instance = Get-StudioDisplayPresentXdrMonitorInstance -DevicePath $Connection.StudioMonitorDevicePath
    $modes = (& $modeProbe -DeviceName $Connection.StudioSourceName 6>&1 | Out-String -Width 240)
    $color = Get-StudioDisplayScopedXdrColor -Connection $Connection
    $validated = Get-StudioDisplayScopedXdrConnection
    if (-not $validated -or $validated.StudioTargetKey -ne $Connection.StudioTargetKey -or
        $validated.StudioMonitorDevicePath -ne $Connection.StudioMonitorDevicePath) {
        throw "The XDR display path changed during the diagnostic read-back."
    }

    [pscustomobject]@{
        TargetKey = $Connection.StudioTargetKey
        SourceName = $Connection.StudioSourceName
        MonitorInstanceId = $instance
        MonitorHardwareId = ($instance -split '\\')[1]
        CurrentMode = [regex]::Match($modes, '(?m)^Current mode:\s*([^\r\n]+)').Groups[1].Value.Trim()
        BestEnumeratedMode = [regex]::Match($modes, '(?m)^Best enumerated mode:\s*([^\r\n]+)').Groups[1].Value.Trim()
        FiveK60Enumerated = [bool]($modes -match '(?m)^5K 60Hz legacy Studio Display fallback\s+5120\s+2880\s+60\s+True(?:\s|$)')
        HdrSupported = if ($color) { [bool]$color.HighDynamicRangeSupported } else { $null }
        HdrActive = if ($color) { $color.ActiveColorMode -eq "DISPLAYCONFIG_ADVANCED_COLOR_MODE_HDR" } else { $null }
        ActiveColorMode = if ($color) { [string]$color.ActiveColorMode } else { $null }
    }
}

$mutex = [System.Threading.Mutex]::new($false, $mutexName)
$hasMutex = $false
$recordProgress = $false
$report = $null
$exitCode = 1
try {
    # The tray looks at this mutex for an instant now and then.
    try { $hasMutex = $mutex.WaitOne(500) }
    catch [System.Threading.AbandonedMutexException] { $hasMutex = $true }
    if (-not $hasMutex) { throw "An XDR target refresh is already running." }
    if (-not $Apply) { throw "Run with -Apply to explicitly refresh the Studio Display XDR monitor." }

    if (-not $ReportPath) {
        $ReportPath = Join-Path $reports ("StudioDisplayXdrTargetRefresh-{0:yyyyMMdd-HHmmss-fff}-{1}.json" -f (Get-Date), $PID)
    }
    $ReportPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath)
    if ([IO.Path]::GetExtension($ReportPath) -ne ".json") { throw "The report path must end in .json." }
    $logPath = [IO.Path]::ChangeExtension($ReportPath, ".log")
    $null = New-Item -ItemType Directory -Path ([IO.Path]::GetDirectoryName($ReportPath)) -Force
    if ((Test-Path -LiteralPath $ReportPath) -or (Test-Path -LiteralPath $logPath)) {
        throw "The XDR refresh report or log already exists. Use a new report path."
    }
    $null = New-Item -ItemType File -Path $logPath
    $report = [ordered]@{
        StartedAt = (Get-Date).ToString("o")
        RestartAttempted = $false
        RestartStartedAt = $null
        RestartFinishedAt = $null
        RestartExitCode = $null
        MonitorRestarted = $false
        HdrEnableAttempted = $false
        HdrEnableExitCode = $null
        Before = $null
        After = $null
        PostRestartConnection = $null
        WindowsBootBefore = $null
        WindowsBootAfter = $null
        BootUnchanged = $null
        Outcome = "NotStarted"
        Error = $null
        LogPath = $logPath
    }

    $recordProgress = Test-Path -LiteralPath $statusScript
    if ($recordProgress) {
        . $statusScript
        Initialize-StudioDisplayRepairStatus -LogPath $logPath -Mode Manual
    }
    Write-TargetRefreshProgress Running 20 "核对 XDR 显示目标" "正在读取当前 XDR 的显示路径、监视器实例、5K60 和 HDR。"
    $principal = [Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw "Administrator access is required to restart the exact XDR monitor device."
    }
    . (Join-Path $PSScriptRoot "StudioDisplayHid.ps1")
    Assert-TargetRefreshIdle
    $report.WindowsBootBefore = Get-TargetRefreshBootTime

    $connection = Get-StudioDisplayScopedXdrConnection
    if (-not $connection) { throw "Windows must report one verified active external XDR before this refresh can run." }
    $report.Before = Read-XdrRefreshState -Connection $connection
    Write-TargetRefreshLog ("Before: " + ($report.Before | ConvertTo-Json -Compress))
    $adapter = $connection.StudioTargetKey -replace ':\d+$', ''
    Write-TargetRefreshProgress Running 46 "仅重新启动 XDR 监视器" "只请求 Windows 重新启动这一个显示监视器设备。"
    $restart = Restart-StudioDisplayXdrMonitor -ExpectedTargetKey $connection.StudioTargetKey -ExpectedMonitorDevicePath $connection.StudioMonitorDevicePath
    $report.RestartAttempted = $true
    $report.RestartStartedAt = $restart.StartedAt
    $report.RestartExitCode = $restart.ExitCode
    $report.RestartFinishedAt = $restart.FinishedAt
    $report.MonitorRestarted = $report.RestartExitCode -eq 0
    Write-TargetRefreshLog "Called pnputil /restart-device on $($restart.InstanceId)."
    foreach ($line in $restart.Output) { Write-TargetRefreshLog "pnputil: $line" }
    Write-TargetRefreshLog "Monitor restart exit code: $($report.RestartExitCode)."

    Write-TargetRefreshProgress Running 72 "核对刷新结果" "正在等待 XDR 显示目标稳定，并再次读取 5K60 和 HDR。"
    $afterConnection = Wait-StudioDisplayScopedXdrTarget -ExpectedAdapter $adapter -WaitForHdrSupport:$report.MonitorRestarted
    $report.PostRestartConnection = Get-StudioDisplayConnectionSnapshot |
        Select-Object Known, StudioActive, StudioAvailable, InternalActive, ExternalOnly, CanSwitch, StudioTargetKey, CcdStatus
    if ($afterConnection) {
        $report.After = Read-XdrRefreshState -Connection $afterConnection
        Write-TargetRefreshLog ("After restart: " + ($report.After | ConvertTo-Json -Compress))
    }

    if (-not $report.MonitorRestarted) {
        $exitCode = 2
        $report.Outcome = "MonitorRestartNotConfirmed"
        Write-TargetRefreshProgress Waiting 80 "监视器重枚举未完成" "Windows 返回了设备操作状态，请查看本次刷新日志。"
    }
    elseif (-not $report.After) {
        $exitCode = 4
        $report.Outcome = "TargetNotStable"
        Write-TargetRefreshProgress Waiting 80 "等待确认 XDR 显示目标" "Windows 已完成监视器重新启动，显示路径还待确认。"
    }
    else {
        if ($report.After.HdrSupported -eq $true -and $report.After.HdrActive -eq $false) {
            $lastCheck = Get-StudioDisplayScopedXdrConnection -ExpectedAdapter $adapter
            if (-not $lastCheck -or $lastCheck.StudioTargetKey -ne $afterConnection.StudioTargetKey -or
                $lastCheck.StudioMonitorDevicePath -ne $afterConnection.StudioMonitorDevicePath) {
                throw "The refreshed XDR path changed before enabling HDR."
            }
            Write-TargetRefreshProgress Running 90 "启用已重新可用的 HDR" "Windows 已报告 XDR 支持 HDR，正在请求开启并核对活动颜色模式。"
            $report.HdrEnableAttempted = $true
            $hdrOutput = @(& $windowsPowerShell -NoProfile -ExecutionPolicy Bypass -File $hdrCommand -Enable -RequireStudioDisplayOnly -SkipVerification)
            $report.HdrEnableExitCode = $LASTEXITCODE
            foreach ($line in ($hdrOutput | Out-String).Trim() -split "\r?\n") { Write-TargetRefreshLog "HDR: $line" }
            $afterConnection = Wait-StudioDisplayScopedXdrTarget -ExpectedAdapter $adapter
            $report.After = if ($afterConnection) { Read-XdrRefreshState -Connection $afterConnection } else { $null }
        }

        if ($report.After.HdrSupported -eq $true -and $report.After.HdrActive -eq $true) {
            $exitCode = 0
            $report.Outcome = "HdrVerified"
            Write-TargetRefreshProgress Succeeded 100 "刷新完成，HDR 已启用" "已重新启动 XDR 监视器，并确认 Windows 当前在 XDR 上使用 HDR。"
        }
        else {
            $exitCode = 3
            $report.Outcome = "MonitorRestartedHdrNotVerified"
            Write-TargetRefreshProgress Waiting 90 "监视器已刷新，HDR 待恢复" "已重新启动 XDR 监视器。Windows 尚未报告 XDR 正在使用 HDR。"
        }
    }
}
catch {
    if ($report) {
        $report.Error = $_.Exception.Message
        $report.Outcome = if ($report.MonitorRestarted) { "AfterCheckFailed" } else { "RefreshBlocked" }
        Write-TargetRefreshLog $report.Error
        Write-TargetRefreshProgress Failed 0 "XDR 显示目标刷新中止" "请查看详细日志中的目标确认或验证结果。"
    }
    else {
        Write-Warning $_.Exception.Message
    }
}
finally {
    try {
        if ($report) {
            $report.WindowsBootAfter = Get-TargetRefreshBootTime
            if ($report.WindowsBootBefore -and $report.WindowsBootAfter) {
                $report.BootUnchanged = $report.WindowsBootBefore -eq $report.WindowsBootAfter
            }
            $report.ExitCode = $exitCode
            $report.FinishedAt = (Get-Date).ToString("o")
            $report | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $ReportPath -Encoding utf8
            Write-TargetRefreshLog "Finished with $($report.Outcome). Report: $ReportPath"
        }
    }
    finally {
        if ($hasMutex) { $mutex.ReleaseMutex() }
        $mutex.Dispose()
    }
}
exit $exitCode
