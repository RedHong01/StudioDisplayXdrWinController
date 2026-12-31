[CmdletBinding()]
param(
    [switch]$RunScheduledTask,
    [int]$WaitSeconds = 300,
    [string]$TaskName = "Studio Display XDR Win Controller Auto Repair",
    [string]$InstallRoot = (Join-Path $env:LOCALAPPDATA "StudioDisplayTools\StudioDisplayManager"),
    [string]$ReportPath
)

# Checks on this PC whether the installed controller can do its work and whether the XDR runs as it should. It changes
# nothing and writes its report to the reports folder. -RunScheduledTask also starts the repair task, which repairs the
# display if something is missing. Started from another folder, it also compares the installed files with the ones there.

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "StudioDisplayProcess.ps1")
. (Join-Path $PSScriptRoot "StudioDisplayRepairStatus.ps1")
. (Join-Path $PSScriptRoot "StudioDisplaySettings.ps1")

$checks = New-Object System.Collections.Generic.List[string]
$report = [ordered]@{ Version = 2; UpdatedAt = (Get-Date).ToString("o"); Passed = $true; InstallRoot = $InstallRoot }
function Write-Check {
    # Ok is $true, $false, or $null for something that is only told.
    param([string]$Name, [object]$Ok, [string]$Detail)

    if ($Ok -eq $false) { $report.Passed = $false }
    $mark, $color = if ($null -eq $Ok) { "信息", "Gray" } elseif ($Ok) { "正常", "Green" } else { "异常", "Red" }
    Write-Host "[$mark] ${Name}：$Detail" -ForegroundColor $color
    $checks.Add("[$mark] ${Name}：$Detail")
}

# Returns the scripts that the installer in this folder installs and that are missing or different in the installation.
function Get-OutdatedScript {
    param([string]$SourceRoot, [string]$InstallRoot)

    $installer = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $SourceRoot "Install-StudioDisplayManager.ps1"), [ref]$null, [ref]$null)
    $list = $installer.Find({ param($node) $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -eq '$installedFiles' }, $true)
    if (-not $list) { throw "The installer has no list of files." }
    foreach ($name in $list.Right.FindAll({ param($node) $node -is [System.Management.Automation.Language.StringConstantExpressionAst] }, $true).Value) {
        # Git may have given one of the two other line ends.
        $texts = @(foreach ($root in $SourceRoot, $InstallRoot) { if ([IO.File]::Exists("$root\$name")) { [IO.File]::ReadAllText("$root\$name").Replace("`r`n", "`n") } })
        if ($texts.Count -lt 2 -or $texts[0] -cne $texts[1]) { $name }
    }
}

if (Test-StudioDisplayMutexHeld -Name "StudioDisplayXdrTargetRefresh") {
    Write-Host "显示修复正在进行，亮度控制因此暂停。请等它结束后再检查。" -ForegroundColor Yellow
    exit 1
}

# What the user has switched off in the panel is no fault, only told.
$settings = Get-StudioDisplaySettings -Root $InstallRoot

# --- the controller
$parts = @(
    @{ Name = "托盘控件"; Wanted = $true; Mutexes = @("StudioDisplayManager") }
    @{ Name = "亮度控制"; Wanted = $settings.BrightnessKeys; Mutexes = @($StudioDisplayWorkers.SystemBrightnessMirror.Mutex, $StudioDisplayWorkers.BrightnessKeyBridge.Mutex) }
    @{ Name = "截图防过曝"; Wanted = $settings.ScreenshotGuard; Mutexes = @($StudioDisplayWorkers.HdrScreenshotGuard.Mutex) }
)
foreach ($part in $parts) {
    $running = -not @($part.Mutexes | Where-Object { -not (Test-StudioDisplayMutexHeld -Name $_) })
    if ($running) { Write-Check $part.Name $true "运行中" }
    elseif ($part.Wanted) { Write-Check $part.Name $false "没有运行" }
    else { Write-Check $part.Name $null "你在面板里关掉了" }
}

$launcher = Join-Path $InstallRoot "Invoke-StudioDisplayAutoRepair.ps1"
$task = Get-ScheduledTask -TaskPath "\" -TaskName $TaskName -ErrorAction SilentlyContinue
$works = Test-StudioDisplayRepairTask -Task $task -ScriptPath $launcher
$detail = if ($works) { "可以运行" }
elseif (-not $task) { "没有注册。打开托盘的面板，在「电脑」那一行点「给予许可」" }
elseif ("$($task.State)" -eq "Disabled") { "已停用。需要时打开托盘的面板，在「电脑」那一行点「给予许可」" }
else { "设置不正确。打开托盘的面板，在「电脑」那一行点「给予许可」" }
if ($works -or $settings.AutoRepair) { Write-Check "自动修复任务" $works $detail }
else { Write-Check "自动修复任务" $null "$detail。你在面板里关掉了自动修复" }

# --- the files
$installed = @(Get-ChildItem -LiteralPath $InstallRoot -Filter "*.ps1" -File -ErrorAction SilentlyContinue)
$damaged = @(foreach ($file in $installed) {
    $parseErrors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$null, [ref]$parseErrors)
    if ($parseErrors) { $file.Name }
})
if (-not $installed) { Write-Check "脚本文件" $false "$InstallRoot 里没有脚本" }
elseif ($damaged) { Write-Check "脚本文件" $false "已损坏：$($damaged -join '、')" }
else { Write-Check "脚本文件" $true "$($installed.Count) 个都能读取" }
if ($installed -and $PSScriptRoot -ne $InstallRoot.TrimEnd("\")) {
    $outdated = @(Get-OutdatedScript -SourceRoot $PSScriptRoot -InstallRoot $InstallRoot)
    Write-Check "安装的版本" (-not $outdated) $(if ($outdated) { "$($outdated.Count) 个文件缺少或与 $PSScriptRoot 不同，例如 $($outdated[0])" } else { "与 $PSScriptRoot 相同" })
}

# --- the repair task, if asked for
if ($RunScheduledTask) {
    $startedAt = Get-Date
    & (Join-Path $env:SystemRoot "System32\schtasks.exe") /Run /TN $TaskName | Out-Null
    $run = $null
    if ($LASTEXITCODE -eq 0) {
        do {
            Start-Sleep -Seconds 2
            $run = Get-StudioDisplayRepairRun -Root $InstallRoot
            $ended = $run.State -eq "Finished" -and (Get-StudioDisplayStateTime -State $run) -ge $startedAt
        } while (-not $ended -and ((Get-Date) - $startedAt).TotalSeconds -lt $WaitSeconds)
        if (-not $ended) { $run = $null }
    }
    $detail = if (-not $run) { "没有得到结果" } else { "$((Get-StudioDisplayRepairOutcomeText -Outcome $run).Stage)（代码 $($run.ExitCode)）" }
    Write-Check "运行自动修复" ($null -ne $run -and $run.ExitCode -eq 0) $detail
}

# --- the display
$display = $null
try {
    . (Join-Path $PSScriptRoot "StudioDisplayHid.ps1")
    $display = Get-StudioDisplayRuntimeState
    $report.Display = $display.Detail
}
catch { Write-Check "显示器" $false "读不到状态：$($_.Exception.Message)" }
if ($display -and -not $display.Connection.StudioAvailable) {
    Write-Check "显示器" $false $(if ($display.Connection.Known) { "没有检测到 Studio Display XDR" } else { "读不到 Windows 的显示布局" })
}
elseif ($display) {
    if ($display.ExternalOnly) { Write-Check "显示布局" $true "只有 XDR 点亮" }
    elseif ($display.Connection.StudioActive -and $settings.LitDisplays -ne "One") { Write-Check "显示布局" $null "两块屏幕都亮着，面板里也没有选只亮外屏" }
    else { Write-Check "显示布局" $false "XDR 不是唯一点亮的显示器" }
    $video = $display.Current5K -and $display.FiveK60Enumerated
    Write-Check "5K60" $video $(if (-not $display.ModeKnown) { "读不到" } elseif ($video) { "正在以 5K 显示，Windows 列出了 60 Hz" } elseif ($display.Current5K) { "正在以 5K 显示，但 Windows 没有列出 60 Hz" } else { "当前不是 5K" })
    if ($settings.HdrOffByUser -and $display.HdrKnown -and -not $display.HdrActive) { Write-Check "HDR" $null "你在面板里关掉了" }
    else { Write-Check "HDR" $display.HdrActive $(if (-not $display.HdrKnown) { "读不到" } elseif ($display.HdrActive) { "已开启" } elseif ($display.HdrSupported) { "没有开启" } else { "Windows 没有报告 HDR 支持" }) }
    Write-Check "外屏亮度" $display.BrightnessOk $(if ($display.BrightnessOk) { "$($display.BrightnessPercent)%" } else { "读不到" })
}

# --- what happened before
$decision = Read-StudioDisplayStateFile -Path (Join-Path $InstallRoot "StudioDisplayHotplugPipelineDecision.json")
$text = Get-StudioDisplayDecisionText -Stage ([string]$decision.Stage)
if ($text) { Write-Check "托盘的判断" $null "$($text.Stage)（$((Get-StudioDisplayStateTime -State $decision).ToString('MM-dd HH:mm'))）" }
$run = Get-StudioDisplayRepairRun -Root $InstallRoot
if ($run.State -eq "Finished") {
    Write-Check "上一次修复" $null "$((Get-StudioDisplayRepairOutcomeText -Outcome $run).Stage)（$((Get-StudioDisplayStateTime -State $run).ToString('MM-dd HH:mm'))）"
}

if (-not $ReportPath) {
    $reports = Join-Path $InstallRoot "reports"
    New-Item -ItemType Directory -Path $reports -Force -ErrorAction SilentlyContinue | Out-Null
    $ReportPath = Join-Path $reports ("StudioDisplayHotplugAutomationVerification-{0:yyyyMMdd-HHmmss}.json" -f (Get-Date))
}
$report.Checks = $checks.ToArray()
Write-StudioDisplayStateFile -Path $ReportPath -State $report
Write-Host ""
Write-Host $(if ($report.Passed) { "全部正常。" } else { "有项目不正常，见上面的红色行。" })
Write-Host "报告：$ReportPath"
if (-not $report.Passed) { exit 1 }
