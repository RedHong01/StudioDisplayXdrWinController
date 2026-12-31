[CmdletBinding()]
param(
    [switch]$Apply,
    [switch]$Elevate,
    [switch]$ForceLinkRefresh,
    [switch]$RestartAppleUsb4Router,
    [switch]$EnsureBootCampMonitorDriver,
    [switch]$AllowWcgFallback,
    [switch]$AllowHdrIdentityRollback,
    [switch]$SkipHdr,
    [switch]$SkipAppleUsbRepair,
    [switch]$SkipBrightness,
    [switch]$RequireConfirmedXdr,
    [switch]$RecoverXdrNativeHdr,
    [switch]$AutomaticProgress,
    [string]$TaskStartedAt,
    [string]$LogPath
)

# Brings the XDR back to 5K60, HDR and readable brightness, in this order, and changes only what does not work.
# -TaskStartedAt is the time (format "o") when the scheduled task began that runs this repair. Nobody can stop such a
# repair by a key, so it ends by itself when the screen stays dark for three minutes.
# Exit codes: 0 everything works, 1 error or a screen that stayed dark, 2 no 5K60, 3 no HDR, 4 the XDR is not the only
# lit display, 5 brightness is not readable, 8 put off because the displays changed or another repair is running, ended
# by the user, or the display was unplugged.

$scriptRoot = $PSScriptRoot
$reportsRoot = Join-Path $scriptRoot "reports"
$resolutionLadderScript = Join-Path $scriptRoot "Test-StudioDisplayResolutionLadder.ps1"
$externalModeRepairScript = Join-Path $scriptRoot "Repair-StudioDisplayExternalMode.ps1"
$linkRefreshScript = Join-Path $scriptRoot "Refresh-StudioDisplayXdrLink.ps1"
$bootCampDriverScript = Join-Path $scriptRoot "Install-StudioDisplayBootCampStyleMonitorDriver.ps1"
$appleUsbInterfaceRepairScript = Join-Path $scriptRoot "Repair-StudioDisplayAppleUsbInterfaces.ps1"
$hdrIdentityRollbackScript = Join-Path $scriptRoot "Repair-StudioDisplayHdrIdentityRollback.ps1"
$hdrStateScript = Join-Path $scriptRoot "Set-StudioDisplayHdrState.ps1"
$installedManagerRoot = Join-Path $env:LOCALAPPDATA "StudioDisplayTools\StudioDisplayManager"

. (Join-Path $scriptRoot "StudioDisplayProcess.ps1")
. (Join-Path $scriptRoot "StudioDisplayHid.ps1")
. (Join-Path $scriptRoot "StudioDisplayRepairStatus.ps1")
. (Join-Path $scriptRoot "StudioDisplayXdrLinkCycle.ps1")
. (Join-Path $scriptRoot "StudioDisplayXdrFallbackMonitor.ps1")
. (Join-Path $scriptRoot "StudioDisplayXdrNativeRecovery.ps1")
$ErrorActionPreference = "Continue" # StudioDisplayHid.ps1 sets it to Stop.
$powershellExe = Resolve-StudioDisplayPowerShellExe

$stageTimings = New-Object System.Collections.Generic.List[object]
$overallStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$recordRepairProgress = $Apply.IsPresent

$script:displayChanged = $false
$script:pausedServices = @()
$script:trayOwnsServices = $false
$script:panelBefore = $null
$script:unrestoredBackup = "" # of the settings that this repair has changed and not written back yet
$script:repairWatch = $null   # see New-RepairWatch; a dry run has none

if (-not $LogPath) {
    New-Item -ItemType Directory -Force -Path $reportsRoot -ErrorAction SilentlyContinue | Out-Null
    $LogPath = Join-Path $reportsRoot ("StudioDisplayIntegratedRepair-{0}.log" -f (Get-Date -Format "yyyyMMdd-HHmmss"))
}
# A request to end this repair names it by its log.
$LogPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($LogPath)
if ($TaskStartedAt) {
    $parsedTime = [DateTime]::MinValue
    if (-not [DateTime]::TryParse($TaskStartedAt, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind, [ref]$parsedTime)) { $parsedTime = Get-Date }
    $TaskStartedAt = $parsedTime.ToString("o")
}

# Returns what the progress says about a stage. Id is the name of the stage in the panel; without one the panel stays at
# what it shows.
function Get-IntegratedRepairProgressStage {
    param([string]$Label)

    switch -Regex ($Label) {
        '^Initial state' {
            return @{ Id = "check"; Begin = 5; End = 12; Stage = "检查当前显示状态"; Detail = "读取 Studio Display XDR 当前分辨率和 Windows 已公开的刷新率，判断是否需要恢复 5K。" }
        }
        '^Monitor driver' {
            return @{ Id = "driver"; Begin = 17; End = 22; Stage = "检查显示器驱动与身份"; Detail = "Windows 正在用通用身份识别 XDR。为它安装带 5K60 信息的显示器驱动，并等待 Windows 重新识别。" }
        }
        '^External-only' {
            # The one before the first look at the display only switches the built-in panel off.
            $id, $begin, $end = if ($Label -like "*preparation") { "check", 4, 5 } else { "link", 22, 30 }
            return @{ Id = $id; Begin = $begin; End = $end; Stage = "检查外屏拓扑"; Detail = "确认 Windows 已识别 XDR 视频目标，必要时切换并验证它是唯一活动的显示器。" }
        }
        '^USB4/link' {
            return @{ Id = "link"; Begin = 34; End = 43; Stage = "检查雷电视频链路"; Detail = "刷新 Thunderbolt/USB4 显示路径，等待 Windows 重新识别显示器。屏幕会短暂变黑。" }
        }
        '^5K60 mode table' {
            return @{ Id = "link"; Begin = 43; End = 56; Stage = "恢复 5K60 模式"; Detail = "检查 Windows 是否重新发布 5120×2880 @ 60 Hz，并等待模式表完成枚举。" }
        }
        '^HDR support' {
            # A run that did not have to repair the 5K60 path is still near its beginning here.
            $id, $begin = if ($script:displayChanged) { "", 56 } else { "check", 13 }
            return @{ Id = $id; Begin = $begin; End = $begin + 5; Stage = "检查 HDR 能力"; Detail = "读取 Windows 是否报告该屏支持 HDR，以及当前是否已经开启 HDR。" }
        }
        '^HDR (enable|identity rollback)' {
            return @{ Id = "apply"; Begin = 71; End = 80; Stage = "恢复 HDR"; Detail = "在外屏路径通过验证后请求 Windows 启用 HDR。" }
        }
        '^Apple USB/HID interface' {
            return @{ Id = "usb"; Begin = 80; End = 84; Stage = "恢复 Apple USB 控制接口"; Detail = "XDR 的亮度接口没有响应。检查并尝试恢复显示器的 USB 控制接口，这一步可能持续数分钟。" }
        }
        '^Resume brightness' {
            # The panel has words for it where HDR did not come back and where the user keeps HDR off. With HDR on, or
            # when the repair was stopped, there is nothing to add to the step before.
            $id = if ($script:repairWatch.Stop) { "" } elseif ($SkipHdr) { "applyOff" }
            elseif ((Get-StudioDisplayColorState -Connection (Get-RepairConnection)).HdrActive) { "" } else { "keys" }
            return @{ Id = $id; Begin = 84; End = 88; Stage = "恢复亮度服务"; Detail = "恢复亮度同步和按键桥。" }
        }
        '^Final state' {
            return @{ Id = "verify"; Begin = 90; End = 97; Stage = "核对最终显示状态"; Detail = "重新检查 XDR 的活动分辨率、5K60 模式、HDR 状态和亮度接口，确认修复结果。" }
        }
    }
}

function Write-RepairLog {
    param([string]$Message)

    $line = "{0} {1}" -f (Get-Date -Format "yyyy-MM-dd HH:mm:ss.fff"), $Message
    Write-Host $line
    Add-StudioDisplayLogLine -Path $LogPath -Line $line -MaximumBytes ([long]::MaxValue)
}

function Add-RepairStageTiming {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Label,
        [string]$Kind = "stage",
        [Parameter(Mandatory = $true)]
        [TimeSpan]$Elapsed,
        [AllowNull()][object]$ExitCode = $null,
        [bool]$TimedOut = $false,
        [string]$Result = ""
    )

    $entry = [ordered]@{
        Timestamp = (Get-Date).ToString("o")
        Label = $Label
        Kind = $Kind
        DurationMs = [int][Math]::Round($Elapsed.TotalMilliseconds)
        DurationSec = [Math]::Round($Elapsed.TotalSeconds, 3)
        ExitCode = $ExitCode
        TimedOut = $TimedOut
        Result = $Result
    }

    $stageTimings.Add([pscustomobject]$entry)
    Write-RepairLog ("TIMING label=`"{0}`" kind={1} durationMs={2} durationSec={3} exitCode={4} timedOut={5} result={6}" -f $Label, $Kind, $entry.DurationMs, $entry.DurationSec, $ExitCode, $TimedOut, $Result)
}

function Invoke-RepairStage {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Label,
        [Parameter(Mandatory = $true)]
        [scriptblock]$ScriptBlock
    )

    Invoke-StudioDisplayRepairCheckpoint
    $phase = if ($recordRepairProgress) { Get-IntegratedRepairProgressStage -Label $Label }
    if ($phase) {
        Set-StudioDisplayRepairStatus -Status Running -Percent $phase.Begin -Stage $phase.Stage -Description $phase.Detail -StageId $phase.Id
    }
    $stageStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $stageResult = "completed"
    try {
        return & $ScriptBlock
    }
    catch [StudioDisplayRepairStop] {
        $stageResult = "stopped"
        throw
    }
    catch {
        $stageResult = "error: $($_.Exception.Message)"
        throw
    }
    finally {
        $stageStopwatch.Stop()
        Add-RepairStageTiming -Label $Label -Kind "stage" -Elapsed $stageStopwatch.Elapsed -Result $stageResult
        if ($phase -and $stageResult -eq "completed") {
            Set-StudioDisplayRepairStatus -Status Running -Percent $phase.End -Stage $phase.Stage -Description $phase.Detail -StageId $phase.Id
        }
    }
}

function Write-RepairTimingSummary {
    param([int]$FinalExitCode)

    try {
        $overallStopwatch.Stop()
        $timingPath = [System.IO.Path]::ChangeExtension($LogPath, ".timings.json")
        $summary = [ordered]@{
            Version = 1
            FinishedAt = (Get-Date).ToString("o")
            FinalExitCode = $FinalExitCode
            TotalDurationMs = [int][Math]::Round($overallStopwatch.Elapsed.TotalMilliseconds)
            TotalDurationSec = [Math]::Round($overallStopwatch.Elapsed.TotalSeconds, 3)
            Stages = @($stageTimings.ToArray())
        }

        $summary | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $timingPath -Encoding utf8 -ErrorAction Stop
        $slowest = @($stageTimings.ToArray() | Sort-Object DurationMs -Descending | Select-Object -First 5 | ForEach-Object { "$($_.Label)=$($_.DurationSec)s" })
        Write-RepairLog "Timing summary written to $timingPath. Slowest stages: $($slowest -join '; ')"
    }
    catch {
        Write-RepairLog "Could not write timing summary: $($_.Exception.Message)"
    }
}

# --- a repair that ends early

# A device that does not answer can keep this process forever, and what it has changed would stay changed. Another process
# therefore watches over it. A third one, which ends at once, starts that one: whoever ends this repair with everything
# that it has started must not end the guard as well.
function Start-RepairGuard {
    try {
        $path = Join-Path $scriptRoot "Watch-StudioDisplayRepair.ps1"
        if (-not [IO.File]::Exists($path)) { throw "$path is missing." }
        $startedAt = (Get-Process -Id $PID -ErrorAction Stop).StartTime.ToString("o")
        $null = Start-StudioDisplayScript -Path $path -Arguments @(
            "-Launch", "-RepairProcessId", $PID, "-RepairStartedAt", $startedAt, "-LogPath", "`"$LogPath`""
            if ($TaskStartedAt) { "-TaskStartedAt", $TaskStartedAt }
        )
    }
    catch { Write-RepairLog "Nobody watches over this repair. $($_.Exception.Message)" }
}

# What the checkpoints of this repair know.
function New-RepairWatch {
    @{
        LogPath = $LogPath # a request to end this repair names it
        Stop = $null    # ExitCode, Reason and Detail, as soon as a checkpoint has seen why the repair has to end
        Closed = $false # settings are being written back, or the repair is about to end: nothing interrupts that
        CutOff = $false # a tool was ended while it worked on the display
        OutageUntil = [DateTime]::MinValue # until then the display can be away because of the repair itself
        AbsentSince = $null # neither its picture nor its USB devices are there
        DarkSince = $null   # it shows no picture
        LookedAt = Get-Date
        NextLookAt = [DateTime]::MinValue # at the connection
        NextRouterLookAt = [DateTime]::MinValue
    }
}

# Returns the time. Every wait comes by here at least every few seconds, so a long gap means that the PC has slept.
# Nothing counts then that was counted before, and the display gets its time to wake up.
function Update-RepairClock {
    $now = Get-Date
    $watch = $script:repairWatch
    if ([Math]::Abs(($now - $watch.LookedAt).TotalSeconds) -gt 30) {
        $watch.AbsentSince = $watch.DarkSince = $null
        $watch.OutageUntil = $now.AddSeconds(60)
    }
    $watch.LookedAt = $now
    return $now
}

# The repair restarts a device or has just done so. Old logs show the display missing for up to 18 seconds afterwards.
function Add-StudioDisplayRepairOutage {
    if ($script:repairWatch) { $script:repairWatch.OutageUntil = (Update-RepairClock).AddSeconds(30) }
}

# Every wait of the repair calls this. It throws if the repair has to end, and throws again at every later call, because
# some of the callers on the way go on after an error.
function Invoke-StudioDisplayRepairCheckpoint {
    $watch = $script:repairWatch
    if (-not $watch) { return }
    $now = Update-RepairClock
    if ($watch.Closed) { return }
    if (-not $watch.Stop) {
        $watch.Stop = Get-RepairStopCause -Now $now
        if ($watch.Stop) { Write-RepairLog "The repair ends early. $($watch.Stop.Detail)" }
    }
    if ($watch.Stop) { throw [StudioDisplayRepairStop]::new($watch.Stop.Reason, $watch.Stop.Detail) }
}

# Returns ExitCode, Reason and Detail if the repair has to end now, or nothing.
function Get-RepairStopCause {
    param([Parameter(Mandatory = $true)][DateTime]$Now)

    $watch = $script:repairWatch
    if (Get-StudioDisplayRepairStop -Root $scriptRoot -LogPath $watch.LogPath) {
        return [pscustomobject]@{ ExitCode = 8; Reason = "Cancelled"; Detail = "The user has asked for it." }
    }
    if ($Now -lt $watch.NextLookAt) { return }
    $watch.NextLookAt = $Now.AddSeconds(1)
    try { $connection = Get-StudioDisplayConnectionSnapshot }
    catch { return }
    if (Test-RepairUnplugged -Connection $connection -Now $Now) {
        return [pscustomobject]@{ ExitCode = 8; Reason = "Unplugged"; Detail = "The display was unplugged." }
    }
    if ($connection.Known) {
        if ($connection.StudioActive) { $watch.DarkSince = $null } elseif (-not $watch.DarkSince) { $watch.DarkSince = $Now }
    }
    if ($TaskStartedAt -and $watch.DarkSince -and ($Now - $watch.DarkSince).TotalSeconds -ge 180) {
        return [pscustomobject]@{ ExitCode = 1; Reason = "Stopped"; Detail = "The screen has been dark for three minutes." }
    }
}

# Returns whether the display was unplugged: for three seconds neither its picture nor its USB devices have been there,
# and the repair itself has not restarted anything lately. Its USB4 router decides. A display that only does not come back
# from a restart still has one, and another restart can help it. No answer from Windows is no proof.
function Test-RepairUnplugged {
    param([AllowNull()][object]$Connection, [Parameter(Mandatory = $true)][DateTime]$Now)

    $watch = $script:repairWatch
    if (-not $Connection.Known -or $Connection.StudioAvailable -or $Connection.UsbPresent -ne $false -or $Now -lt $watch.OutageUntil) {
        $watch.AbsentSince = $null
        return $false
    }
    if (-not $watch.AbsentSince) { $watch.AbsentSince = $Now }
    if (($Now - $watch.AbsentSince).TotalSeconds -lt 3 -or $Now -lt $watch.NextRouterLookAt) { return $false }
    try {
        $devices = @(Get-PnpDevice -PresentOnly -Class USB -ErrorAction Stop)
        try { $null = Get-StudioDisplayXdrRouter -UsbDevice $devices }
        catch { return $true }
    }
    catch { Write-Verbose "Windows does not say which USB devices are there: $($_.Exception.Message)" }
    # On a busy PC this question takes several seconds, in which the repair does not see the display coming back.
    $watch.NextRouterLookAt = (Get-Date).AddSeconds(10)
    return $false
}

# Runs what must not stop half-way, such as writing settings back.
function Invoke-RepairUninterrupted {
    param([Parameter(Mandatory = $true)][scriptblock]$ScriptBlock)

    $closed = $script:repairWatch.Closed
    $script:repairWatch.Closed = $true
    try { & $ScriptBlock }
    finally { $script:repairWatch.Closed = $closed }
}

# Brings the display back, because settings can only be written back to one that is there. If the repair has just restarted
# a device or the display is away, Windows looks for it again, and the display gets half a minute. With a scope, it is the
# only lit one afterwards.
function Restore-RepairDisplay {
    param([AllowNull()][object]$Scope)

    try {
        $connection = Get-RepairConnection
        $there = $connection.StudioAvailable -and $connection.UsbPresent -eq $true
        $lost = -not $there -or $script:repairWatch.CutOff -or (Get-Date) -lt $script:repairWatch.OutageUntil
        if ($lost) { $null = Invoke-StudioDisplayXdrCyclePnp -Action scan-devices -Log { param($message) Write-RepairLog $message } }
        if ($Scope) {
            # The second round may have left the desktop on both displays.
            if ($lost -or -not $connection.ExternalOnly) { $null = Wait-StudioDisplayXdrCycleTopology -Scope $Scope -RestoreExternal -TimeoutSeconds 30 }
            return
        }
        $deadline = (Get-Date).AddSeconds(30)
        while ($lost -and (Get-Date) -lt $deadline) {
            Start-Sleep -Seconds 1
            $lost = -not (Get-RepairConnection).StudioAvailable
        }
    }
    catch { Write-RepairLog "The display did not come back in time. $($_.Exception.Message)" }
}

# Begins the end of a repair that was stopped. The progress says that this has begun, because the guard ends a repair that
# was asked to stop and does not do so. After an unplugged display the settings stay in their backup, and the next repair
# begins with them.
function Start-RepairClosing {
    param([AllowNull()][object]$Scope)

    if ($script:repairWatch.Closed) { return }
    $script:repairWatch.Closed = $true
    if ($script:repairWatch.Stop.Reason -eq "Unplugged") { return }
    if ($recordRepairProgress) {
        Set-StudioDisplayRepairStatus -Status Running -Percent 0 -Stage "恢复原监视器配置" -Description "修复正在停下。先写回修复前保存的显示设置，再结束。" -StageId undo
    }

    Restore-RepairDisplay -Scope $Scope
}

# Runs this script again with administrator rights, waits for it and returns its exit code.
function Invoke-ElevatedSelf {
    $arguments = @(
        "-LogPath", "`"$LogPath`""
        foreach ($switchName in @(
                "Apply",
                "ForceLinkRefresh",
                "RestartAppleUsb4Router",
                "EnsureBootCampMonitorDriver",
                "AllowWcgFallback",
                "AllowHdrIdentityRollback",
                "SkipHdr",
                "SkipAppleUsbRepair",
                "SkipBrightness",
                "RequireConfirmedXdr",
                "RecoverXdrNativeHdr",
                "AutomaticProgress"
            )) {
            if ((Get-Variable -Name $switchName -ValueOnly)) { "-$switchName" }
        }
        if ($TaskStartedAt) { "-TaskStartedAt", $TaskStartedAt }
    )

    Write-RepairLog "Launching elevated integrated repair through UAC. Approve the Windows UAC prompt; otherwise USB4/monitor re-enumeration and HDR repair will not run."
    $process = Start-StudioDisplayScript -Path $PSCommandPath -Arguments $arguments -Elevated
    $null = $process.Handle # Windows PowerShell reports an exit code only if the handle was opened in time.
    $process.WaitForExit()
    return $process.ExitCode
}

# Start-Process joins its arguments without quoting them.
function ConvertTo-ToolArgument {
    param([string]$Value)

    if ($Value -and $Value -notmatch '[\s"]') { return $Value }
    return '"' + ($Value -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

# Runs one of the tool's scripts and returns ExitCode and Output. A stop of the repair ends the script first.
function Invoke-Tool {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Label,
        [Parameter(Mandatory = $true)]
        [string]$Script,
        [string[]]$Arguments = @(),
        [int]$TimeoutSeconds = 180,
        [switch]$RestartsDevices
    )

    Write-RepairLog "Running $Label."
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
    $capturePath = Join-Path ([IO.Path]::GetTempPath()) "StudioDisplayTool-$([Guid]::NewGuid().ToString('N'))"
    $output = @()
    $exitCode = 1
    $timedOut = $false
    $stopped = $false

    try {
        if (-not (Test-Path -LiteralPath $Script)) { throw "$Script is missing." }
        $allArguments = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $Script) + $Arguments
        $process = Start-Process -FilePath $powershellExe -WindowStyle Hidden -PassThru -ErrorAction Stop `
            -ArgumentList @($allArguments | ForEach-Object { ConvertTo-ToolArgument -Value $_ }) `
            -RedirectStandardOutput "$capturePath.out" -RedirectStandardError "$capturePath.err"
        $null = $process.Handle # Windows PowerShell reports an exit code only if the handle was opened in time.

        $nextHeartbeatSeconds = 15
        $since = $lookedAt = Get-Date
        while (-not $process.WaitForExit(250)) {
            if ($script:repairWatch) {
                if ($RestartsDevices) { Add-StudioDisplayRepairOutage }
                try { Invoke-StudioDisplayRepairCheckpoint }
                catch [StudioDisplayRepairStop] { $stopped = $script:repairWatch.CutOff = $true }
            }
            $now = Get-Date
            if ([Math]::Abs(($now - $lookedAt).TotalSeconds) -gt 30) {
                # The PC has slept, and the tool with it. It gets its whole time again.
                $since = $now
                $nextHeartbeatSeconds = 15
            }
            $lookedAt = $now
            $elapsedSeconds = ($now - $since).TotalSeconds
            if ($stopped -or ($TimeoutSeconds -gt 0 -and $elapsedSeconds -ge $TimeoutSeconds)) {
                $timedOut = -not $stopped
                Write-RepairLog "$Label $(if ($stopped) { 'is cut off' } else { "timed out after $TimeoutSeconds seconds" }); ending it and every program it started."
                if (-not (Stop-StudioDisplayProcessTree -Process $process)) {
                    Write-RepairLog "$Label is still running as PID $($process.Id) although it was told to end."
                }
                break
            }
            if ($elapsedSeconds -ge $nextHeartbeatSeconds) {
                $nextHeartbeatSeconds += 15
                Write-RepairLog "$Label is still running after $([int]$elapsedSeconds)s (timeout=${TimeoutSeconds}s)."
            }
        }

        if ($timedOut) { $exitCode = 124 }
        elseif ($null -ne $process.ExitCode) { $exitCode = $process.ExitCode }
        $output = @(Get-Content -LiteralPath "$capturePath.out", "$capturePath.err" -ErrorAction SilentlyContinue)
    }
    catch {
        $output += "Launch failed: $($_.Exception.Message)"
    }
    finally {
        # Programs that were just ended can hold their output for a moment longer.
        foreach ($attempt in 1..20) {
            Remove-Item -LiteralPath "$capturePath.out", "$capturePath.err" -Force -ErrorAction SilentlyContinue
            if (-not (Test-Path -Path "$capturePath.*")) { break }
            Start-Sleep -Milliseconds 100
        }
    }

    foreach ($line in $output) {
        Write-RepairLog "${Label}: $line"
    }
    Write-RepairLog "$Label exit code: $exitCode$(if ($timedOut) { ' (timed out)' })"

    $resultText = if ($timedOut) { "timeout" } elseif ($stopped) { "stopped" } elseif ($exitCode -eq 0) { "ok" } else { "exit-$exitCode" }
    Add-RepairStageTiming -Label $Label -Kind "tool" -Elapsed $stopwatch.Elapsed -ExitCode $exitCode -TimedOut $timedOut -Result $resultText
    if ($stopped) { Invoke-StudioDisplayRepairCheckpoint }
    if ($timedOut -and $script:repairWatch) {
        # It may have ended while it restarted a device. Windows completes that when it looks for devices again.
        $null = Invoke-StudioDisplayXdrCyclePnp -Action scan-devices -Log { param($message) Write-RepairLog $message }
    }

    return [pscustomobject]@{
        ExitCode = $exitCode
        Output = @($output)
    }
}

# The record on disk outlives this process: the tray, the next repair and the guard read from it what has happened.
function Set-RepairRecord {
    param([Parameter(Mandatory = $true)][hashtable]$Change)

    if (-not $Apply) { return }
    try { Set-StudioDisplayRepairRun -Root $scriptRoot -Change $Change }
    catch { Write-RepairLog "The repair record could not be updated: $($_.Exception.Message)" }
}

# Goes before every step that changes the display. The record on disk keeps the automatic repair from starting the
# same step again if Windows goes down during it. The brightness services pause at the first change, because they
# must not write to a display that is being rebuilt.
function Enter-RepairChange {
    param([Parameter(Mandatory = $true)][string]$Step, [switch]$NativeRecovery)

    # One request allows one rebuild. If it cannot be removed, this one must not begin either.
    if ($NativeRecovery) { Remove-StudioDisplayNativeHdrRequest -Root $scriptRoot }
    Set-RepairRecord -Change @{ Disruptive = $true; Step = $Step }

    if (-not $script:displayChanged) {
        $script:displayChanged = $true
        $script:pausedServices = @(Suspend-BrightnessServicesForRepair)
    }
}

# Returns the names of the brightness services that ran and were told to stop.
function Suspend-BrightnessServicesForRepair {
    if ($SkipBrightness) {
        Write-RepairLog "Brightness services keep running because -SkipBrightness was passed."
        return
    }

    $script:trayOwnsServices = Test-StudioDisplayMutexHeld -Name "StudioDisplayManager"
    $running = @("BrightnessKeyBridge", "SystemBrightnessMirror" | Where-Object { Test-StudioDisplayWorker -Name $_ })
    Write-RepairLog "Brightness services running before the repair: $(if ($running) { $running -join ', ' } else { 'none' })."
    # Without the mirror, nobody puts back what the brightness keys do to the dark built-in panel.
    if ($running -contains "SystemBrightnessMirror") {
        try {
            $plan = Get-ActivePowerPlan
            $level = (Get-InternalPanelBrightness).Percent
            $hold = (Read-InternalPanelHold)[$plan]
            $script:panelBefore = @{ Plan = $plan; Level = $level; Own = if ($hold.Resting -eq $level) { $hold.Own } else { $level } }
            Set-RepairRecord -Change @{ PanelBefore = $script:panelBefore }
        }
        catch { Write-RepairLog "The level of the built-in panel could not be read: $($_.Exception.Message)" }
    }
    if ($running -and -not (Stop-StudioDisplayWorker -Name $running -Root $installedManagerRoot)) {
        Write-RepairLog "A brightness service could not be stopped and may still write a brightness level during the repair."
    }
    return $running
}

function Resume-BrightnessServicesAfterRepair {
    if (-not $script:pausedServices) { return }

    if ($script:panelBefore -and (Test-ExternalOnlyScreenTopologyReady)) {
        try {
            $panel = Restore-StudioDisplayPanelLevel -Before $script:panelBefore
            if ($panel) { Write-RepairLog "The dark built-in panel went to $($panel.From)% during the repair and is back at $($panel.To)%." }
        }
        catch { Write-RepairLog "The level of the built-in panel could not be put back: $($_.Exception.Message)" }
    }

    # The tray starts its own workers as soon as the repair has ended, and it can only stop workers that do not
    # have higher rights than itself. If it has ended meanwhile, its workers were meant to end as well.
    if ($script:trayOwnsServices -or (Test-StudioDisplayMutexHeld -Name "StudioDisplayManager")) {
        Write-RepairLog "The tray starts the brightness services again when this repair has ended, unless the user has ended the tray."
        return
    }
    $running = Start-StudioDisplayWorker -Name $script:pausedServices -Root $installedManagerRoot
    Write-RepairLog "Brightness services started again: $running."
}

function Get-RepairConnection {
    try { return Get-StudioDisplayConnectionSnapshot }
    catch { Write-RepairLog "Studio Display XDR topology query failed: $($_.Exception.Message)" }
}

function Test-ExternalOnlyScreenTopologyReady {
    $snapshot = Get-RepairConnection
    return [bool]($snapshot.Known -and $snapshot.ExternalOnly -and $snapshot.StudioTargetKey -and $snapshot.StudioSourceName)
}

function Test-RepairVideoMode {
    param([AllowNull()][object]$Mode)

    return [bool]($Mode.HasCurrent5K -and $Mode.Has5K60Enumerated)
}

function Invoke-ExternalOnlyTopologyRepair {
    param([switch]$TopologyOnly)

    if (-not $Apply) {
        Write-RepairLog "Dry run: Studio Display XDR would be forced to external-only topology."
        return $false
    }

    Enter-RepairChange -Step "external-only topology"
    $topologyArgs = @("-Topology", "External", "-AppleDisplayProfile", "StudioDisplayXDR")
    if ($TopologyOnly) {
        $topologyArgs += "-TopologyOnly"
    }
    else {
        $topologyArgs += @(
            "-ExpectedWidth", "5120",
            "-ExpectedHeight", "2880",
            "-ExpectedRefreshRate", "60",
            "-RefreshRate", "60",
            "-SkipSafetyMode",
            "-RequireExternalOnly",
            "-PreserveActiveHdr"
        )
    }
    $result = Invoke-Tool -Label "external-only topology repair" -Script $externalModeRepairScript -Arguments $topologyArgs
    if ($result.ExitCode -ne 0) {
        Write-RepairLog "External-only topology repair failed with exit code $($result.ExitCode)."
        return $false
    }
    return Test-ExternalOnlyScreenTopologyReady
}

# Installs this project's driver for the generic monitor identity MS_0001 and waits until Windows uses it.
function Install-RepairMonitorDriver {
    Enter-RepairChange -Step "monitor driver"
    $driverOutputDirectory = Join-Path $scriptRoot "drivers\StudioDisplayXdrBootCampStyleMonitor"
    $null = Invoke-Tool -Label "Boot Camp-style monitor driver" -Script $bootCampDriverScript -TimeoutSeconds 240 -Arguments @(
        "-EnableHdrMetadata",
        "-SignWithLocalCertificate",
        "-TrustLocalSigningCertificate",
        "-Apply",
        "-OutputDirectory", $driverOutputDirectory,
        "-LogPath", (Join-Path $driverOutputDirectory "install.log")
    )

    $deadline = (Get-Date).AddSeconds(20)
    while ($true) {
        Invoke-StudioDisplayRepairCheckpoint
        $identity = Get-StudioDisplayMonitorIdentity -Connection (Get-RepairConnection)
        if (($identity.Known -and -not $identity.NeedsDriver) -or (Get-Date) -ge $deadline) { break }
        Start-Sleep -Seconds 1
    }
    Write-RepairLog "Monitor identity after the driver step: $($identity.Summary)"
}

# Makes Windows detect the display again. The refresh ends by itself once 5K60 is listed; -Force runs all of it.
function Invoke-LinkRefresh {
    param([switch]$RestartRouter, [switch]$Force)

    Enter-RepairChange -Step "USB4 link refresh"
    $refreshArgs = @("-RestartFallbackMonitor")
    if ($RestartRouter) { $refreshArgs += "-RestartAppleUsb4Router" }
    if ($Force) { $refreshArgs += "-Force" }
    $null = Invoke-Tool -Label "Studio Display XDR link refresh" -Script $linkRefreshScript -Arguments $refreshArgs -TimeoutSeconds 240 -RestartsDevices
}

# After a link refresh, Windows can take a while to list 5K60 again.
function Wait-RepairVideoMode {
    param([int]$TimeoutSeconds)

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($true) {
        Invoke-StudioDisplayRepairCheckpoint
        $mode = Get-StudioDisplayModeState -Connection (Get-RepairConnection)
        if ($mode.Has5K60Enumerated -or (Get-Date) -ge $deadline) { break }
        Start-Sleep -Seconds 1
    }
    Write-RepairLog "5K60 mode table: $($mode.Summary)"
    return $mode
}

# Brings 5K60 back and returns the last mode state.
function Repair-VideoMode {
    param([Parameter(Mandatory = $true)][object]$Mode)

    $connection = Get-RepairConnection
    $identity = Get-StudioDisplayMonitorIdentity -Connection $connection
    Write-RepairLog "Monitor identity: $($identity.Summary)"
    if (-not $Apply) {
        Write-RepairLog "Dry run: the USB4 display link would be refreshed$(if ($EnsureBootCampMonitorDriver -or $identity.NeedsDriver) { ' after installing the monitor driver' })."
        return $Mode
    }

    if (-not $Mode.Has5K60Enumerated -or $ForceLinkRefresh -or $EnsureBootCampMonitorDriver) {
        $forced = $Mode.Has5K60Enumerated
        $restartRouter = $RestartAppleUsb4Router -or $EnsureBootCampMonitorDriver -or -not $forced
        # The first attempt goes without the driver if Windows already uses it, because the link alone is usually the
        # problem. Only the generic monitor needs the driver, so only that one gets a second attempt with it.
        $installDriver = $EnsureBootCampMonitorDriver -or $identity.NeedsDriver
        for ($attempt = 1; $attempt -le 2; $attempt++) {
            if ($installDriver) {
                Invoke-RepairStage -Label "Monitor driver, attempt $attempt" -ScriptBlock { Install-RepairMonitorDriver }
            }
            Invoke-RepairStage -Label "USB4/link refresh, attempt $attempt" -ScriptBlock { Invoke-LinkRefresh -RestartRouter:$restartRouter -Force:$forced }
            $Mode = Invoke-RepairStage -Label "5K60 mode table after refresh $attempt" -ScriptBlock { Wait-RepairVideoMode -TimeoutSeconds 5 }
            if ($Mode.Has5K60Enumerated) { break }
            # Without a picture there is no identity either. Then only another restart of the link can help.
            $identity = Get-StudioDisplayMonitorIdentity -Connection (Get-RepairConnection)
            if ($identity.Known -and -not $identity.IsFallback) { break }
            $installDriver = $identity.IsFallback
        }

        if (-not $Mode.Has5K60Enumerated -and $Mode.HasCurrent5K) {
            $connection = Get-RepairConnection
            if ([StudioDisplayHdrSdrNative]::AcceptsDisplayMode($connection.StudioSourceName, 5120, 2880, 60)) {
                Write-RepairLog "The XDR runs at 5K and accepts 5K60, but Windows does not list it. Storing the current mode in the display registry once."
                Enter-RepairChange -Step "5K60 mode in the display registry"
                $null = Invoke-Tool -Label "5K60 display-mode registry nudge" -Script $resolutionLadderScript -Arguments @(
                    "-DeviceName", $connection.StudioSourceName, "-ApplyWidth", "5120", "-ApplyHeight", "2880", "-ApplyRefreshRate", "60")
            }
            $Mode = Invoke-RepairStage -Label "5K60 mode table settle wait" -ScriptBlock { Wait-RepairVideoMode -TimeoutSeconds 60 }
        }
    }

    if ($Mode.Has5K60Enumerated -and (-not $Mode.HasCurrent5K -or -not (Test-ExternalOnlyScreenTopologyReady))) {
        Write-RepairLog "Windows lists 5K60. Restoring the XDR-only desktop and the 5K mode."
        $null = Invoke-RepairStage -Label "External-only topology and 5K mode" -ScriptBlock { Invoke-ExternalOnlyTopologyRepair }
        $Mode = Get-StudioDisplayModeState -Connection (Get-RepairConnection)
        Write-RepairLog "Mode after the topology repair: $($Mode.Summary)"
    }
    return $Mode
}

# Returns the colour state. After the link was rebuilt, HDR support can appear some seconds later than the picture.
function Wait-RepairColorState {
    param([int]$TimeoutSeconds)

    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    while ($true) {
        Invoke-StudioDisplayRepairCheckpoint
        $color = Get-StudioDisplayColorState -Connection (Get-RepairConnection)
        if ($color.HdrSupported -or $color.HdrActive -or (Get-Date) -ge $deadline) { break }
        if ($color.Known -and -not $script:displayChanged) { break }
        Start-Sleep -Seconds 1
    }
    Write-RepairLog "HDR state: $($color.Summary)"
    return $color
}

function Invoke-HdrRepair {
    if (-not $Apply) {
        Write-RepairLog "Dry run: HDR would be switched on."
        return [pscustomobject]@{ ExitCode = 0; Output = @() }
    }

    if (-not (Test-ExternalOnlyScreenTopologyReady)) {
        Write-RepairLog "HDR state repair deferred because Studio Display XDR is no longer the only active display."
        return [pscustomobject]@{ ExitCode = 8; Output = @() }
    }

    $hdrArgs = @("-Enable", "-RequireStudioDisplayOnly")
    if ($AllowWcgFallback) { $hdrArgs += "-EnableAdvancedColorFallback" }
    return Invoke-Tool -Label "HDR state repair" -Script $hdrStateScript -Arguments $hdrArgs -TimeoutSeconds 90
}

# Switches HDR on, or brings HDR support back first. Returns ExitCode, Reason and Detail if it did not end well.
function Repair-HdrState {
    $color = Invoke-RepairStage -Label "HDR support" -ScriptBlock { Wait-RepairColorState -TimeoutSeconds $(if ($script:displayChanged) { 30 } else { 5 }) }
    if ($color.HdrActive) { return }
    if ($color.HdrSupported) {
        $request = Invoke-RepairStage -Label "HDR enable" -ScriptBlock { Invoke-HdrRepair }
        if ($request.ExitCode -ne 0) { Write-RepairLog "Windows did not switch HDR on. Exit code $($request.ExitCode)." }
        return
    }
    if (-not $color.Known) {
        return [pscustomobject]@{ ExitCode = 8; Reason = "ProbeUnreadable"; Detail = $color.Summary }
    }

    Write-AppleDisplayUsbProblemSummary
    if (-not $Apply) {
        Write-RepairLog "Dry run: Windows reports no HDR support for the XDR. Its display link would be rebuilt with -RecoverXdrNativeHdr."
    }
    elseif ($RecoverXdrNativeHdr) {
        $outcome = Invoke-RepairStage -Label "Native HDR recovery" -ScriptBlock { Invoke-XdrNativeHdrRecovery }
        Write-RepairLog "Native XDR recovery finished with exit code $($outcome.ExitCode) ($($outcome.Reason)). $($outcome.Detail)"
        return $outcome
    }
    elseif ($AllowHdrIdentityRollback) {
        Enter-RepairChange -Step "HDR identity rollback"
        $null = Invoke-RepairStage -Label "HDR identity rollback" -ScriptBlock {
            Invoke-Tool -Label "HDR identity rollback" -Script $hdrIdentityRollbackScript -TimeoutSeconds 360 -Arguments @(
                "-Apply", "-AllowMonitorDeviceRemoval", "-RestoreBootCampOnHdrFailure", "-LogPath", $LogPath)
        }
        if ((Wait-RepairColorState -TimeoutSeconds 10).HdrSupported) { $null = Invoke-HdrRepair }
    }
    else {
        Write-RepairLog "Windows reports no HDR support for the XDR, so HDR cannot be switched on. This run does not rebuild the display link for HDR."
    }
}

# The brightness interface can need a few seconds to answer after the display link was rebuilt.
function Test-RepairBrightness {
    $attempts = if ($script:displayChanged) { 5 } else { 2 }
    for ($attempt = 1; $attempt -le $attempts; $attempt++) {
        if ($attempt -gt 1) { Start-Sleep -Seconds 2 }
        Invoke-StudioDisplayRepairCheckpoint
        try {
            $percent = Get-StudioDisplayBrightnessPercent
            Write-RepairLog "The XDR reports its brightness: $percent%."
            return $true
        }
        catch { $problem = $_.Exception.Message }
    }
    Write-RepairLog "The brightness of the XDR cannot be read: $problem"
    return $false
}

# Restarts the display's USB control interfaces and returns whether Windows then asks for a restart (code 3010).
function Repair-AppleUsbInterface {
    if ($SkipAppleUsbRepair) {
        Write-RepairLog "Apple USB/HID interface repair skipped."
        return $false
    }
    if (-not $Apply) {
        Write-RepairLog "Dry run: the XDR's USB control interfaces would be restarted because its brightness cannot be read."
        return $false
    }
    if (Get-StudioDisplayRestartHold -Root $scriptRoot) {
        Write-RepairLog "Apple USB/HID interface repair skipped because Windows still has to restart, or the display has to be connected again, after the last one."
        return $true
    }
    if (-not (Test-ExternalOnlyScreenTopologyReady)) {
        Write-RepairLog "Apple USB/HID interface repair skipped because Studio Display XDR is no longer the only active display."
        return $false
    }

    Enter-RepairChange -Step "Apple USB control interfaces"
    $result = Invoke-RepairStage -Label "Apple USB/HID interface repair" -ScriptBlock {
        # Windows can report 3010 only after it configured the parent device again, which takes a while.
        Invoke-Tool -Label "Apple USB/HID interface repair" -Script $appleUsbInterfaceRepairScript -Arguments @("-Apply", "-LogPath", $LogPath) -TimeoutSeconds 210
    }
    $restartRequired = $result.ExitCode -in 6, 3010 -or
        ($result.Output -join "`n") -match 'APPLE_USB_REBOOT_REQUIRED=True|System reboot is needed to complete configuration operations|exitCode=3010'
    if ($restartRequired) {
        Write-RepairLog "APPLE_USB_REBOOT_REQUIRED=True. Windows completes this configuration after a restart or a new connection of the display."
        # The tray has to know this after a repair by the user as well. The automatic repair replaces it by its full record.
        try {
            Write-StudioDisplayStateFile -Path (Join-Path $scriptRoot "StudioDisplayLastFailureState.json") -State ([ordered]@{
                Version = 2; UpdatedAt = (Get-Date).ToString("o"); ExitCode = 3; Classification = "RestartRequired"
                RepairLog = $LogPath; AppleUsbRebootRequired = $true
            })
        }
        catch { Write-RepairLog "The restart that Windows needs could not be recorded: $($_.Exception.Message)" }
    }
    return $restartRequired
}

function Write-AppleDisplayUsbProblemSummary {
    try {
        $problemDevices = @(
            Get-PnpDevice -PresentOnly -InstanceId "USB\VID_05AC*", "HID\VID_05AC*" -ErrorAction Stop |
                Where-Object { $_.InstanceId -match 'PID_111[46]' -and $_.Status -ne "OK" } |
                Sort-Object InstanceId
        )
        Write-RepairLog "Apple Studio Display USB/HID interfaces with problems: $($problemDevices.Count)"
        foreach ($device in $problemDevices) {
            Write-RepairLog "  $($device.InstanceId) $($device.Class) '$($device.FriendlyName)' status=$($device.Status) problem=$($device.Problem)"
        }
    }
    catch {
        Write-RepairLog "Could not inspect the Apple USB/HID devices: $($_.Exception.Message)"
    }
}

# Judges the state at the end, which alone decides about success. After a change it looks again for up to 10 seconds
# as long as something is still missing. A display that is away altogether may still be on its way back from the last
# restart, so these seconds begin when it is back or when it could be.
function Get-RepairFinalOutcome {
    $deadline = (Get-Date).AddSeconds($(if ($script:displayChanged) { 10 } else { 0 }))
    while ($true) {
        $state = Get-StudioDisplayRuntimeState
        $outcome = Get-StudioDisplayRepairOutcome -State $state -SkipHdr:$SkipHdr -SkipBrightness:$SkipBrightness
        if ($script:repairWatch -and $script:displayChanged) {
            $now = Update-RepairClock
            if (Test-RepairUnplugged -Connection $state.Connection -Now $now) {
                $outcome.ExitCode = 8
                $outcome.Reason = "Unplugged"
                break
            }
            $away = $state.Connection.Known -and -not $state.Connection.StudioAvailable -and $state.Connection.UsbPresent -eq $false
            if ($away -and $now -lt $script:repairWatch.OutageUntil) { $deadline = $now.AddSeconds(10) }
        }
        if ($outcome.ExitCode -eq 0 -or (Get-Date) -ge $deadline) { break }
        Start-Sleep -Seconds 1
    }
    Write-RepairLog "Final state: $($state.Detail)"
    if ($outcome.ExitCode -eq 0 -and ($SkipHdr -or $SkipBrightness)) { $outcome.Reason = "PartReady" }
    if ($outcome.Reason -eq "LayoutChanged" -and -not $RequireConfirmedXdr) { $outcome.ExitCode = 4 }
    return $outcome
}

# Writes back what an earlier repair could not. That comes before everything else: 5K60 can be missing for no other
# reason, and a new backup would take the changed settings for the original ones. If it fails, 5K60 and an HDR that is
# only switched off can be repaired all the same. The rebuild for HDR refuses to begin then.
function Restore-RepairBackup {
    $directory = Join-Path $scriptRoot "backups\XdrFallbackMonitor"
    $pending = @(Get-StudioDisplayPendingFallbackBackup -BackupDirectory $directory)
    if (-not $pending) { return }
    if (-not $Apply) {
        Write-RepairLog "Dry run: the monitor settings that an earlier repair saved would be written back."
        return
    }

    $restored = $false
    try {
        $scope = Get-StudioDisplayXdrCycleScope
        $instance = Get-StudioDisplayPresentXdrMonitorInstance -DevicePath $scope.MonitorDevicePath
        if ($instance -notin $pending.Record.Instance) {
            Write-RepairLog "The saved settings of another monitor stay until Windows shows that one again. Now it is $instance."
            return
        }
        Enter-RepairChange -Step "monitor settings of an earlier repair"
        $restored = Invoke-RepairUninterrupted {
            Restore-StudioDisplayPendingFallbackMonitors -BackupDirectory $directory -Scope $scope -Log { param($message) Write-RepairLog $message }
        }
    }
    catch { Write-RepairLog "The monitor settings that an earlier repair saved cannot be written back now. $($_.Exception.Message)" }
    if (-not $restored) { $script:unrestoredBackup = $pending[0].Path }
    Set-RepairRecord -Change @{ RestorePending = -not $restored }
}

# Runs the repair and returns ExitCode, Reason and Detail.
function Invoke-IntegratedRepair {
    $problem = $null
    $restartRequired = $false

    try {
        $connection = Get-RepairConnection
        if ($Apply -and $RequireConfirmedXdr -and -not (Test-ExternalOnlyScreenTopologyReady)) {
            Write-RepairLog "Automatic repair deferred until Studio Display XDR is verified as the only active display."
            return [pscustomobject]@{ ExitCode = 8; Reason = "LayoutChanged"; Detail = "" }
        }
        if (-not $RequireConfirmedXdr -and $connection.Known -and $connection.CanSwitch -and -not $connection.ExternalOnly) {
            $null = Invoke-RepairStage -Label "External-only topology preparation" -ScriptBlock { Invoke-ExternalOnlyTopologyRepair -TopologyOnly }
        }

        Restore-RepairBackup

        $mode = Invoke-RepairStage -Label "Initial state probe" -ScriptBlock {
            for ($attempt = 1; $attempt -le 5; $attempt++) {
                if ($attempt -gt 1) { Start-Sleep -Seconds 1 }
                Invoke-StudioDisplayRepairCheckpoint
                $probe = Get-StudioDisplayModeState -Connection (Get-RepairConnection)
                if ($probe.Known) { break }
            }
            $probe
        }
        Write-RepairLog "Initial mode: $($mode.Summary)"
        if (-not $mode.Known -and $RequireConfirmedXdr) {
            return [pscustomobject]@{ ExitCode = 8; Reason = "ProbeUnreadable"; Detail = $mode.Summary }
        }

        if (-not (Test-RepairVideoMode -Mode $mode) -or $ForceLinkRefresh -or $EnsureBootCampMonitorDriver) {
            $mode = Repair-VideoMode -Mode $mode
        }

        if ($SkipHdr) { Write-RepairLog "HDR repair skipped." }
        elseif (-not (Test-RepairVideoMode -Mode $mode)) { Write-RepairLog "HDR repair skipped because 5K60 is not available. HDR needs the 5K60 path first." }
        elseif (-not (Test-ExternalOnlyScreenTopologyReady)) { Write-RepairLog "HDR repair skipped because the XDR is not the only active display." }
        else { $problem = Repair-HdrState }

        if ($SkipBrightness) { Write-RepairLog "Brightness validation skipped." }
        elseif (Test-RepairVideoMode -Mode $mode) {
            if (-not (Test-RepairBrightness)) { $restartRequired = Repair-AppleUsbInterface }
        }
    }
    catch [StudioDisplayRepairStop] {} # what follows looks at it
    catch {
        Write-RepairLog "Integrated repair hit a terminating error: $($_.Exception.Message)"
        $problem = [pscustomobject]@{ ExitCode = 1; Reason = "Error"; Detail = $_.Exception.Message }
    }
    finally {
        if ($script:repairWatch) {
            try { if ($script:repairWatch.Stop) { Start-RepairClosing } }
            catch { Write-RepairLog "The end of the repair had a problem: $($_.Exception.Message)" }
            $script:repairWatch.Closed = $true # A stop that comes now changes nothing any more.
        }
        try { Invoke-RepairStage -Label "Resume brightness services" -ScriptBlock { Resume-BrightnessServicesAfterRepair } | Out-Null }
        catch { Write-RepairLog "Brightness service resume failed: $($_.Exception.Message)" }
    }

    $stop = $script:repairWatch.Stop
    if ($stop) {
        # Only this end promises that the display is as it was before.
        if ($stop.Reason -eq "Cancelled" -and $script:unrestoredBackup) {
            $stop = [pscustomobject]@{ ExitCode = $stop.ExitCode; Reason = "RestoreIncomplete"; Detail = $script:unrestoredBackup }
        }
        return $stop
    }

    $outcome = Invoke-RepairStage -Label "Final state probe" -ScriptBlock { Get-RepairFinalOutcome }

    # An earlier error explains more than the state it left behind, as long as something is still missing.
    if ($outcome.ExitCode -ne 0 -and $outcome.Reason -notin "LayoutChanged", "Unplugged") {
        if ($problem -and $problem.ExitCode -in 1, 8) { $outcome = $problem }
        elseif ($problem.Reason -eq "RestoreIncomplete") {
            $outcome.Reason = $problem.Reason
            $outcome.Detail = $problem.Detail
        }
        elseif ($restartRequired) { $outcome.Reason = "RestartRequired" }
    }
    return $outcome
}

function Complete-IntegratedRepair {
    param([Parameter(Mandatory = $true)][object]$Outcome, [bool]$OwnsRecord = $true)

    Write-RepairLog "Integrated repair finished with exit code $($Outcome.ExitCode) ($($Outcome.Reason)). $($Outcome.Detail)"
    Write-RepairTimingSummary -FinalExitCode $Outcome.ExitCode
    if (-not $Apply) { return }

    if ($OwnsRecord) {
        Set-RepairRecord -Change @{ State = "Finished"; ExitCode = $Outcome.ExitCode; Reason = $Outcome.Reason; Detail = $Outcome.Detail }
    }
    if ($AutomaticProgress) {
        $percent = if ($Outcome.ExitCode -eq 0) { 97 } else { 0 }
        $stageId = if ($script:repairWatch.Stop) { "" } else { "verify" }
        Set-StudioDisplayRepairStatus -Status Running -Percent $percent -Stage "核对自动修复结果" -Description "修复程序已返回，自动任务正在汇总本次结果和后续需要的操作。" -StageId $stageId
    }
    else {
        $text = Get-StudioDisplayRepairOutcomeText -Outcome $Outcome
        Set-StudioDisplayRepairStatus -Status $text.Status -Percent 0 -Stage $text.Stage -Description $text.Description
    }
}

Write-RepairLog "Studio Display integrated repair started. Apply=$Apply Elevated=$(Test-IsAdministrator)"

if ($recordRepairProgress) {
    $mode = if ($AutomaticProgress) { "Automatic" } else { "Manual" }
    Initialize-StudioDisplayRepairStatus -LogPath $LogPath -Mode $mode -ResumeExisting
}

if (($Apply -or $Elevate) -and -not (Test-IsAdministrator)) {
    try {
        if ($recordRepairProgress) {
            Set-StudioDisplayRepairStatus -Status Waiting -Percent 1 -Stage "等待管理员权限" -Description "Windows 需要管理员权限才能执行 USB4、HDR 和 Apple USB 控制接口的修复。"
        }
        exit (Invoke-ElevatedSelf)
    }
    catch {
        Write-RepairLog "Could not launch elevated integrated repair: $($_.Exception.Message)"
        if ($recordRepairProgress) {
            Set-StudioDisplayRepairStatus -Status Failed -Percent 0 -Stage "无法开始修复" -Description "未能启动需要管理员权限的修复程序。请查看详细日志。"
        }
        exit 1
    }
}

if (-not $Apply) {
    $outcome = Invoke-IntegratedRepair
    Complete-IntegratedRepair -Outcome $outcome
    exit $outcome.ExitCode
}

# Only one repair may work on the display. The tray looks at this mutex for a moment now and then.
$operationMutex = [Threading.Mutex]::new($false, "StudioDisplayXdrTargetRefresh")
try { $ownsOperation = $operationMutex.WaitOne(500) }
catch [Threading.AbandonedMutexException] { $ownsOperation = $true }
if (-not $ownsOperation) {
    $operationMutex.Dispose()
    Write-RepairLog "Another display repair is in progress. Deferring this attempt."
    Complete-IntegratedRepair -Outcome ([pscustomobject]@{ ExitCode = 8; Reason = "Busy"; Detail = "" }) -OwnsRecord $false
    exit 8
}
try {
    try { Set-StudioDisplayRepairRun -Root $scriptRoot -New -Change @{ LogPath = $LogPath } }
    catch { Write-RepairLog "The repair record could not be created: $($_.Exception.Message)" }
    $script:repairWatch = New-RepairWatch
    Start-RepairGuard
    Set-StudioDisplayRepairStatus -Status Running -Percent 4 -Stage "准备显示修复" -Description "正在确认 XDR 的显示拓扑和运行环境，随后检查分辨率、HDR 和亮度。" -StageId check
    $outcome = Invoke-IntegratedRepair
    Complete-IntegratedRepair -Outcome $outcome
    exit $outcome.ExitCode
}
finally {
    $operationMutex.ReleaseMutex()
    $operationMutex.Dispose()
}
